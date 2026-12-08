import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:osaid_file/core/formatters.dart';
import 'package:osaid_file/core/search_text.dart';
import 'package:osaid_file/core/url_helper.dart';
import 'package:osaid_file/models/media_models.dart';
import 'package:osaid_file/services/audio_tag_service.dart';
import 'package:osaid_file/services/download_helpers.dart';
import 'package:osaid_file/services/html_media_parser.dart';
import 'package:osaid_file/services/media_selection.dart';
import 'package:osaid_file/services/playlist_expander.dart';
import 'package:osaid_file/services/settings_provider.dart';
import 'package:osaid_file/services/storage_service.dart';

void main() {
  group('استخراج الروابط', () {
    test('يستخرج الروابط من نص ملصق ويحذف التكرار', () {
      const text = 'شاهد https://youtu.be/dQw4w9WgXcQ ثم '
          'https://example.com/file.mp4! وكرر https://youtu.be/dQw4w9WgXcQ';
      final urls = UrlHelper.extractUrls(text);
      expect(urls.length, 2);
      expect(urls.first, 'https://youtu.be/dQw4w9WgXcQ');
      expect(urls.last, 'https://example.com/file.mp4');
    });

    test('يحافظ على 20 رابطاً كحد أقصى', () {
      final text = List.generate(25, (i) => 'https://example.com/$i.mp4').join('\n');
      final urls = UrlHelper.extractUrls(text);
      expect(urls.length, UrlHelper.maximumBatchUrls);
      expect(urls.first, 'https://example.com/0.mp4');
      expect(urls.last, 'https://example.com/19.mp4');
    });

    test('يميز يوتيوب وقوائم التشغيل وساوند كلاود', () {
      expect(UrlHelper.isYouTube('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), isTrue);
      expect(UrlHelper.youtubeId('https://youtu.be/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(UrlHelper.thumbnailFor('https://youtu.be/dQw4w9WgXcQ'),
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(
        UrlHelper.isYouTubePlaylist('https://www.youtube.com/playlist?list=PL123'),
        isTrue,
      );
      expect(
        UrlHelper.isSoundCloudSet('https://soundcloud.com/artist/sets/mix'),
        isTrue,
      );
      expect(UrlHelper.platformName('https://www.tiktok.com/@a/video/1'), 'TikTok');
    });

    test('يرفض الروابط غير الصالحة', () {
      expect(UrlHelper.isValid('ليس رابطاً'), isFalse);
      expect(UrlHelper.isValid('ftp://example.com/a.mp4'), isFalse);
      expect(UrlHelper.isValid('https://example.com/a.mp4'), isTrue);
    });

    test('يقترح اسم مجموعة ساوند كلاود', () {
      expect(
        PlaylistExpander.playlistHint('https://soundcloud.com/artist/sets/my-mix'),
        'my-mix',
      );
    });
  });

  group('تنسيق الأحجام', () {
    test('يعرض البايت والكيلوبايت والميغابايت', () {
      expect(Formatters.bytes(0), '—');
      expect(Formatters.bytes(512), '512 B');
      expect(Formatters.bytes(1024), '1.00 KB');
      expect(Formatters.bytes(5 * 1024 * 1024), '5.00 MB');
    });

    test('يعرض المدة', () {
      expect(Formatters.duration(const Duration(minutes: 3, seconds: 7)), '3:07');
      expect(
        Formatters.duration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(Formatters.duration(Duration.zero), '');
    });
  });

  group('نماذج التنزيل', () {
    test('اختيار أفضل جودة فيديو', () {
      const analysis = MediaAnalysis(
        url: 'https://example.com/v',
        title: 'فيديو',
        site: 'Example',
        duration: '1:00',
        qualities: [
          QualityOption(
            id: '720',
            label: '720p',
            kind: QualityKind.video,
            height: 720,
            extension: 'mp4',
            url: 'https://example.com/v',
            sizeBytes: 2000,
          ),
          QualityOption(
            id: '1080',
            label: '1080p',
            kind: QualityKind.video,
            height: 1080,
            extension: 'mp4',
            url: 'https://example.com/v',
            sizeBytes: 4000,
          ),
          QualityOption(
            id: 'mp3',
            label: 'صوت',
            kind: QualityKind.audio,
            height: 0,
            extension: 'mp3',
            url: 'https://example.com/v',
            sizeBytes: 500,
          ),
        ],
      );

      expect(analysis.bestVideo?.id, '1080');
      expect(analysis.bestAudio?.id, 'mp3');
      expect(analysis.sizeText, '3.91 KB');
    });

    test('يحفظ المهمة ويستعيدها من JSON', () {
      final task = DownloadTask(
        id: '1',
        url: 'https://example.com/a.mp4',
        title: 'مقطع',
        site: 'Example',
        kind: QualityKind.video,
        qualityLabel: '1080p',
        createdAt: DateTime(2026, 1, 2, 3, 4, 5),
        totalBytes: 2048,
        receivedBytes: 1024,
        status: TaskStatus.failed,
        downloadUrl: 'https://example.com/a.mp4',
        extension: 'mp4',
      );
      final restored = DownloadTask.fromJson(task.toJson());
      expect(restored.title, 'مقطع');
      expect(restored.totalBytes, 2048);
      expect(restored.status, TaskStatus.failed);
      expect(restored.extension, 'mp4');
    });

    test('يعيد التنزيل غير المكتمل إلى حالة فشل', () {
      final restored = DownloadTask.fromJson({
        'id': '2',
        'url': 'https://example.com/b.mp4',
        'title': 'غير مكتمل',
        'site': 'Example',
        'kind': 'video',
        'qualityLabel': '720p',
        'status': 'downloading',
        'createdAt': DateTime(2026, 1, 1).toIso8601String(),
      });
      expect(restored.status, TaskStatus.failed);
      expect(restored.error, isNotNull);
    });
  });

  group('أسماء الملفات', () {
    test('ينظف الرموز غير المسموحة', () {
      expect(
        StorageService.sanitizeFileName('  فيديو: Osaid/File?.mp4  '),
        'فيديو_ Osaid_File_.mp4',
      );
    });

    test('يستخرج نوع الملف من MIME والامتداد', () {
      expect(StorageService.kindForMime('video/mp4', 'a.bin'), QualityKind.video);
      expect(StorageService.kindForMime('', 'a.mp3'), QualityKind.audio);
      expect(StorageService.kindForMime('', 'a.heic'), QualityKind.image);
      expect(StorageService.kindForMime('', 'a.zip'), QualityKind.file);
    });

    test('يقرأ اسم الملف من content-disposition', () {
      expect(
        StorageService.fileNameFromDisposition(
          "attachment; filename*=UTF-8''%D9%81%D9%8A%D8%AF%D9%8A%D9%88.mp4",
        ),
        'فيديو.mp4',
      );
      expect(
        StorageService.fileNameFromDisposition('attachment; filename="clip.mp4"'),
        'clip.mp4',
      );
    });
  });

  group('محلّل HTML المضمّن', () {
    test('يستخرج فيديو JSON-LD و<video> وروابط مباشرة ويرتبها', () {
      const html = '''
<html><head>
<meta property="og:title" content="مقطع تجريبي">
<meta property="og:image" content="https://example.com/poster.jpg">
<script type="application/ld+json">
{"@context":"https://schema.org","@type":"VideoObject","name":"مقطع",
 "contentUrl":"https://cdn.example.com/v720.mp4","height":720,
 "duration":"PT1M30S","thumbnailUrl":"https://example.com/thumb.jpg"}
</script>
</head><body>
<video><source src="https://cdn.example.com/v1080.mp4"></video>
<p>شاهد https://cdn.example.com/v720.mp4 مباشرة</p>
</body></html>
''';
      final analysis =
          HtmlMediaParser.parse('https://example.com/page', html);
      expect(analysis, isNotNull);
      expect(analysis!.title, 'مقطع تجريبي');
      expect(analysis.duration, '1:30');
      // الفيديو مكرر في JSON-LD والرابط المباشر: يظهر مرة واحدة.
      expect(analysis.videoOptions.length, 2);
      expect(analysis.sortedOptionsFor(QualityKind.video).first.height, 1080);
      expect(analysis.sortedOptionsFor(QualityKind.video).last.height, 720);
      // ملصق og:image لا يُعرض كخيار تنزيل عندما يوجد فيديو.
      expect(analysis.imageOptions, isEmpty);
      expect(analysis.isImageOnly, isFalse);
      expect(analysis.availableKinds, [QualityKind.video]);
    });

    test('يكتشف صفحة صورة فقط ويعرض نوع صورة وحده', () {
      const html = '''
<html><head>
<meta property="og:title" content="صورة جميلة">
<meta property="og:image" content="https://example.com/photo.jpg">
</head><body><img src="https://example.com/photo.jpg"></body></html>
''';
      final analysis =
          HtmlMediaParser.parse('https://example.com/photo-page', html);
      expect(analysis, isNotNull);
      expect(analysis!.isImageOnly, isTrue);
      expect(analysis.availableKinds, [QualityKind.image]);
      expect(analysis.imageOptions.length, 1);
      expect(analysis.videoOptions, isEmpty);
      expect(analysis.audioOptions, isEmpty);
    });

    test('يستخرج الصوت من og:audio ومن مفاتيح JSON مضمّنة', () {
      const html = '''
<html><head>
<meta property="og:audio" content="https://example.com/song.mp3">
<meta property="og:title" content="أغنية">
</head><body>
<script>var data = {"playUrl":"https:\\/\\/cdn.example.com\\/track.m4a","video_url":"https://cdn.example.com/clip.mp4?a=1&amp;b=2"};</script>
</body></html>
''';
      final analysis =
          HtmlMediaParser.parse('https://example.com/song', html);
      expect(analysis, isNotNull);
      expect(analysis!.audioOptions.length, 2);
      expect(analysis.videoOptions.length, 1);
      expect(analysis.videoOptions.first.url,
          'https://cdn.example.com/clip.mp4?a=1&b=2');
      expect(analysis.isImageOnly, isFalse);
    });

    test('يعيد null عندما لا توجد وسائط في الصفحة', () {
      const html =
          '<html><head><title>صفحة عادية</title></head><body>نص فقط</body></html>';
      expect(HtmlMediaParser.parse('https://example.com/plain', html), isNull);
    });

    test('يحلّل ارتفاع الجودة من التسميات', () {
      expect(HtmlMediaParser.parseHeight('1080p'), 1080);
      expect(HtmlMediaParser.parseHeight('HD 720p'), 720);
      expect(HtmlMediaParser.parseHeight('1920x1080'), 1080);
      expect(HtmlMediaParser.parseHeight('https://cdn.example.com/v1080.mp4'),
          1080);
      expect(HtmlMediaParser.parseHeight('Original'), 2160);
      expect(HtmlMediaParser.parseHeight('4K'), 2160);
      expect(HtmlMediaParser.parseHeight('HD'), 720);
      expect(HtmlMediaParser.parseHeight('بدون جودة'), isNull);
    });
  });

  group('اختيار نوع التنزيل والجودة', () {
    const analysis = MediaAnalysis(
      url: 'https://example.com/v',
      title: 'مقطع',
      site: 'Example',
      duration: '1:00',
      qualities: [
        QualityOption(
          id: '720',
          label: '720p',
          kind: QualityKind.video,
          height: 720,
          extension: 'mp4',
          url: 'https://example.com/v720.mp4',
          sizeBytes: 2000,
        ),
        QualityOption(
          id: '1080',
          label: '1080p',
          kind: QualityKind.video,
          height: 1080,
          extension: 'mp4',
          url: 'https://example.com/v1080.mp4',
          sizeBytes: 4000,
        ),
        QualityOption(
          id: 'mp3',
          label: 'صوت · MP3',
          kind: QualityKind.audio,
          height: 0,
          extension: 'mp3',
          url: 'https://example.com/a.mp3',
          sizeBytes: 500,
        ),
        QualityOption(
          id: 'img',
          label: 'صورة',
          kind: QualityKind.image,
          height: 0,
          extension: 'jpg',
          url: 'https://example.com/poster.jpg',
          sizeBytes: 9000,
        ),
      ],
    );

    test('الأنواع المتاحة بالترتيب فيديو ثم صوت ثم صورة', () {
      expect(
        analysis.availableKinds,
        [QualityKind.video, QualityKind.audio, QualityKind.image],
      );
      expect(analysis.isImageOnly, isFalse);
      expect(analysis.bestFor(QualityKind.video)?.id, '1080');
      expect(analysis.bestFor(QualityKind.audio)?.id, 'mp3');
    });

    test('ترتيب الفيديو من الأعلى جودة أولاً', () {
      final sorted = analysis.sortedOptionsFor(QualityKind.video);
      expect(sorted.map((o) => o.id).toList(), ['1080', '720']);
    });

    test('الاختيار الافتراضي يفضّل الفيديو على الصورة ولو كانت أكبر', () {
      final item = AnalysisItem(id: '1', url: analysis.url);
      // الصورة هنا أكبر حجماً (9000) من الفيديو، ومع ذلك لا تفوز عليه.
      expect(item.qualityFor(analysis)?.id, '1080');
      expect(analysis.sizeText, '3.91 KB');
    });

    test('بدون فيديو يفضّل الصوت على الصورة', () {
      const audioOnly = MediaAnalysis(
        url: 'https://example.com/s',
        title: 'صوت',
        site: 'Example',
        duration: '',
        qualities: [
          QualityOption(
            id: 'img',
            label: 'صورة',
            kind: QualityKind.image,
            height: 0,
            extension: 'jpg',
            url: 'https://example.com/poster.jpg',
          ),
          QualityOption(
            id: 'mp3',
            label: 'صوت · MP3',
            kind: QualityKind.audio,
            height: 0,
            extension: 'mp3',
            url: 'https://example.com/a.mp3',
          ),
        ],
      );
      final item = AnalysisItem(id: '2', url: audioOnly.url);
      expect(item.qualityFor(audioOnly)?.id, 'mp3');
      expect(item.qualityFor(audioOnly, preferred: QualityKind.image)?.id,
          'img');
    });
  });

  group('البحث مع التشكيل (NimbleClip)', () {
    test('يطابق العنوان متجاهلاً حالة الأحرف والتشكيل', () {
      expect(foldForSearch('مُقطَعُ الأنمي'), 'مقطع الانمي');
      expect(foldForSearch('Tiếng Việt'), 'tieng viet');
      expect(matchesSearch('Rick Astley - Never Gonna Give You Up', 'never gonna'),
          isTrue);
      expect(matchesSearch('مقطع الأنمي', 'الانمي'), isTrue);
      expect(matchesSearch('مقطع الأنمي', 'غير موجود'), isFalse);
      expect(matchesSearch('أي عنوان', ''), isTrue);
    });
  });

  group('منتقي الوسائط المتعددة', () {
    const analysis = MediaAnalysis(
      url: 'https://example.com/post',
      title: 'منشور',
      site: 'Instagram',
      duration: '',
      qualities: [
        QualityOption(
          id: 'v1-1080',
          label: '1080p',
          kind: QualityKind.video,
          height: 1080,
          extension: 'mp4',
          url: 'https://cdn.example.com/clip1.mp4',
        ),
        QualityOption(
          id: 'v1-720',
          label: '720p',
          kind: QualityKind.video,
          height: 720,
          extension: 'mp4',
          url: 'https://cdn.example.com/clip1.mp4',
        ),
        QualityOption(
          id: 'v2',
          label: 'فيديو',
          kind: QualityKind.video,
          height: 0,
          extension: 'mp4',
          url: 'https://cdn.example.com/clip2.mp4',
        ),
        QualityOption(
          id: 'img1',
          label: 'صورة',
          kind: QualityKind.image,
          height: 0,
          extension: 'jpg',
          url: 'https://cdn.example.com/photo1.jpg',
        ),
        QualityOption(
          id: 'img2',
          label: 'صورة',
          kind: QualityKind.image,
          height: 0,
          extension: 'jpg',
          url: 'https://cdn.example.com/photo2.jpg',
        ),
      ],
    );

    test('يجمع جودات الفيديو الواحد في عنصر واحد', () {
      final entries = buildPickerEntries(analysis);
      expect(entries.length, 4); // فيديوان + صورتان
      final first = entries.firstWhere((e) => e.kind == QualityKind.video);
      expect(first.options.length, 2);
      expect(first.best.id, 'v1-1080');
    });

    test('يختار المحدد فقط وبأفضل جودة', () {
      final entries = buildPickerEntries(analysis);
      final chosen = pickDownloads(
        analysis: analysis,
        selectedKeys: {entries.first.key, entries.last.key},
      );
      expect(chosen.length, 2);
      expect(chosen.first.id, 'v1-1080');
      expect(chosen.last.id, 'img2');
    });

    test('الصوت المختار يرجع وحده دون الوسائط المرئية', () {
      const audio = QualityOption(
        id: 'mp3',
        label: 'صوت',
        kind: QualityKind.audio,
        height: 0,
        extension: 'mp3',
        url: 'https://cdn.example.com/a.mp3',
      );
      final chosen = pickDownloads(
        analysis: analysis,
        selectedKeys: {'video:https://cdn.example.com/clip1.mp4'},
        selectedQuality: audio,
      );
      expect(chosen, [audio]);
    });
  });

  group('تسمية الملفات والتحقق من الوسائط', () {
    test('اسم المنصة + معرّف قصير', () {
      expect(
        platformFileName(site: 'YouTube', id: 'abc-123_def456789', extension: 'mp4'),
        'youtube_abc123def456.mp4',
      );
      expect(
        platformFileName(site: 'TikTok', id: 'x', extension: ''),
        'tiktok_x.mp4',
      );
      expect(
        platformFileName(site: 'X', id: 'id1', extension: 'jpg'),
        'x_id1.jpg',
      );
    });

    test('يكشف ملف MP4 صالحاً وصفحة HTML على أنها خطأ', () {
      final mp4 = <int>[
        0, 0, 0, 24,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x69, 0x73, 0x6F, 0x6D,
      ];
      expect(validateMediaBytes(mp4, 'mp4'), isNull);
      final html = '<!doctype html><html><body>error</body></html>'.codeUnits;
      expect(validateMediaBytes(html, 'mp4'), isNotNull);
      expect(validateMediaBytes([0xFF, 0xD8, 0xFF, 0xE0], 'jpg'), isNull);
      expect(validateMediaBytes([1, 2, 3], 'jpg'), isNotNull);
      expect(validateMediaBytes([], 'mp4'), isNotNull);
    });

    test('ينسق وقت SRT ويبني ملفاً', () {
      expect(srtTimestamp(const Duration(minutes: 1, seconds: 23, milliseconds: 456)),
          '00:01:23,456');
      final srt = buildSrt([
        (start: Duration.zero, end: const Duration(seconds: 2), text: 'مرحباً'),
        (start: const Duration(seconds: 2), end: const Duration(seconds: 4), text: '  '),
      ]);
      expect(srt, contains('1\n00:00:00,000 --> 00:00:02,000\nمرحباً'));
      expect(srt.contains('2\n'), isFalse);
    });
  });

  group('وسم الصوت M4A', () {
    test('يكتب ©nam و ©ART في ملف MP4 مصطنع ويبقى صالحاً', () async {
      // ملف MP4 مصطنع: ftyp + moov فارغة.
      List<int> atom(String type, List<int> payload) {
        final size = payload.length + 8;
        return [
          (size >> 24) & 0xFF,
          (size >> 16) & 0xFF,
          (size >> 8) & 0xFF,
          size & 0xFF,
          ...type.codeUnits,
          ...payload,
        ];
      }

      final bytes = [
        ...atom('ftyp', 'isom'.codeUnits),
        ...atom('moov', []),
      ];
      final dir = Directory.systemTemp.createTempSync('osaid_tag_test');
      final path = '${dir.path}/test.m4a';
      File(path).writeAsBytesSync(bytes);
      final ok = await AudioTagService().tagM4a(
        path: path,
        title: 'أغنية تجريبية',
        artist: 'Osaid',
      );
      expect(ok, isTrue);
      final tagged = File(path).readAsBytesSync();
      final text = utf8.decode(tagged, allowMalformed: true);
      expect(text, contains('©nam'));
      expect(text, contains('©ART'));
      expect(text, contains('أغنية تجريبية'));
      expect(validateMediaBytes(tagged, 'm4a'), isNull);
      dir.deleteSync(recursive: true);
    });

    test('يعيد false لملف ليس MP4 دون تعديله', () async {
      final dir = Directory.systemTemp.createTempSync('osaid_tag_test2');
      final path = '${dir.path}/bad.m4a';
      File(path).writeAsStringSync('ليس ملف وسائط');
      final ok = await AudioTagService().tagM4a(
        path: path,
        title: 'عنوان',
        artist: 'فنان',
      );
      expect(ok, isFalse);
      expect(File(path).readAsStringSync(), 'ليس ملف وسائط');
      dir.deleteSync(recursive: true);
    });
  });

  group('إعدادات مجلد الحفظ', () {
    test('يطبّع اسم المجلد الفرعي ويرفض المسارات', () {
      expect(SettingsProvider.normalizeSaveFolder('  رحلات 2026 '), 'رحلات 2026');
      expect(SettingsProvider.normalizeSaveFolder('../خارج'), '.._خارج');
      expect(SettingsProvider.normalizeSaveFolder('a/b/c'), 'a_b_c');
      expect(SettingsProvider.normalizeSaveFolder('..'), '');
    });
  });
}
