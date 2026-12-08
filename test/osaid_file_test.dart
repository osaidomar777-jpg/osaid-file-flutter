import 'package:flutter_test/flutter_test.dart';

import 'package:osaid_file/core/formatters.dart';
import 'package:osaid_file/core/url_helper.dart';
import 'package:osaid_file/models/media_models.dart';
import 'package:osaid_file/services/playlist_expander.dart';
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
}
