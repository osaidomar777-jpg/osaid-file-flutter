import 'dart:convert';

import '../core/formatters.dart';
import '../core/url_helper.dart';
import '../models/media_models.dart';

/// محلّل وسائط مضمّن لصفحات HTML — يعمل على الجهاز بدون كمبيوتر وبدون شبكة
/// في الاختبارات (يأخذ نص HTML جاهزاً).
///
/// يقرأ، بالترتيب:
/// 1. وسوم Open Graph / Twitter (og:video و og:audio و og:image).
/// 2. كتل JSON-LD من نوع VideoObject / AudioObject / ImageObject.
/// 3. وسوم <video> و <audio> ومصادر <source> داخلها.
/// 4. مفاتيح JSON مضمّنة في الصفحة (video_url و playUrl و playAddr …).
/// 5. روابط ملفات مباشرة ظاهرة في HTML
///    (.mp4 و .webm و .mov و .mp3 و .m4a و .jpg و .png و .webp …).
///
/// الفكرة العامة مستوحاة من GenericExtractor في مشروع NimbleClip (MIT):
/// لا يُعرض ملصق الصورة (og:image) كخيار تنزيل مستقل عندما يوجد فيديو
/// أو صوت في الصفحة — الملصق يبقى صورة مصغّرة فقط، حتى لا يخيَّر
/// المستخدم بين فيديو وصورة الملصق نفسها. الكود هنا مكتوب من الصفر
/// بأسلوب Osaid File، وليس نسخاً حرفياً.
class HtmlMediaParser {
  static const _videoExts = {'mp4', 'm4v', 'mov', 'webm', 'mkv'};
  static const _audioExts = {'mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac'};
  static const _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'avif'};

  static const _videoKeys = {
    'video_url',
    'videoUrl',
    'playUrl',
    'playAddr',
    'downloadAddr',
    'contentUrl',
  };
  static const _audioKeys = {'audio_url', 'audioUrl', 'musicUrl'};
  static const _imageKeys = {'image_url', 'imageUrl', 'posterUrl'};

  /// يحلّل صفحة HTML كاملة ويعيد نتيجة التحليل، أو null إن لم يجد أي وسائط.
  static MediaAnalysis? parse(String pageUrl, String html) {
    final base = Uri.tryParse(pageUrl);
    final meta = _metaContents(html);

    final videos = <_FoundMedia>[];
    final audios = <_FoundMedia>[];
    final images = <_FoundMedia>[];

    void addVideo(String? raw, {int height = 0}) {
      final url = _absolute(base, raw);
      if (url == null || UrlHelper.isHls(url)) return;
      if (videos.any((v) => v.url == url)) return;
      videos.add(_FoundMedia(url, height: height));
    }

    void addAudio(String? raw) {
      final url = _absolute(base, raw);
      if (url == null || UrlHelper.isHls(url)) return;
      if (audios.any((a) => a.url == url)) return;
      audios.add(_FoundMedia(url));
    }

    void addImage(String? raw, {int width = 0, int height = 0}) {
      final url = _absolute(base, raw);
      if (url == null) return;
      if (images.any((i) => i.url == url)) return;
      images.add(_FoundMedia(url, width: width, height: height));
    }

    // 1) Open Graph / Twitter.
    for (final key in const [
      'og:video:secure_url',
      'og:video:url',
      'og:video',
      'twitter:player:stream',
    ]) {
      addVideo(meta[key], height: parseHeight(meta[key] ?? '') ?? 0);
    }
    for (final key in const [
      'og:audio:secure_url',
      'og:audio:url',
      'og:audio',
    ]) {
      addAudio(meta[key]);
    }
    final ogImages = <String>[];
    for (final key in const [
      'og:image:secure_url',
      'og:image:url',
      'og:image',
      'twitter:image',
    ]) {
      final value = meta[key];
      if (value != null && value.startsWith('http')) ogImages.add(value);
    }

    // 2) JSON-LD.
    var jsonLdDuration = '';
    var jsonLdThumbnail = '';
    for (final block in _jsonLdBlocks(html)) {
      final decoded = _tryJson(block);
      if (decoded == null) continue;
      _walkJsonLd(decoded, addVideo, addAudio, addImage,
          onDuration: (value) {
        if (jsonLdDuration.isEmpty) jsonLdDuration = value;
      }, onThumbnail: (value) {
        if (jsonLdThumbnail.isEmpty) jsonLdThumbnail = value;
      });
    }

    // 3) وسوم <video> و <audio>.
    for (final match
        in RegExp(r'<(video|audio)\b([^>]*)>(.*?)</\1>', caseSensitive: false, dotAll: true)
            .allMatches(html)) {
      final tag = (match.group(1) ?? '').toLowerCase();
      final attrs = match.group(2) ?? '';
      final inner = match.group(3) ?? '';
      final poster = _attribute(attrs, 'poster');
      if (tag == 'video' && poster != null) {
        if (jsonLdThumbnail.isEmpty) jsonLdThumbnail = poster;
      }
      final sources = <String?>[
        _attribute(attrs, 'src'),
        for (final source in RegExp(r'''<source\b[^>]*>''', caseSensitive: false)
            .allMatches(inner))
          _attribute(source.group(0) ?? '', 'src'),
      ];
      for (final src in sources) {
        if (tag == 'video') {
          addVideo(src, height: parseHeight(src ?? '') ?? 0);
        } else {
          addAudio(src);
        }
      }
    }

    // 4) مفاتيح JSON مضمّنة في الصفحة. نوع الوسائط يحدَّد بامتداد الرابط
    // أولاً (playUrl قد يكون فيديو في TikTok أو صوتاً في مشغّل آخر)،
    // واسم المفتاح fallback فقط عندما لا يدل الامتداد على نوع.
    // مفاتيح أخرى مثل thumbnailUrl تُتجاهل تماماً حتى لو كان امتدادها
    // صورة — إنها ملصقات لا خيارات تنزيل.
    for (final match in RegExp(
            r'''"([A-Za-z_]+)"\s*:\s*"((?:[^"\\]|\\.)*)"''')
        .allMatches(html)) {
      final key = match.group(1) ?? '';
      if (!_videoKeys.contains(key) &&
          !_audioKeys.contains(key) &&
          !_imageKeys.contains(key)) {
        continue;
      }
      final value = _decodeJsonEscapes(match.group(2) ?? '');
      if (!value.startsWith('http')) continue;
      final ext = _extensionOf(Uri.tryParse(value) ?? Uri());
      if (ext != null && _videoExts.contains(ext)) {
        addVideo(value, height: parseHeight(value) ?? 0);
      } else if (ext != null && _audioExts.contains(ext)) {
        addAudio(value);
      } else if (ext != null && _imageExts.contains(ext)) {
        addImage(value);
      } else if (_videoKeys.contains(key)) {
        addVideo(value, height: parseHeight(value) ?? 0);
      } else if (_audioKeys.contains(key)) {
        addAudio(value);
      } else if (_imageKeys.contains(key)) {
        addImage(value);
      }
    }

    // 5) روابط ملفات مباشرة ظاهرة في HTML. ملصق الصفحة (og:image)
    // ليس وسائط للمستخدم، فلا نعيده كخيار صورة من هذا المسح.
    final posterUrls = {
      ...ogImages,
      if (jsonLdThumbnail.isNotEmpty) jsonLdThumbnail,
    };
    var directVideos = 0;
    var directAudios = 0;
    var directImages = 0;
    for (final match
        in RegExp(r'''https?://[^\s"'<>\\]+''').allMatches(html)) {
      final raw = _unescape(match.group(0) ?? '');
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;
      final ext = _extensionOf(uri);
      if (ext == null) continue;
      if (_videoExts.contains(ext)) {
        if (directVideos >= 10) continue;
        final before = videos.length;
        addVideo(raw, height: parseHeight(raw) ?? 0);
        if (videos.length > before) directVideos++;
      } else if (_audioExts.contains(ext)) {
        if (directAudios >= 10) continue;
        final before = audios.length;
        addAudio(raw);
        if (audios.length > before) directAudios++;
      } else if (_imageExts.contains(ext)) {
        if (posterUrls.contains(raw)) continue;
        // روابط واجهة الموقع (شعارات وأيقونات) ليست وسائط للمستخدم.
        final lower = raw.toLowerCase();
        if (lower.contains('logo') ||
            lower.contains('icon') ||
            lower.contains('favicon') ||
            lower.contains('sprite') ||
            lower.contains('avatar')) {
          continue;
        }
        if (directImages >= 5) continue;
        final before = images.length;
        addImage(raw);
        if (images.length > before) directImages++;
      }
    }

    // ملصق og:image خيار تنزيل فقط عندما لا يوجد فيديو ولا صوت في الصفحة.
    if (videos.isEmpty && audios.isEmpty) {
      for (final image in ogImages) {
        addImage(image);
      }
    }

    if (videos.isEmpty && audios.isEmpty && images.isEmpty) return null;

    videos.sort((a, b) => b.height.compareTo(a.height));

    final title = meta['og:title'] ??
        meta['twitter:title'] ??
        _titleTag(html) ??
        UrlHelper.fileNameFromUrl(pageUrl);
    final caption = meta['og:description'];
    final thumbnail = ogImages.isNotEmpty
        ? ogImages.first
        : (jsonLdThumbnail.isNotEmpty
            ? jsonLdThumbnail
            : UrlHelper.thumbnailFor(pageUrl));
    final duration = jsonLdDuration.isNotEmpty
        ? _isoDuration(jsonLdDuration)
        : '';

    final options = <QualityOption>[];
    for (final media in videos) {
      options.add(QualityOption(
        id: 'html-video-${options.length}',
        label: media.height > 0 ? '${media.height}p' : 'فيديو',
        kind: QualityKind.video,
        height: media.height,
        extension: _extensionOf(Uri.tryParse(media.url) ?? Uri()) ?? 'mp4',
        url: media.url,
        headers: _mediaHeaders(pageUrl),
      ));
    }
    for (final media in audios) {
      final ext = _extensionOf(Uri.tryParse(media.url) ?? Uri()) ?? 'mp3';
      options.add(QualityOption(
        id: 'html-audio-${options.length}',
        label: 'صوت · ${ext.toUpperCase()}',
        kind: QualityKind.audio,
        height: 0,
        extension: ext,
        url: media.url,
        headers: _mediaHeaders(pageUrl),
      ));
    }
    for (final media in images) {
      final ext = _extensionOf(Uri.tryParse(media.url) ?? Uri()) ?? 'jpg';
      final dimensions = media.width > 0 && media.height > 0
          ? ' · ${media.width}×${media.height}'
          : '';
      options.add(QualityOption(
        id: 'html-image-${options.length}',
        label: 'صورة$dimensions',
        kind: QualityKind.image,
        height: media.height,
        extension: ext,
        url: media.url,
        headers: _mediaHeaders(pageUrl),
      ));
    }

    return MediaAnalysis(
      url: pageUrl,
      title: title,
      site: UrlHelper.platformName(pageUrl),
      duration: duration,
      qualities: options,
      thumbnailUrl: thumbnail,
      caption: caption,
    );
  }

  /// الارتفاع بالبكسل المستنتج من نص مثل "1080p" أو "1920x1080" أو
  /// "HD 1080p" أو اسم طبقة مثل "Original" و "4K" و "HD" — الفكرة من
  /// QualityHelper في NimbleClip (MIT)، والصياغة هنا خاصة بـ Osaid File.
  static int? parseHeight(String text) {
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    final progressive =
        RegExp(r'(\d{3,4})\s*p').firstMatch(lower) ??
            RegExp(r'\d{3,4}\s*[x×]\s*(\d{3,4})').firstMatch(lower);
    if (progressive != null) {
      final value = int.tryParse(progressive.group(1) ?? '');
      if (value != null && value >= 100 && value <= 4320) return value;
    }
    // رقم جودة قياسي في اسم ملف مثل v1080.mp4 (بدون حرف p).
    final fileHeight =
        RegExp(r'(\d{3,4})\.(?:mp4|m4v|mov|webm|mkv)\b').firstMatch(lower);
    if (fileHeight != null) {
      final value = int.tryParse(fileHeight.group(1) ?? '');
      if (value != null &&
          const {144, 240, 360, 480, 540, 720, 1080, 1440, 2160, 4320}
              .contains(value)) {
        return value;
      }
    }
    const named = {
      'original': 2160,
      'source': 2160,
      'uhd': 2160,
      '4k': 2160,
      'fhd': 1080,
      'fullhd': 1080,
      'hd': 720,
      'sd': 480,
      'ld': 360,
      'low': 240,
    };
    for (final entry in named.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(lower)) return entry.value;
    }
    return null;
  }

  // ---- JSON-LD ----

  static Iterable<String> _jsonLdBlocks(String html) sync* {
    final pattern = RegExp(
      '''<script[^>]+type=["']application/ld\\+json["'][^>]*>(.*?)</script>''',
      caseSensitive: false,
      dotAll: true,
    );
    for (final match in pattern.allMatches(html)) {
      yield match.group(1) ?? '';
    }
  }

  static dynamic _tryJson(String text) {
    try {
      return jsonDecode(text.trim());
    } catch (_) {
      return null;
    }
  }

  static void _walkJsonLd(
    dynamic node,
    void Function(String? url, {int height}) addVideo,
    void Function(String? url) addAudio,
    void Function(String? url, {int width, int height}) addImage, {
    required void Function(String value) onDuration,
    required void Function(String value) onThumbnail,
  }) {
    if (node is List) {
      for (final entry in node) {
        _walkJsonLd(entry, addVideo, addAudio, addImage,
            onDuration: onDuration, onThumbnail: onThumbnail);
      }
      return;
    }
    if (node is! Map) return;
    final type = (node['@type'] ?? '').toString();
    // contentUrl وحده ملف وسائط. embedUrl و url قد يكونان صفحة مشغّل
    // (مثل صفحة تضمين يوتيوب) وليسا ملفاً قابلاً للتنزيل، فلا نضيفهما.
    final contentUrl = node['contentUrl'] is String
        ? node['contentUrl'] as String
        : null;
    final imageUrl = contentUrl ??
        (node['url'] is String ? node['url'] as String : null);
    final width = _intField(node, ['width']);
    final height = _intField(node, ['height']);
    final duration = _stringField(node, ['duration']);
    if (duration != null && duration.isNotEmpty) onDuration(duration);
    final thumbnail = _stringField(node, ['thumbnailUrl', 'thumbnail']);
    if (thumbnail != null && thumbnail.isNotEmpty) onThumbnail(thumbnail);
    if (type.contains('VideoObject')) {
      addVideo(contentUrl, height: height);
    } else if (type.contains('AudioObject')) {
      addAudio(contentUrl);
    } else if (type.contains('ImageObject')) {
      addImage(imageUrl, width: width, height: height);
    }
    for (final value in node.values) {
      _walkJsonLd(value, addVideo, addAudio, addImage,
          onDuration: onDuration, onThumbnail: onThumbnail);
    }
  }

  static String? _stringField(Map node, List<String> keys) {
    for (final key in keys) {
      final value = node[key];
      if (value is String && value.isNotEmpty) return value;
      if (value is Map) {
        final nested = _stringField(value, ['url', 'contentUrl']);
        if (nested != null) return nested;
      }
      if (value is List && value.isNotEmpty && value.first is String) {
        return value.first as String;
      }
    }
    return null;
  }

  static int _intField(Map node, List<String> keys) {
    for (final key in keys) {
      final value = node[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  // ---- HTML helpers ----

  static Map<String, String> _metaContents(String html) {
    final found = <String, String>{};
    final metaTag = RegExp(r'<meta\b[^>]*>', caseSensitive: false);
    final attribute = RegExp(
      r'''([a-zA-Z:_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
    );
    for (final tag in metaTag.allMatches(html)) {
      String? name;
      String? content;
      for (final attr in attribute.allMatches(tag.group(0) ?? '')) {
        final value = attr.group(2) ?? attr.group(3) ?? '';
        switch ((attr.group(1) ?? '').toLowerCase()) {
          case 'property':
          case 'name':
            name = value.toLowerCase();
          case 'content':
            content = _unescape(value);
        }
      }
      if (name != null && content != null && content.isNotEmpty) {
        found.putIfAbsent(name, () => content!);
      }
    }
    return found;
  }

  static String? _titleTag(String html) {
    final match = RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false)
        .firstMatch(html);
    if (match == null) return null;
    final value = _unescape(match.group(1) ?? '').trim();
    return value.isEmpty ? null : value;
  }

  static String? _attribute(String tag, String name) {
    final match = RegExp(
      '''$name\\s*=\\s*(?:"([^"]*)"|'([^']*)')''',
      caseSensitive: false,
    ).firstMatch(tag);
    if (match == null) return null;
    final value = match.group(1) ?? match.group(2) ?? '';
    return value.isEmpty ? null : _unescape(value);
  }

  static String? _absolute(Uri? base, String? raw) {
    if (raw == null) return null;
    final value = _unescape(raw.trim());
    if (value.isEmpty || value.startsWith('data:')) return null;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    if (base == null) return null;
    if (value.startsWith('//')) return '${base.scheme}:$value';
    return base.resolve(value).toString();
  }

  static String? _extensionOf(Uri uri) {
    if (uri.pathSegments.isEmpty) return null;
    final name = uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    if (ext.length > 5 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) return null;
    return ext;
  }

  static String _unescape(String value) {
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

  static String _decodeJsonEscapes(String value) {
    var result = _unescape(value);
    result = result.replaceAllMapped(
      RegExp(r'\\u([0-9a-fA-F]{4})'),
      (match) => String.fromCharCode(
        int.parse(match.group(1)!, radix: 16),
      ),
    );
    return result
        .replaceAll('\\"', '"')
        .replaceAll('\\\\', '\\');
  }

  static String _isoDuration(String value) {
    final match = RegExp(
      r'PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) return '';
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    return Formatters.duration(
      Duration(hours: hours, minutes: minutes, seconds: seconds),
    );
  }

  static Map<String, String> _mediaHeaders(String pageUrl) => {
        'User-Agent':
            'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
        'Referer': pageUrl,
      };
}

class _FoundMedia {
  final String url;
  final int width;
  final int height;
  const _FoundMedia(this.url, {this.width = 0, this.height = 0});
}
