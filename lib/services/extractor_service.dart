import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/formatters.dart';
import '../core/url_helper.dart';
import '../models/media_models.dart';
import 'html_media_parser.dart';
import 'pc_bridge_service.dart';
import 'storage_service.dart';

/// محرك التحليل في Osaid File:
/// - عبر برنامج الكمبيوتر (yt-dlp) لكل المنصات مع الجودة والحجم.
/// - عبر سيرفر السحابة (نفس عقد جسر الكمبيوتر) عند غياب الكمبيوتر.
/// - على الجهاز: يوتيوب عبر youtube_explode_dart، والروابط المباشرة
///   وصفحات HTML عبر محلّل الوسائط المضمّن.
/// - جسر الكمبيوتر يبقى هو المسار الأقوى للمنصات المحمية، ولا يُكسر.
class ExtractorService {
  static const String _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  final PcBridgeService pc;
  final http.Client _client;
  final YoutubeExplode? _youtube;

  ExtractorService({PcBridgeService? pc, http.Client? client, YoutubeExplode? youtube})
      : pc = pc ?? PcBridgeService(),
        _client = client ?? http.Client(),
        _youtube = youtube;

  /// الترتيب: جسر الكمبيوتر إن كان متصلاً، ثم السحابة إن كانت
  /// مفعّلة، ثم التحليل على الجهاز. أي مسار ينجح يُرجع نتيجته
  /// فوراً؛ وإن فشلت الجسور كلها يُجرَّب الجهاز قبل رمي الخطأ.
  Future<MediaAnalysis> analyze(String url,
      {String? pcHost, String? cloudHost, String? cloudApiKey}) async {
    final host = pcHost?.trim() ?? '';
    final cloud = cloudHost?.trim() ?? '';
    Object? pcError;
    Object? cloudError;

    if (host.isNotEmpty) {
      try {
        final result = await pc.analyze(url, host);
        final analysis = _fromPc(url, result, bridgeHost: host);
        if (analysis.qualities.isNotEmpty) return analysis;
      } catch (error) {
        pcError = error;
      }
    }

    if (cloud.isNotEmpty) {
      try {
        final result =
            await pc.analyze(url, cloud, apiKey: cloudApiKey);
        final analysis = _fromPc(url, result, bridgeHost: cloud);
        if (analysis.qualities.isNotEmpty) return analysis;
      } catch (error) {
        cloudError = error;
      }
    }

    final local = await _localOrYouTube(url);
    if (local != null) return local;

    if (pcError != null) throw Exception(_friendlyPcError(pcError));
    if (cloudError != null) throw Exception(_friendlyCloudError(cloudError));

    if (UrlHelper.isYouTube(url)) {
      throw Exception(
        'تعذّر تحليل رابط يوتيوب على الجهاز.\n'
        'فعّل السحابة من الإعدادات، أو شغّل برنامج Osaid File على الكمبيوتر المتصل بنفس شبكة Wi-Fi.\n'
        'افتح الإعدادات ← السحابة، أو جسر الكمبيوتر ← «اكتشاف تلقائي» ثم أعد المحاولة.',
      );
    }
    if (UrlHelper.isHls(url) || url.toLowerCase().contains('.m3u8')) {
      throw Exception(
        'هذا الرابط بث HLS ويحتاج سيرفر السحابة أو برنامج Osaid File على الكمبيوتر لتنزيله.',
      );
    }
    throw Exception(
      'تعذر تحليل الرابط.\n'
      'فعّل السحابة من الإعدادات، أو شغّل برنامج Osaid File على الكمبيوتر على نفس الشبكة، أو الصق رابط ملف مباشر (MP4 / MP3 / صورة).',
    );
  }

  /// التحليل المحلي: يوتيوب أولاً عبر youtube_explode_dart، ثم الروابط
  /// المباشرة وصفحات HTML. أي فشل هنا يعيد null فيجرّب المتصل المسار التالي.
  Future<MediaAnalysis?> _localOrYouTube(String url) async {
    if (UrlHelper.isYouTube(url)) {
      final fromYouTube = await _tryYouTube(url);
      if (fromYouTube != null) return fromYouTube;
    }
    return _localAnalysis(url);
  }

  Future<MediaAnalysis?> _localAnalysis(String url) async {
    final direct = await _tryDirect(url);
    if (direct != null) return direct;
    return _tryPage(url);
  }

