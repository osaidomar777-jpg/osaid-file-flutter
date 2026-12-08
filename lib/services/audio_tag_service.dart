import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// يكتب العنوان والفنان في ملف صوت M4A/MP4 (ذرّات ©nam و ©ART) —
/// الفكرة من NimbleClip (Add title, artist and cover to audio, MIT).
/// تنفيذ Pure Dart بأفضل جهد: يقرأ ذرّات MP4 من المستوى الأعلى، يجد
/// moov، ويبني udta/meta/ilst جديدة أو يستبدل الموجودة. أي خطأ أو بنية
/// غير متوقعة يعيد false ويبقى الملف الأصلي كما هو تماماً (الكتابة
/// تتم على نسخة مؤقتة ولا تُستبدل إلا بعد نجاح التحقق).
class AudioTagService {
  Future<bool> tagM4a({
    required String path,
    required String title,
    required String artist,
  }) async {
    if (title.trim().isEmpty && artist.trim().isEmpty) return false;
    try {
      final bytes = await File(path).readAsBytes();
      final tagged = _tagBytes(bytes, title.trim(), artist.trim());
      if (tagged == null) return false;
      // تحقق سريع: الملف الجديد ما زال MP4 صالحاً (ftyp + moov موجودان).
      if (!_looksLikeMp4(tagged)) return false;
      final temp = '$path.tagging';
      await File(temp).writeAsBytes(tagged, flush: true);
      await File(temp).rename(path);
      return true;
    } catch (_) {
      try {
        await File('$path.tagging').delete();
      } catch (_) {}
      return false;
    }
  }

  bool _looksLikeMp4(List<int> bytes) {
    if (bytes.length < 12) return false;
    if (String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') return false;
    return _findAtom(bytes, 0, bytes.length, 'moov') != null;
  }

  List<int>? _tagBytes(List<int> bytes, String title, String artist) {
    final moov = _findAtom(bytes, 0, bytes.length, 'moov');
    if (moov == null) return null;
    final (moovStart, moovSize) = moov;
    final moovBytes = bytes.sublist(moovStart, moovStart + moovSize);
    final newMoov = _replaceOrInsertUdta(moovBytes, title, artist);
    if (newMoov == null) return null;
    final out = <int>[
      ...bytes.sublist(0, moovStart),
      ...newMoov,
      ...bytes.sublist(moovStart + moovSize),
    ];
    return out;
  }

  /// يعيد moov جديدة مع udta/meta/ilst تحمل العنوان والفنان.
  List<int>? _replaceOrInsertUdta(List<int> moov, String title, String artist) {
    final ilst = _buildIlst(title, artist);
    final meta = _wrapMeta(ilst);
    final udta = _atom('udta', meta);
    // إن وُجدت udta قديمة نحذفها أولاً (8 بايت رأس + حجمها).
    var body = moov.sublist(8);
    final oldUdta = _findAtom(body, 0, body.length, 'udta');
    if (oldUdta != null) {
      final (s, size) = oldUdta;
      body = [...body.sublist(0, s), ...body.sublist(s + size)];
    }
    return _atom('moov', [...body, ...udta]);
  }

  List<int> _buildIlst(String title, String artist) {
    final items = <int>[];
    if (title.isNotEmpty) items.addAll(_dataAtom('©nam', title));
    if (artist.isNotEmpty) items.addAll(_dataAtom('©ART', artist));
    return _atom('ilst', items);
  }

  List<int> _dataAtom(String name, String value) {
    final text = utf8.encode(value);
    final data = [
      ..._u32(text.length + 16),
      ...utf8.encode('data'),
      ..._u32(1), // UTF-8
      ..._u32(0), // locale
      ...text,
    ];
    return _atom(name, data);
  }

  List<int> _wrapMeta(List<int> ilst) {
    // meta = 4 بايت version/flags (كلها صفر) + hdlr + ilst.
    final hdlr = _atom('hdlr', [
      ..._u32(0),
      ..._u32(0), // pre_defined
      ...utf8.encode('mdi '),
      ..._u32(0),
      ..._u32(0),
      ..._u32(0),
      0, // اسم فارغ منتهٍ بصفر
    ]);
    return _atom('meta', [..._u32(0), ...hdlr, ...ilst]);
  }

  List<int> _atom(String type, List<int> payload) {
    return [..._u32(payload.length + 8), ...utf8.encode(type), ...payload];
  }

  List<int> _u32(int value) => Uint8List(4)
    ..buffer.asByteData().setUint32(0, value, Endian.big);

  /// يبحث عن ذرّة (4 بايت حجم + 4 بايت نوع) داخل نطاق، ويعيد (البداية، الحجم).
  (int, int)? _findAtom(List<int> bytes, int start, int end, String type) {
    var offset = start;
    final typeBytes = utf8.encode(type);
    while (offset + 8 <= end) {
      final size = ByteData.sublistView(Uint8List.fromList(bytes), offset, offset + 4)
          .getUint32(0, Endian.big);
      if (size < 8 || offset + size > end) return null;
      var match = true;
      for (var i = 0; i < 4; i++) {
        if (bytes[offset + 4 + i] != typeBytes[i]) match = false;
      }
      if (match) return (offset, size);
      offset += size;
    }
    return null;
  }
}
