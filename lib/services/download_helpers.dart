/// أدوات تسمية الملفات والتحقق من الوسائط — مستوحاة من NimbleClip
/// (download_file_name.dart و media_file_validator.dart، MIT) ومكتوبة
/// من الصفر بأسلوب Osaid File. كلها Pure Dart بلا Flutter.

/// اسم ملف التنزيل: المنصة + معرّف قصير يميّز الملفات، مثل
/// `youtube_a1b2c3d4e5f6.mp4` — بلا عنوان طويل أو تشكيل مزخرف.
String platformFileName({
  required String site,
  required String id,
  required String extension,
}) {
  final platform = _slug(site.isEmpty ? 'osaid' : site);
  final compact = id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  final part = compact.isEmpty
      ? 'file'
      : compact.substring(0, compact.length.clamp(0, 12));
  final ext = extension.replaceAll('.', '').trim().toLowerCase();
  return '${platform}_$part.${ext.isEmpty ? 'mp4' : ext}';
}

String _slug(String site) {
  final lower = site.toLowerCase().trim();
  if (lower.contains('youtube') || lower == 'youtu.be') return 'youtube';
  if (lower.contains('tiktok')) return 'tiktok';
  if (lower.contains('instagram')) return 'instagram';
  if (lower.contains('facebook') || lower.contains('fb.watch')) return 'facebook';
  if (lower == 'x' || lower.contains('twitter')) return 'x';
  if (lower.contains('soundcloud')) return 'soundcloud';
  if (lower.contains('threads')) return 'threads';
  if (lower.contains('vimeo')) return 'vimeo';
  final cleaned = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'osaid' : cleaned;
}

/// يتحقق من أن البايتات الأولى تطابق توقيع صيغة الوسائط فعلاً،
/// فلا يظهر ملف HTML لصفحة خطأ كتنزيل ناجح. يعيد null عند المطابقة،
/// ورسالة خطأ عربية عند عدمها.
String? validateMediaBytes(List<int> bytes, String extension) {
  if (bytes.isEmpty) return 'الملف المنزّل فارغ.';
  final ext = extension.toLowerCase().replaceAll('.', '');
  bool startsWith(List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  bool isHtml() {
    final head = String.fromCharCodes(bytes.take(200)).trimLeft().toLowerCase();
    return head.startsWith('<!doctype html') ||
        head.startsWith('<html') ||
        head.startsWith('<head');
  }

  if (isHtml()) return 'الملف المنزّل صفحة خطأ وليس وسائط — أعد المحاولة.';
  switch (ext) {
    case 'mp4':
    case 'm4v':
    case 'mov':
    case 'm4a':
      // ftyp في البايتات 4..8.
      if (bytes.length >= 8 &&
          String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
        return null;
      }
      return 'الملف ليس فيديو/صوت MP4 صالحاً.';
    case 'webm':
    case 'mkv':
      if (startsWith([0x1A, 0x45, 0xDF, 0xA3])) return null;
      return 'الملف ليس WebM/Matroska صالحاً.';
    case 'mp3':
      if (startsWith([0x49, 0x44, 0x33]) || // ID3
          (bytes.length >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0)) {
        return null;
      }
      return 'الملف ليس MP3 صالحاً.';
    case 'jpg':
    case 'jpeg':
      if (startsWith([0xFF, 0xD8, 0xFF])) return null;
      return 'الملف ليس صورة JPG صالحة.';
    case 'png':
      if (startsWith([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
        return null;
      }
      return 'الملف ليس صورة PNG صالحة.';
    case 'gif':
      if (startsWith([0x47, 0x49, 0x46, 0x38])) return null;
      return 'الملف ليس صورة GIF صالحة.';
    case 'webp':
      if (bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
        return null;
      }
      return 'الملف ليس صورة WebP صالحة.';
    default:
      return null; // صيغ أخرى (PDF/ZIP/…) لا نتحقق منها هنا.
  }
}

/// تنسيق وقت SRT: 00:01:23,456
String srtTimestamp(Duration value) {
  String two(int n) => n.toString().padLeft(2, '0');
  String three(int n) => n.toString().padLeft(3, '0');
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60);
  final seconds = value.inSeconds.remainder(60);
  final millis = value.inMilliseconds.remainder(1000);
  return '${two(hours)}:${two(minutes)}:${two(seconds)},${three(millis)}';
}

/// يبني نص SRT من قائمة (بداية، نهاية، نص).
String buildSrt(List<({Duration start, Duration end, String text})> cues) {
  final out = StringBuffer();
  var index = 0;
  for (final cue in cues) {
    final text = cue.text.trim();
    if (text.isEmpty) continue;
    index++;
    out.writeln(index);
    out.writeln('${srtTimestamp(cue.start)} --> ${srtTimestamp(cue.end)}');
    out.writeln(text);
    out.writeln();
  }
  return out.toString();
}
