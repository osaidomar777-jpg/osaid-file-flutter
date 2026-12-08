import 'dart:io';

import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/media_models.dart';

/// إدارة مجلد Osaid File داخل تطبيق الآيفون (يظهر في تطبيق «الملفات»
/// وفي برنامج الكمبيوتر عبر AFC بنفس اسم الحزمة com.osaidfile.bridge).
class StorageService {
  static const String albumName = 'Osaid File';

  Future<Directory> documentsDirectory() async {
    final directory = await getApplicationDocumentsDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<Directory> categoryDirectory(QualityKind kind,
      {String? saveFolder}) async {
    var root = await documentsDirectory();
    final folder = (saveFolder ?? '').trim();
    if (folder.isNotEmpty) {
      root = Directory('${root.path}/$folder');
      if (!await root.exists()) await root.create(recursive: true);
    }
    final name = switch (kind) {
      QualityKind.video => 'فيديوهات',
      QualityKind.audio => 'صوتيات',
      QualityKind.image => 'صور',
      QualityKind.file => 'ملفات',
    };
    final directory = Directory('${root.path}/$name');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<String> uniquePath(String fileName, QualityKind kind,
      {String? saveFolder}) async {
    final directory = await categoryDirectory(kind, saveFolder: saveFolder);
    final safe = sanitizeFileName(fileName);
    final dot = safe.lastIndexOf('.');
    final base = dot > 0 ? safe.substring(0, dot) : safe;
    final extension = dot > 0 ? safe.substring(dot) : '';

    var candidate = safe;
    var index = 2;
    while (await File('${directory.path}/$candidate').exists()) {
      candidate = '$base-$index$extension';
      index++;
    }
    return '${directory.path}/$candidate';
  }

  Future<bool> importToGallery(String path, QualityKind kind) async {
    if (kind != QualityKind.video && kind != QualityKind.image) return false;
    try {
      final granted = await Gal.requestAccess();
      if (!granted) return false;
      if (kind == QualityKind.video) {
        await Gal.putVideo(path, album: albumName);
      } else {
        await Gal.putImage(path, album: albumName);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // لا نعطّل الحذف إذا كان الملف غير موجود.
    }
  }

  Future<bool> fileExists(String? path) async {
    if (path == null || path.isEmpty) return false;
    return File(path).exists();
  }

  static String sanitizeFileName(String name) {
    var value = name.trim();
    if (value.isEmpty) value = 'ملف';
    value = value.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
    value = value.replaceAll(RegExp(r'\s+'), ' ');
    if (value.length > 120) {
      final dot = value.lastIndexOf('.');
      if (dot > 0 && value.length - dot < 12) {
        final extension = value.substring(dot);
        value = value.substring(0, 108) + extension;
      } else {
        value = value.substring(0, 120);
      }
    }
    return value;
  }

  static String extensionForMime(String mimeType) {
    final mime = mimeType.split(';').first.trim().toLowerCase();
    const map = {
      'video/mp4': 'mp4',
      'video/webm': 'webm',
      'video/quicktime': 'mov',
      'video/x-matroska': 'mkv',
      'video/mp2t': 'ts',
      'audio/mpeg': 'mp3',
      'audio/mp4': 'm4a',
      'audio/x-m4a': 'm4a',
      'audio/aac': 'aac',
      'audio/ogg': 'ogg',
      'audio/opus': 'opus',
      'audio/wav': 'wav',
      'audio/x-wav': 'wav',
      'audio/flac': 'flac',
      'image/jpeg': 'jpg',
      'image/png': 'png',
      'image/gif': 'gif',
      'image/webp': 'webp',
      'image/heic': 'heic',
      'image/bmp': 'bmp',
      'application/pdf': 'pdf',
      'application/zip': 'zip',
      'application/x-rar-compressed': 'rar',
      'application/x-7z-compressed': '7z',
    };
    return map[mime] ?? '';
  }

  static QualityKind kindForMime(String mimeType, String fileName) {
    final mime = mimeType.toLowerCase();
    if (mime.startsWith('video/')) return QualityKind.video;
    if (mime.startsWith('audio/')) return QualityKind.audio;
    if (mime.startsWith('image/')) return QualityKind.image;

    final ext = fileName.split('.').last.toLowerCase();
    if (const {'mp4', 'm4v', 'mov', 'webm', 'mkv', 'avi', 'ts'}.contains(ext)) {
      return QualityKind.video;
    }
    if (const {'mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac'}.contains(ext)) {
      return QualityKind.audio;
    }
    if (const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'bmp'}.contains(ext)) {
      return QualityKind.image;
    }
    return QualityKind.file;
  }

  static String fileNameFromDisposition(String? header) {
    if (header == null || header.isEmpty) return '';
    final utf8Match = RegExp(r"filename\*=UTF-8''([^;]+)", caseSensitive: false)
        .firstMatch(header);
    if (utf8Match != null) {
      try {
        return Uri.decodeComponent(utf8Match.group(1)!.trim());
      } catch (_) {
        // نكمل للنمط العادي.
      }
    }
    final match = RegExp(r'filename="?([^";]+)"?', caseSensitive: false)
        .firstMatch(header);
    if (match != null) {
      var name = match.group(1)!.trim();
      try {
        name = Uri.decodeComponent(name);
      } catch (_) {}
      return name;
    }
    return '';
  }
}
