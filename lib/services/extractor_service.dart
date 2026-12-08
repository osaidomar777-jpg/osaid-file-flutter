import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/url_helper.dart';
import '../models/media_models.dart';
import 'pc_bridge_service.dart';
import 'storage_service.dart';

/// محرك التحليل في Osaid File:
/// - عبر برنامج الكمبيوتر (yt-dlp) لكل المنصات مع الجودة والحجم.
/// - محلياً للروابط المباشرة وصفحات Open Graph.
class ExtractorService {
  static const String _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  final PcBridgeService pc;
  final http.Client _client;

  ExtractorService({PcBridgeService? pc, http.Client? client})
      : pc = pc ?? PcBridgeService(),
        _client = client ?? http.Client();

  Future<MediaAnalysis> analyze(String url, {String? pcHost}) async {
    final host = pcHost?.trim() ?? '';

    if (host.isNotEmpty) {
      try {
        final result = await pc.analyze(url, host);
        final analysis = _fromPc(url, result);
        if (analysis.qualities.isNotEmpty) return analysis;
      } catch (error) {
        final fallback = await _localAnalysis(url);
        if (fallback != null) return fallback;
        throw Exception(_friendlyPcError(error));
      }
    }

    final local = await _localAnalysis(url);
    if (local != null) return local;

    if (UrlHelper.isYouTube(url)) {
      throw Exception(
        'يوتيوب يحتاج تشغيل برنامج Osaid File على الكمبيوتر المتصل بنفس شبكة Wi-Fi.\n'
        'افتح الإعدادات ← جسر الكمبيوتر ← «اكتشاف تلقائي» ثم أعد المحاولة.',
      );
    }
    if (UrlHelper.isHls(url) || url.toLowerCase().contains('.m3u8')) {
      throw Exception(
        'هذا الرابط بث HLS ويحتاج برنامج Osaid File على الكمبيوتر لتنزيله.',
      );
    }
    throw Exception(
      'تعذر تحليل الرابط.\n'
      'شغّل برنامج Osaid File على الكمبيوتر على نفس الشبكة، أو الصق رابط ملف مباشر (MP4 / MP3 / صورة).',
    );
  }

  Future<MediaAnalysis?> _localAnalysis(String url) async {
    final direct = await _tryDirect(url);
    if (direct != null) return direct;
    return _tryPage(url);
  }

  String _friendlyPcError(Object error) {
    var message = error.toString();
    if (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }
    return '$message\n\nتأكد أن برنامج Osaid File على الكمبيوتر يعمل، وأن الجهازين على نفس شبكة Wi-Fi.';
  }

  MediaAnalysis _fromPc(String url, PcAnalysis result) {
    final options = <QualityOption>[];
    final title = result.title.trim().isNotEmpty
        ? result.title.trim()
        : UrlHelper.fileNameFromUrl(url);
    final site = result.site.trim().isNotEmpty ? result.site.trim() : 'Osaid PC';

    var rank = 0;
    for (final quality in result.qualities) {
      rank++;
      options.add(QualityOption(
        id: 'pc-${quality.code}-${quality.height}-$rank',
        label: quality.label.trim().isNotEmpty
            ? quality.label.trim()
            : (quality.height > 0 ? '${quality.height}p' : 'جودة'),
        kind: QualityKind.video,
        height: quality.height,
        extension: 'mp4',
        url: url,
        sizeBytes: quality.bytes > 0 ? quality.bytes : null,
        pcCode: quality.code,
      ));
    }

    if (options.isEmpty) {
      options.add(QualityOption(
        id: 'pc-best',
        label: result.maxQuality.trim().isNotEmpty
            ? 'أفضل جودة · ${result.maxQuality.trim()}'
            : 'أفضل جودة · MP4',
        kind: QualityKind.video,
        height: 1080,
        extension: 'mp4',
        url: url,
        pcCode: 0,
      ));
    }

    options.add(QualityOption(
      id: 'pc-mp3',
      label: 'صوت · MP3',
      kind: QualityKind.audio,
      height: 0,
      extension: 'mp3',
      url: url,
      sizeBytes: result.audioBytes > 0 ? result.audioBytes : null,
      pcCode: 6,
    ));
    options.add(QualityOption(
      id: 'pc-m4a',
      label: 'صوت · M4A',
      kind: QualityKind.audio,
      height: 0,
      extension: 'm4a',
      url: url,
      sizeBytes: result.audioBytes > 0 ? result.audioBytes : null,
      pcCode: 7,
    ));

    return MediaAnalysis(
      url: url,
      title: title,
      site: site,
      duration: result.duration.trim(),
      qualities: options,
      thumbnailUrl: UrlHelper.thumbnailFor(url),
      viaPC: true,
    );
  }

