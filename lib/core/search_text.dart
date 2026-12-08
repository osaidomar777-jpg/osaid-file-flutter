/// طيّ النص للمقارنة في البحث: أحرف صغيرة، إزالة التشكيل العربي
/// والعلامات اللاتينية، وتوحيد المسافات — الفكرة من NimbleClip
/// (search_text.dart, MIT) والصياغة خاصة بـ Osaid File.
String foldForSearch(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  var pendingSpace = false;
  for (final rune in lower.runes) {
    // علامات تشكيل عربية ولاتينية مركّبة (U+064B–U+0652، U+0300–U+036F).
    if ((rune >= 0x0300 && rune <= 0x036f) ||
        (rune >= 0x064b && rune <= 0x0652) ||
        rune == 0x0640) {
      continue;
    }
    final char = String.fromCharCode(rune);
    if (char.trim().isEmpty) {
      pendingSpace = out.isNotEmpty;
      continue;
    }
    if (pendingSpace) {
      out.write(' ');
      pendingSpace = false;
    }
    out.write(_plain[char] ?? char);
  }
  return out.toString();
}

bool matchesSearch(String haystack, String query) {
  final foldedQuery = foldForSearch(query);
  if (foldedQuery.isEmpty) return true;
  return foldForSearch(haystack).contains(foldedQuery);
}

const Map<String, String> _plain = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
  'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
  'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
  'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
  'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
  'ầ': 'a', 'ấ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
  'ằ': 'a', 'ắ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
  'ý': 'y', 'ÿ': 'y',
  'ñ': 'n', 'ç': 'c', 'š': 's', 'ž': 'z', 'đ': 'd', 'ł': 'l', 'ř': 'r',
  // تشكيل عربي مفكّك يأتي أحياناً كأحرف مستقلة.
  'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ة': 'ه', 'ى': 'ي', 'ؤ': 'و', 'ئ': 'ي',
};
