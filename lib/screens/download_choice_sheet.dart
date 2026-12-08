import 'package:flutter/material.dart';

import '../models/media_models.dart';
import '../theme/app_theme.dart';

/// نافذة اختيار التنزيل: يخيَّر المستخدم أولاً بنوع المحتوى
/// (فيديو / صوت / صورة — فقط الأنواع الموجودة فعلاً في التحليل)،
/// ثم بجودة ذلك النوع مرتبة من الأفضل، ثم زر «تحميل الآن».
///
/// - رابط صورة فقط يعرض نوع «صورة» وحده مع عبارة «صورة أصلية»،
///   ولا يعرض تبويبي فيديو/صوت فارغين أبداً.
/// - زر «تنزيل الكل» في الرئيسية لا يمر من هنا؛ يستخدم الجودة
///   المفضلة من الإعدادات كما كان.
Future<QualityOption?> showDownloadChoiceSheet({
  required BuildContext context,
  required MediaAnalysis analysis,
  QualityOption? initialSelection,
}) async {
  if (analysis.availableKinds.isEmpty) return null;
  return showModalBottomSheet<QualityOption>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _DownloadChoiceSheet(
      analysis: analysis,
      initialSelection: initialSelection,
    ),
  );
}

class _DownloadChoiceSheet extends StatefulWidget {
  final MediaAnalysis analysis;
  final QualityOption? initialSelection;

  const _DownloadChoiceSheet({
    required this.analysis,
    this.initialSelection,
  });

  @override
  State<_DownloadChoiceSheet> createState() => _DownloadChoiceSheetState();
}

class _DownloadChoiceSheetState extends State<_DownloadChoiceSheet> {
  late QualityKind _kind;
  String? _selectedId;

  List<QualityKind> get _kinds => widget.analysis.availableKinds;

  List<QualityOption> get _options =>
      widget.analysis.sortedOptionsFor(_kind);

  QualityOption? get _selected {
    for (final option in _options) {
      if (option.id == _selectedId) return option;
    }
    return _options.isEmpty ? null : _options.first;
  }

  @override
  void initState() {
    super.initState();
    final kinds = _kinds;
    final initial = widget.initialSelection;
    if (initial != null && kinds.contains(initial.kind)) {
      _kind = initial.kind;
      _selectedId = initial.id;
    } else {
      _kind = kinds.first;
      _selectedId = widget.analysis.bestFor(_kind)?.id;
    }
  }

  void _selectKind(QualityKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _selectedId = widget.analysis.bestFor(kind)?.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final selected = _selected;
    final isImageOnly = analysis.isImageOnly;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: AppTheme.cardOf(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.textSecondaryOf(context).withOpacity(0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'اختر نوع التنزيل والجودة',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimaryOf(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        analysis.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'إغلاق',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (isImageOnly) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.primaryBlue.withOpacity(0.25),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.image_rounded,
                        size: 18, color: AppTheme.primaryBlue),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'هذا الرابط صورة — سيتم تنزيل الصورة الأصلية بأعلى جودة متاحة.',
                        style: TextStyle(fontSize: 12.5, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            const Text(
              'نوع المحتوى',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final kind in _kinds)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _TypeButton(
                        kind: kind,
                        count: widget.analysis.sortedOptionsFor(kind).length,
                        selected: _kind == kind,
                        onTap: () => _selectKind(kind),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              switch (_kind) {
                QualityKind.video => 'جودة الفيديو',
                QualityKind.audio => 'جودة الصوت',
                QualityKind.image => 'الصورة',
                QualityKind.file => 'الملف',
              },
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (_options.isEmpty)
              const Text(
                'لا توجد خيارات في هذا النوع.',
                style: TextStyle(fontSize: 12),
              )
            else
              for (final option in _options)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _selectedId = option.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: selected?.id == option.id
                            ? AppTheme.primaryBlue.withOpacity(0.10)
                            : AppTheme.chipFillOf(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected?.id == option.id
                              ? AppTheme.primaryBlue
                              : AppTheme.borderOf(context),
                          width: selected?.id == option.id ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected?.id == option.id
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 18,
                            color: selected?.id == option.id
                                ? AppTheme.primaryBlue
                                : AppTheme.textSecondaryOf(context),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              option.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: selected?.id == option.id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if ((option.sizeBytes ?? 0) > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.chipFillOf(context),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                option.sizeText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textSecondaryOf(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 8),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: selected == null
                    ? null
                    : () => Navigator.pop(context, selected),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.download_rounded, size: 20),
                label: Text(
                  selected == null
                      ? 'تحميل الآن'
                      : 'تحميل الآن · ${selected.label}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeButton extends StatelessWidget {
  final QualityKind kind;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _TypeButton({
    required this.kind,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (kind) {
      QualityKind.video => (Icons.movie_rounded, 'فيديو'),
      QualityKind.audio => (Icons.music_note_rounded, 'صوت'),
      QualityKind.image => (Icons.image_rounded, 'صورة'),
      QualityKind.file => (Icons.insert_drive_file_rounded, 'ملف'),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryBlue.withOpacity(0.10)
              : AppTheme.chipFillOf(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppTheme.primaryBlue : AppTheme.borderOf(context),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 24,
              color: selected
                  ? AppTheme.primaryBlue
                  : AppTheme.textSecondaryOf(context),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? AppTheme.primaryBlue
                    : AppTheme.textPrimaryOf(context),
              ),
            ),
            Text(
              '$count ${count == 1 ? 'خيار' : 'خيارات'}',
              style: TextStyle(
                fontSize: 10.5,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