  Future<MediaAnalysis?> _tryDirect(String url) async {
    if (UrlHelper.isHls(url)) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    String? mimeType;
    int? contentLength;
    String? disposition;

    try {
      final response = await _client
          .head(uri, headers: _requestHeaders)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 400) {
        mimeType = response.headers['content-type'];
        contentLength = response.contentLength;
        disposition = response.headers['content-disposition'];
      }
    } catch (_) {
      // بعض الخوادم ترفض HEAD؛ نجرّب طلب نطاق صغير.
    }

    if (mimeType == null || contentLength == null) {
      try {
        final response = await _client
            .get(uri, headers: {..._requestHeaders, 'Range': 'bytes=0-0'})
            .timeout(const Duration(seconds: 20));
        mimeType ??= response.headers['content-type'];
        disposition ??= response.headers['content-disposition'];
        contentLength ??= _totalFromContentRange(response.headers['content-range']);
        if (contentLength == null && response.statusCode == 200) {
          contentLength = response.contentLength;
        }
      } catch (_) {
        return null;
      }
    }

    final mime = (mimeType ?? '').toLowerCase();
    final looksMedia = mime.startsWith('video/') ||
        mime.startsWith('audio/') ||
        mime.startsWith('image/') ||
        mime.contains('octet-stream') ||
        mime.contains('pdf') ||
        mime.contains('zip');
    if (!looksMedia && !UrlHelper.looksLikeDirectMedia(url)) return null;
    if (mime.contains('text/html')) return null;

    var fileName = StorageService.fileNameFromDisposition(disposition);
    if (fileName.isEmpty) fileName = UrlHelper.fileNameFromUrl(url);
    final extension = StorageService.extensionForMime(mime);
    if (extension.isNotEmpty && !fileName.toLowerCase().endsWith('.$extension')) {
      if (!fileName.contains('.')) fileName = '$fileName.$extension';
    }

    final kind = StorageService.kindForMime(mime, fileName);
    final height = _heightFromUrl(url);
    final label = switch (kind) {
      QualityKind.video => height > 0 ? '${height}p' : 'الفيديو الأصلي',
      QualityKind.audio => 'الصوت الأصلي',
      QualityKind.image => 'الصورة الأصلية',
      QualityKind.file => 'الملف الأصلي',
    };