  /// تحليل يوتيوب على الجهاز مباشرة عبر youtube_explode_dart:
  /// العنوان والصورة المصغّرة والمدة، وتيارات muxed (فيديو+صوت معاً)
  /// بجوداتها، وتيارات صوت فقط. أي خطأ يعيد null فيجرّب المتصل
  /// المسار التالي (الصفحة، ثم الكمبيوتر، ثم رسالة الخطأ).
  /// ملاحظة: تيارات يوتيوب المدمجة لا تتجاوز 360p؛ الجودات الأعلى
  /// تبقى عبر جسر الكمبيوتر (yt-dlp يدمج الصورة والصوت هناك).
  Future<MediaAnalysis?> _tryYouTube(String url) async {
    final videoId = UrlHelper.youtubeId(url);
    if (videoId == null) return null;
    final yt = _youtube ?? YoutubeExplode();
    try {
      final video = await yt.videos
          .get(videoId)
          .timeout(const Duration(seconds: 30));
      final manifest = await yt.videos.streamsClient
          .getManifest(videoId)
          .timeout(const Duration(seconds: 30));

      final options = <QualityOption>[];

      final muxed = [...manifest.muxed]
        ..sort((a, b) {
          final byHeight = (HtmlMediaParser.parseHeight(b.qualityLabel) ?? 0)
              .compareTo(HtmlMediaParser.parseHeight(a.qualityLabel) ?? 0);
          if (byHeight != 0) return byHeight;
          return b.size.totalBytes.compareTo(a.size.totalBytes);
        });
      final seenHeights = <int>{};
      for (final stream in muxed) {
        final height =
            HtmlMediaParser.parseHeight(stream.qualityLabel) ?? 0;
        // نفس الجودة قد تأتي بأكثر من تيار؛ نحتفظ بالأكبر حجماً فقط.
        if (height > 0 && !seenHeights.add(height)) continue;
        final extension = stream.container == StreamContainer.mp4
            ? 'mp4'
            : stream.container == StreamContainer.webM
                ? 'webm'
                : 'mp4';
        options.add(QualityOption(
          id: 'yt-muxed-$height',
          label: height > 0 ? '${height}p' : 'فيديو',
          kind: QualityKind.video,
          height: height,
          extension: extension,
          url: stream.url.toString(),
          sizeBytes:
              stream.size.totalBytes > 0 ? stream.size.totalBytes : null,
        ));
      }

      final audios = [...manifest.audioOnly]
        ..sort((a, b) =>
            b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
      final seenAudio = <String>{};
      for (final stream in audios) {
        // يوتيوب لا يقدّم MP3 أصلاً؛ الصوت المتاح M4A (AAC) أو WebM (Opus).
        final extension = stream.container == StreamContainer.mp4
            ? 'm4a'
            : stream.container == StreamContainer.webM
                ? 'webm'
                : 'm4a';
        if (!seenAudio.add(extension)) continue;
        final kbps = stream.bitrate.bitsPerSecond ~/ 1000;
        options.add(QualityOption(
          id: 'yt-audio-$extension',
          label: kbps > 0
              ? 'صوت · ${extension.toUpperCase()} · $kbps kbps'
              : 'صوت · ${extension.toUpperCase()}',
          kind: QualityKind.audio,
          height: 0,
          extension: extension,
          url: stream.url.toString(),
          sizeBytes:
              stream.size.totalBytes > 0 ? stream.size.totalBytes : null,
        ));
      }

      if (options.isEmpty) return null;

      final thumbnails = video.thumbnails;
      final thumbnail = thumbnails.maxResUrl.isNotEmpty
          ? thumbnails.maxResUrl
          : thumbnails.highResUrl;
      return MediaAnalysis(
        url: url,
        title: video.title,
        site: 'YouTube',
        duration: Formatters.duration(video.duration),
        qualities: options,
        thumbnailUrl:
            thumbnail.isNotEmpty ? thumbnail : UrlHelper.thumbnailFor(url),
      );
    } catch (_) {
      return null;
    } finally {
      if (_youtube == null) yt.close();
    }
  }

  String _friendlyPcError(Object error) {
    var message = error.toString();
    if (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }
    return '$message\n\nتأكد أن برنامج Osaid File على الكمبيوتر يعمل، وأن الجهازين على نفس شبكة Wi-Fi.';
  }

  String _friendlyCloudError(Object error) {
    var message = error.toString();
    if (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }
    return '$message\n\nتأكد أن رابط السحابة صحيح في الإعدادات، وأن مفتاح API (إن كان للسيرفر مفتاح) صحيح.';
  }

  MediaAnalysis _fromPc(String url, PcAnalysis result, {String? bridgeHost}) {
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
      bridgeHost: bridgeHost,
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
      return HtmlMediaParser.parse(url, html);
    } catch (_) {
      return null;
    }
  }

  Map<String, String> get _requestHeaders => {
        'User-Agent': _userAgent,
        'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
        'Accept-Language': 'ar,en;q=0.8',
      };

  int _heightFromUrl(String url) {
    return HtmlMediaParser.parseHeight(url) ?? 0;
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

  void close() {
    _client.close();
    pc.close();
  }
}
