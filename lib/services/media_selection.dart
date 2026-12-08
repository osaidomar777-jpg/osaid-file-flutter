import '../models/media_models.dart';

/// عنصر واحد في منتقي الوسائط: فيديو واحد بكل جوداته، أو صورة واحدة.
/// الفكرة من MediaSelectionHelper في NimbleClip (MIT)؛ الصياغة والمنطق
/// هنا خاصان بـ Osaid File ويعملان على QualityOption الحالية.
class MediaPickerEntry {
  final String key;
  final QualityKind kind;
  final String label;
  final String? thumbnailUrl;
  final List<QualityOption> options;

  const MediaPickerEntry({
    required this.key,
    required this.kind,
    required this.label,
    required this.options,
    this.thumbnailUrl,
  });

  /// أفضل خيار في المجموعة (أعلى جودة فيديو، أو الصورة نفسها).
  QualityOption get best => options.first;

  int get count => options.length;
}

/// يبني عناصر المنتقي من نتيجة تحليل: فيديو واحد لكل رابط فيديو مميز،
/// وصورة واحدة لكل رابط صورة مميز. الصوت لا يدخل المنتقي (يُختار من
/// نافذة النوع/الجودة) لأنه خيار واحد متبادل مع الوسائط المرئية.
List<MediaPickerEntry> buildPickerEntries(MediaAnalysis analysis) {
  final entries = <MediaPickerEntry>[];
  final seenVideoUrls = <String>{};
  for (final option in analysis.sortedOptionsFor(QualityKind.video)) {
    if (!seenVideoUrls.add(option.url)) continue;
    final group = analysis.videoOptions
        .where((o) => o.url == option.url)
        .toList()
      ..sort((a, b) => b.height.compareTo(a.height));
    entries.add(MediaPickerEntry(
      key: 'video:${option.url}',
      kind: QualityKind.video,
      label: option.label,
      thumbnailUrl: analysis.thumbnailUrl,
      options: group,
    ));
  }
  for (final option in analysis.imageOptions) {
    entries.add(MediaPickerEntry(
      key: 'image:${option.url}',
      kind: QualityKind.image,
      label: option.label,
      thumbnailUrl: option.url,
      options: [option],
    ));
  }
  return entries;
}

/// يختار خيارات التنزيل من المنتقي: لكل فيديو محدد أفضل جودة مطلوبة
/// (أو الجودة المختارة إن كانت من مجموعته)، وكل صورة محددة كما هي.
/// إذا كان الخيار المختار صوتاً يرجع الصوت وحده (متبادل مع المرئي).
List<QualityOption> pickDownloads({
  required MediaAnalysis analysis,
  required Set<String> selectedKeys,
  QualityOption? selectedQuality,
}) {
  if (selectedQuality?.isAudio == true) return [selectedQuality!];
  final entries = buildPickerEntries(analysis);
  final chosen = <QualityOption>[];
  for (final entry in entries) {
    if (!selectedKeys.contains(entry.key)) continue;
    if (entry.options.any((o) => o.id == selectedQuality?.id)) {
      chosen.add(selectedQuality!);
    } else {
      chosen.add(entry.best);
    }
  }
  return chosen;
}