    return MediaAnalysis(
      url: url,
      title: fileName,
      site: UrlHelper.platformName(url),
      duration: '',
      qualities: [
        QualityOption(
          id: 'direct',
          label: label,
          kind: kind,
          height: height,
          extension: _extensionOf(fileName, extension, kind),
          url: url,
          sizeBytes: contentLength != null && contentLength > 0
              ? contentLength
              : null,
        ),
      ],
      thumbnailUrl:
          kind == QualityKind.image ? url : UrlHelper.thumbnailFor(url),
    );
  }

  Future<MediaAnalysis?> _tryPage(String url) async {
    try {
      final request = http.Request('GET', Uri.parse(url))
        ..headers.addAll(_requestHeaders);
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode >= 400) return null;
      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (!contentType.contains('html')) return null;

      final bytes = <int>[];
      await for (final chunk in response.stream) {
        bytes.addAll(chunk);
        if (bytes.length > 900000) break;
      }
      final html = utf8.decode(bytes, allowMalformed: true);
      return _parseOpenGraph(url, html);
    } catch (_) {
      return null;
    }
  }

  MediaAnalysis? _parseOpenGraph(String pageUrl, String html) {
    final videos = <String>{};
    final audios = <String>{};
    final images = <String>{};

    for (final key in const [
      'og:video:secure_url',
      'og:video:url',
      'og:video',
      'twitter:player:stream',
    ]) {
      final value = _metaContent(html, key);
      if (value != null && value.startsWith('http') && !UrlHelper.isHls(value)) {
        videos.add(value);
      }
    }
    for (final key in const ['og:audio:secure_url', 'og:audio:url', 'og:audio']) {
      final value = _metaContent(html, key);
      if (value != null && value.startsWith('http') && !UrlHelper.isHls(value)) {
        audios.add(value);
      }
    }
    for (final key in const ['og:image:secure_url', 'og:image', 'twitter:image']) {
      final value = _metaContent(html, key);
      if (value != null && value.startsWith('http')) images.add(value);
    }

    final title = _metaContent(html, 'og:title') ??
        _metaContent(html, 'twitter:title') ??
        _titleTag(html) ??
        UrlHelper.fileNameFromUrl(pageUrl);
    final caption = _metaContent(html, 'og:description');
    final thumbnail = images.isNotEmpty ? images.first : UrlHelper.thumbnailFor(pageUrl);

    final options = <QualityOption>[];
    for (final mediaUrl in videos) {
      final fileName = UrlHelper.fileNameFromUrl(mediaUrl);
      final height = _heightFromUrl(mediaUrl);
      options.add(QualityOption(
        id: 'og-video-${options.length}',
        label: height > 0 ? '${height}p' : 'فيديو',
        kind: QualityKind.video,
        height: height,
        extension: _extensionOf(fileName, '', QualityKind.video),
        url: mediaUrl,
        sizeBytes: null,
        headers: _mediaHeaders(pageUrl),
      ));
    }
    for (final mediaUrl in audios) {
      final fileName = UrlHelper.fileNameFromUrl(mediaUrl);
      options.add(QualityOption(
        id: 'og-audio-${options.length}',
        label: 'صوت',
        kind: QualityKind.audio,
        height: 0,
        extension: _extensionOf(fileName, 'mp3', QualityKind.audio),
        url: mediaUrl,
        headers: _mediaHeaders(pageUrl),
      ));
    }
    for (final imageUrl in images) {
      final fileName = UrlHelper.fileNameFromUrl(imageUrl);
      options.add(QualityOption(
        id: 'og-image-${options.length}',
        label: 'صورة',
        kind: QualityKind.image,
        height: 0,
        extension: _extensionOf(fileName, 'jpg', QualityKind.image),
        url: imageUrl,
        headers: _mediaHeaders(pageUrl),
      ));
    }

    if (options.isEmpty) return null;

    return MediaAnalysis(
      url: pageUrl,
      title: title,
      site: UrlHelper.platformName(pageUrl),
      duration: '',
      qualities: options,
      thumbnailUrl: thumbnail,
      caption: caption,
    );
  }

  Map<String, String> get _requestHeaders => {
        'User-Agent': _userAgent,
        'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
        'Accept-Language': 'ar,en;q=0.8',
      };

  Map<String, String> _mediaHeaders(String pageUrl) => {
        'User-Agent': _userAgent,
        'Referer': pageUrl,
      };

  int _heightFromUrl(String url) {
    final match = RegExp(r'(\d{3,4})p').firstMatch(url.toLowerCase());
    if (match == null) return 0;
    final value = int.tryParse(match.group(1) ?? '') ?? 0;
    if (value < 144 || value > 4320) return 0;
    return value;
  }

  int? _totalFromContentRange(String? header) {
    if (header == null) return null;
    final match = RegExp(r'/(\d+)\s*$').firstMatch(header);
    if (match == null) return null;
    final total = int.tryParse(match.group(1) ?? '');
    if (total == null || total <= 0) return null;
    return total;
  }

  String _extensionOf(String fileName, String fallback, QualityKind kind) {
    final dot = fileName.lastIndexOf('.');
    if (dot > 0 && dot < fileName.length - 1) {
      final ext = fileName.substring(dot + 1).toLowerCase();
      if (ext.length <= 5 && RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
        return ext;
      }
    }
    if (fallback.isNotEmpty) return fallback;
    return switch (kind) {
      QualityKind.video => 'mp4',
      QualityKind.audio => 'm4a',
      QualityKind.image => 'jpg',
      QualityKind.file => 'bin',
    };
  }

  String? _metaContent(String html, String key) {
    final escaped = RegExp.escape(key);
    final patterns = [
      RegExp(
        '<meta[^>]+(?:property|name)\\s*=\\s*["\']$escaped["\'][^>]*content\\s*=\\s*["\']([^"\']*)["\']',
        caseSensitive: false,
      ),
      RegExp(
        '<meta[^>]+content\\s*=\\s*["\']([^"\']*)["\'][^>]*(?:property|name)\\s*=\\s*["\']$escaped["\']',
        caseSensitive: false,
      ),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      if (match != null) return _unescape(match.group(1) ?? '');
    }
    return null;
  }

  String? _titleTag(String html) {
    final match = RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false)
        .firstMatch(html);
    if (match == null) return null;
    final value = _unescape(match.group(1) ?? '').trim();
    return value.isEmpty ? null : value;
  }

  String _unescape(String value) {
    return value
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('\\u0026', '&')
        .replaceAll('\\/', '/');
  }

  void close() {
    _client.close();
    pc.close();
  }
}
