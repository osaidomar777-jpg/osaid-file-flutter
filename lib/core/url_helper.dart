/// أدوات تحليل الروابط: استخراج، تنظيف، معرفة المنصة، ومعرّف يوتيوب.
class UrlHelper {
  static const int maximumBatchUrls = 20;

  static final RegExp _urlPattern = RegExp(
    r'''https?://[^\s<>"']+''',
    caseSensitive: false,
  );

  static const Set<String> _punctuation = {
    '.', ',', ';', ':', '!', '?', ')', ']', '}', '>', '"', "'",
    '،', '؛', '؟', '。', '、',
  };

  /// يستخرج الروابط من نص ملصق أو مشاركة، يزيل التكرار ويحافظ على أول 20.
  static List<String> extractUrls(String text) {
    final matches = _urlPattern.allMatches(text);
    final seen = <String>{};
    final urls = <String>[];

    for (final match in matches) {
      var url = match.group(0) ?? '';
      url = _trimTrailing(url);
      if (url.isEmpty) continue;
      final key = url.toLowerCase();
      if (!seen.add(key)) continue;
      urls.add(url);
      if (urls.length >= maximumBatchUrls) break;
    }
    return urls;
  }

  static String _trimTrailing(String url) {
    var value = url;
    while (value.isNotEmpty && _punctuation.contains(value[value.length - 1])) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String extractCleanUrl(String text) {
    final urls = extractUrls(text);
    if (urls.isNotEmpty) return urls.first;
    return text.trim();
  }

  static bool isValid(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    return uri.host.isNotEmpty;
  }

  static bool isYouTube(String url) {
    final host = _host(url);
    return host == 'youtu.be' ||
        host.endsWith('youtube.com') ||
        host.endsWith('youtube-nocookie.com');
  }

  static bool isYouTubePlaylist(String url) {
    if (!isYouTube(url)) return false;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.path.contains('playlist')) return true;
    return uri.queryParameters.containsKey('list') &&
        !uri.queryParameters.containsKey('v');
  }

  static bool isSoundCloud(String url) => _host(url).endsWith('soundcloud.com');

  static bool isSoundCloudSet(String url) {
    if (!isSoundCloud(url)) return false;
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    return uri.path.contains('/sets/');
  }

  static bool isPlaylist(String url) =>
      isYouTubePlaylist(url) || isSoundCloudSet(url);

  static String? youtubeId(String url) {
    if (!isYouTube(url)) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    if (uri.host == 'youtu.be') {
      final id = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
      return _validYouTubeId(id) ? id : null;
    }
    final v = uri.queryParameters['v'];
    if (v != null && _validYouTubeId(v)) return v;

    final segments = uri.pathSegments;
    if (segments.length >= 2) {
      if (segments.first == 'shorts' ||
          segments.first == 'embed' ||
          segments.first == 'live' ||
          segments.first == 'v') {
        final id = segments[1];
        if (_validYouTubeId(id)) return id;
      }
    }
    return null;
  }

  static bool _validYouTubeId(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);

  static String? thumbnailFor(String url) {
    final id = youtubeId(url);
    if (id != null) return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
    return null;
  }

  static String platformName(String url) {
    final host = _host(url);
    if (isYouTube(url)) return 'YouTube';
    if (host.endsWith('tiktok.com')) return 'TikTok';
    if (host.endsWith('instagram.com')) return 'Instagram';
    if (host.endsWith('facebook.com') || host.endsWith('fb.watch')) return 'Facebook';
    if (host.endsWith('x.com') || host.endsWith('twitter.com')) return 'X';
    if (isSoundCloud(url)) return 'SoundCloud';
    if (host.endsWith('threads.net')) return 'Threads';
    if (host.endsWith('vimeo.com')) return 'Vimeo';
    if (host.endsWith('pinterest.com') || host.endsWith('pin.it')) return 'Pinterest';
    if (host.endsWith('reddit.com')) return 'Reddit';
    if (host.endsWith('twitch.tv')) return 'Twitch';
    if (host.endsWith('dailymotion.com') || host.endsWith('dai.ly')) return 'Dailymotion';
    if (host.isEmpty) return '';
    return host.replaceFirst('www.', '');
  }

  static String _host(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri?.host.toLowerCase() ?? '';
  }

  static String fileNameFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return 'ملف';
    var segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return uri.host.isEmpty ? 'ملف' : uri.host;
    var name = Uri.decodeComponent(segments.last);
    if (!name.contains('.') && uri.host.contains('youtube')) {
      name = 'فيديو يوتيوب';
    }
    return name;
  }

  static bool looksLikeDirectMedia(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final ext = uri.path.split('.').last.toLowerCase();
    return const {
      'mp4', 'm4v', 'mov', 'webm', 'mkv', 'avi', 'flv', 'ts',
      'mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac',
      'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'bmp',
      'pdf', 'zip', 'rar', '7z',
    }.contains(ext);
  }

  static bool isHls(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    return uri.path.toLowerCase().endsWith('.m3u8');
  }
}
