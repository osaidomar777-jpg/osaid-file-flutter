import 'dart:convert';
import 'package:http/http.dart' as http;

import '../core/url_helper.dart';

class PlaylistExpansion {
  final String? title;
  final List<String> links;
  final bool truncated;

  const PlaylistExpansion({
    required this.links,
    this.title,
    this.truncated = false,
  });

  static const empty = PlaylistExpansion(links: []);
}

/// توسيع قوائم تشغيل يوتيوب ومجموعات ساوند كلاود إلى روابط عناصرها،
/// بنفس حد الدفعة في Osaid File (20 رابطاً).
class PlaylistExpander {
  static const int maximumTracks = 20;

  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
    'Accept-Language': 'ar,en;q=0.8',
    'Cookie': 'CONSENT=YES+cb; SOCS=CAI',
  };

  static bool isPlaylist(String url) => UrlHelper.isPlaylist(url);

  static Future<PlaylistExpansion> expand(String url) async {
    if (UrlHelper.isYouTubePlaylist(url)) {
      return _expandYouTube(url);
    }
    if (UrlHelper.isSoundCloudSet(url)) {
      return _expandSoundCloud(url);
    }
    return PlaylistExpansion.empty;
  }

  static Future<PlaylistExpansion> _expandYouTube(String url) async {
    String? body;
    try {
      final response = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 400) {
        body = response.body;
      }
    } catch (_) {
      body = null;
    }

    if (body == null || body.isEmpty) return PlaylistExpansion.empty;

    final idPattern = RegExp(r'"videoId":"([A-Za-z0-9_-]{11})"');
    final seen = <String>{};
    final links = <String>[];

    for (final match in idPattern.allMatches(body)) {
      final id = match.group(1);
      if (id == null || !seen.add(id)) continue;
      links.add('https://www.youtube.com/watch?v=$id');
      if (links.length >= maximumTracks) break;
    }

    if (links.isEmpty) {
      final altPattern = RegExp(r'/watch\?v=([A-Za-z0-9_-]{11})');
      for (final match in altPattern.allMatches(body)) {
        final id = match.group(1);
        if (id == null || !seen.add(id)) continue;
        links.add('https://www.youtube.com/watch?v=$id');
        if (links.length >= maximumTracks) break;
      }
    }

    final title = _firstMatch(
      body,
      RegExp(r'<meta[^>]+property="og:title"[^>]+content="([^"]+)"'),
    );
    final reportedTotal = _parsePlaylistTotal(body);
    final truncated = reportedTotal != null && reportedTotal > links.length;

    return PlaylistExpansion(
      links: links,
      title: title,
      truncated: truncated,
    );
  }

  static Future<PlaylistExpansion> _expandSoundCloud(String url) async {
    String? body;
    try {
      final response = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 400) {
        body = response.body;
      }
    } catch (_) {
      body = null;
    }

    if (body == null || body.isEmpty) return PlaylistExpansion.empty;

    final pattern = RegExp(r'"permalink_url":"(https:\\/\\/[^"]+)"');
    final seen = <String>{};
    final links = <String>[];

    for (final match in pattern.allMatches(body)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final link = raw.replaceAll('\\/', '/');
      if (!link.contains('soundcloud.com')) continue;
      final key = link.toLowerCase();
      if (!seen.add(key)) continue;
      links.add(link);
      if (links.length >= maximumTracks) break;
    }

    final title = _firstMatch(
      body,
      RegExp(r'<meta[^>]+property="og:title"[^>]+content="([^"]+)"'),
    );

    return PlaylistExpansion(links: links, title: title);
  }

  static String? _firstMatch(String body, RegExp pattern) {
    final match = pattern.firstMatch(body);
    if (match == null) return null;
    return _unescapeHtml(match.group(1) ?? '');
  }

  static int? _parsePlaylistTotal(String body) {
    final match = RegExp(r'"stats":\[\{"runs":\[\{"text":"(\d+)"').firstMatch(body);
    if (match == null) return null;
    return int.tryParse(match.group(1) ?? '');
  }

  static String _unescapeHtml(String value) {
    return value
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('\\/', '/')
        .replaceAll('\\u0026', '&');
  }

  /// اسم مجموعة ساوند كلاود أو قائمة يوتيوب دون فتح الصفحة (للعرض السريع).
  static String? playlistHint(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (UrlHelper.isSoundCloudSet(url)) {
      final parts = uri.pathSegments;
      if (parts.length >= 3) return Uri.decodeComponent(parts[2]);
    }
    final list = uri.queryParameters['list'];
    if (list != null && list.isNotEmpty) return list;
    return null;
  }

  /// فك ترميز نص JSON إن وُجد.
  static String decodeJsonText(String raw) {
    try {
      return jsonDecode('"$raw"') as String;
    } catch (_) {
      return raw;
    }
  }
}
