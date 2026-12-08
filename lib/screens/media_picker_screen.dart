import 'package:flutter/material.dart';

import '../models/media_models.dart';
import '../services/media_selection.dart';
import '../theme/app_theme.dart';
import 'video_player_screen.dart';

/// منتقي وسائط بملء الشاشة لمنشور يحمل عدة صور/فيديوهات — مستوحى من
/// MediaPickerScreen في NimbleClip (MIT): شبكة مصغرات كسولة (تُبنى
/// الخلايا الظاهرة فقط عبر GridView.builder)، معاينة، تحديد الكل،
/// وتنزيل المحدد فقط. الفيديو يُعاين بمشغّل الشبكة، والصورة بحوار.
class MediaPickerScreen extends StatefulWidget {
  final MediaAnalysis analysis;
  final Set<String> initiallySelectedKeys;

  const MediaPickerScreen({
    super.key,
    required this.analysis,
    this.initiallySelectedKeys = const {},
  });

  @override
  State<MediaPickerScreen> createState() => _MediaPickerScreenState();
}

class _MediaPickerScreenState extends State<MediaPickerScreen> {
  late final List<MediaPickerEntry> _entries;
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _entries = buildPickerEntries(widget.analysis);
    _selected = {...widget.initiallySelectedKeys};
    if (_selected.isEmpty) _selected.addAll(_entries.map((e) => e.key));
  }

  bool get _allSelected =>
      _entries.isNotEmpty && _selected.length == _entries.length;

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(_entries.map((e) => e.key));
      }
    });
  }

  Future<void> _preview(MediaPickerEntry entry) async {
    if (entry.kind == QualityKind.image) {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.network(
              entry.best.url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox(
                height: 200,
                child: Center(child: Icon(Icons.broken_image_rounded)),
              ),
            ),
          ),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoPlayerScreen(
          title: entry.label,
          networkUrl: entry.best.url,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.analysis.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: _toggleAll,
            child: Text(_allSelected ? 'إلغاء الكل' : 'تحديد الكل'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Icon(Icons.collections_rounded,
                    size: 18, color: AppTheme.primaryBlue),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'اختر الوسائط المراد تنزيلها (${_selected.length} من ${_entries.length})',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 0.85,
              ),
              itemCount: _entries.length,
              itemBuilder: (context, index) {
                final entry = _entries[index];
                final selected = _selected.contains(entry.key);
                return _Cell(
                  entry: entry,
                  selected: selected,
                  onTap: () => setState(() {
                    if (!selected) {
                      _selected.add(entry.key);
                    } else {
                      _selected.remove(entry.key);
                    }
                  }),
                  onPreview: () => _preview(entry),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => Navigator.pop(context, _selected),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 20),
                  label: Text(
                    'تنزيل المحدد (${_selected.length})',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  final MediaPickerEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onPreview;

  const _Cell({
    required this.entry,
    required this.selected,
    required this.onTap,
    required this.onPreview,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      onLongPress: onPreview,
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.cardOf(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppTheme.primaryBlue : AppTheme.borderOf(context),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(13)),
                    child: entry.thumbnailUrl != null &&
                            entry.thumbnailUrl!.isNotEmpty
                        ? Image.network(
                            entry.thumbnailUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _fallback(),
                          )
                        : _fallback(),
                  ),
                  if (entry.kind == QualityKind.video)
                    const Center(
                      child: Icon(Icons.play_circle_fill_rounded,
                          color: Colors.white, size: 34),
                    ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppTheme.primaryBlue
                            : Colors.black.withOpacity(0.45),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: selected
                          ? const Icon(Icons.check_rounded,
                              color: Colors.white, size: 14)
                          : null,
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    left: 6,
                    child: InkWell(
                      onTap: onPreview,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'معاينة',
                          style: TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                entry.kind == QualityKind.video
                    ? 'فيديو · ${entry.label}'
                    : 'صورة · ${entry.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback() {
    return Container(
      decoration: BoxDecoration(gradient: AppTheme.brandGradient),
      child: Icon(
        entry.kind == QualityKind.video
            ? Icons.movie_rounded
            : Icons.image_rounded,
        color: Colors.white,
        size: 28,
      ),
    );
  }
}
