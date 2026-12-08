import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../models/media_models.dart';
import '../services/download_provider.dart';
import '../services/settings_provider.dart';
import '../theme/app_theme.dart';
import 'video_player_screen.dart';

/// شاشة التنزيلات في Osaid File: فلترة، بحث، تقدّم، وفتح أو مشاركة أو حذف.
class DownloadsScreen extends StatefulWidget {
  final VoidCallback onStartNew;

  const DownloadsScreen({super.key, required this.onStartNew});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

enum _Filter { all, active, completed, failed, cancelled }

enum _KindFilter { all, video, audio, image }

class _DownloadsScreenState extends State<DownloadsScreen> {
  final TextEditingController _searchController = TextEditingController();
  _Filter _filter = _Filter.all;
  _KindFilter _kindFilter = _KindFilter.all;

  @override
  void initState() {
    super.initState();
    final kind = context.read<DownloadProvider>().downloadsKindFilter;
    if (kind != null) {
      _kindFilter = switch (kind) {
        QualityKind.video => _KindFilter.video,
        QualityKind.audio => _KindFilter.audio,
        QualityKind.image => _KindFilter.image,
        QualityKind.file => _KindFilter.all,
      };
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DownloadTask> _filtered(DownloadProvider provider) {
    final query = _searchController.text.trim();
    Iterable<DownloadTask> tasks = provider.tasks;
    switch (_filter) {
      case _Filter.active:
        tasks = tasks.where((task) => task.isActive);
        break;
      case _Filter.completed:
        tasks = tasks.where((task) => task.status == TaskStatus.completed);
        break;
      case _Filter.failed:
        tasks = tasks.where((task) => task.status == TaskStatus.failed);
        break;
      case _Filter.cancelled:
        tasks = tasks.where((task) => task.status == TaskStatus.cancelled);
        break;
      case _Filter.all:
        break;
    }
    switch (_kindFilter) {
      case _KindFilter.video:
        tasks = tasks.where((task) => task.kind == QualityKind.video);
        break;
      case _KindFilter.audio:
        tasks = tasks.where((task) => task.kind == QualityKind.audio);
        break;
      case _KindFilter.image:
        tasks = tasks.where((task) => task.kind == QualityKind.image);
        break;
      case _KindFilter.all:
        break;
    }
    if (query.isNotEmpty) {
      tasks = tasks.where((task) =>
          DownloadProvider.taskMatchesQuery(task, query));
    }
    return tasks.toList();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadProvider>();
    final settings = context.watch<SettingsProvider>();
    final tasks = _filtered(provider);

    return RefreshIndicator(
      color: AppTheme.accentCyan,
      backgroundColor: AppTheme.cardOf(context),
      onRefresh: () async => setState(() {}),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          _header(provider),
          const SizedBox(height: 14),
          _summaryRow(provider),
          const SizedBox(height: 14),
          if (provider.activeTasks.isNotEmpty) ...[
            _activeHero(provider, settings),
            const SizedBox(height: 14),
          ],
          _searchField(),
          const SizedBox(height: 10),
          _filters(provider),
          const SizedBox(height: 8),
          _kindFilters(),
          const SizedBox(height: 16),
          if (tasks.isEmpty)
            _emptyState()
          else
            for (final task in tasks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _TaskCard(
                  key: ValueKey(task.id),
                  task: task,
                  settings: settings,
                ),
              ),
          if (provider.tasks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: provider.completedTaskCount == 0
                        ? null
                        : () => _confirmClearCompleted(context, provider),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textSecondaryOf(context),
                      side: BorderSide(color: Colors.white.withOpacity(0.14)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.cleaning_services_rounded, size: 17),
                    label: const Text(
                      'مسح المكتملة',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmClearAll(context, provider),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.accentRose,
                      side: BorderSide(
                        color: AppTheme.accentRose.withOpacity(0.4),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 17),
                    label: const Text(
                      'مسح السجل',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _header(DownloadProvider provider) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.download_rounded,
              color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'التنزيلات',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimaryOf(context),
                ),
              ),
              Text(
                'سجل محمّل Osaid File على هذا الآيفون',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: widget.onStartNew,
          icon: const Icon(Icons.add_link_rounded, size: 20),
          tooltip: 'روابط جديدة',
        ),
      ],
    );
  }

  Widget _summaryRow(DownloadProvider provider) {
    return Row(
      children: [
        Expanded(
          child: _summaryCard(
            'قيد التنزيل',
            '${provider.activeTaskCount}',
            AppTheme.accentCyan,
            Icons.downloading_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _summaryCard(
            'مكتملة',
            '${provider.completedTaskCount}',
            AppTheme.accentEmerald,
            Icons.check_circle_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _summaryCard(
            'فاشلة',
            '${provider.failedTaskCount}',
            AppTheme.accentRose,
            Icons.error_outline_rounded,
          ),
        ),
      ],
    );
  }

  Widget _summaryCard(String label, String value, Color color, IconData icon) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondaryOf(context)),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _searchController,
      onChanged: (_) => setState(() {}),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: 'ابحث في التنزيلات…',
        hintStyle: TextStyle(
          color: AppTheme.textSecondaryOf(context).withOpacity(0.6),
          fontSize: 12.5,
        ),
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
              ),
        filled: true,
        fillColor: AppTheme.fieldFillOf(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  /// بطاقة التنزيل الجاري كما في لقطة المستخدم: دائرة تقدم بالنسبة
  /// المئوية، اسم الملف، الحجم والسرعة والوقت المتبقي، إيقاف مؤقت وإلغاء.
  Widget _activeHero(DownloadProvider provider, SettingsProvider settings) {
    final task = provider.activeTasks.first;
    final remaining = task.totalBytes != null && task.totalBytes! > 0
        ? Formatters.remaining(
            task.totalBytes! - task.receivedBytes, task.speed)
        : '';
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 84,
                height: 84,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 84,
                      height: 84,
                      child: CircularProgressIndicator(
                        value: task.progress > 0 ? task.progress : null,
                        strokeWidth: 7,
                        backgroundColor:
                            AppTheme.primaryBlue.withOpacity(0.15),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppTheme.primaryBlue),
                      ),
                    ),
                    Text(
                      '${(task.progress * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'جارٍ التحميل…',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.accentCyan),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      task.title.isEmpty ? task.url : task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      task.sizeText +
                          (task.speed > 0
                              ? ' · ${Formatters.speed(task.speed)}'
                              : ''),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                    if (remaining.isNotEmpty)
                      Text(
                        'الوقت المتبقي: $remaining',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: task.paused
                      ? () => provider.resumeTask(task, settings)
                      : () => provider.pauseTask(task),
                  icon: Icon(
                      task.paused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      size: 18),
                  label: Text(task.paused ? 'استئناف' : 'إيقاف مؤقت'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => provider.cancelTask(task),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.accentRose),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('إلغاء'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kindFilters() {
    final entries = [
      (_KindFilter.all, 'كل الأنواع'),
      (_KindFilter.video, 'فيديو'),
      (_KindFilter.audio, 'صوت'),
      (_KindFilter.image, 'صورة'),
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final selected = _kindFilter == entry.$1;
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _kindFilter = entry.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.primaryBlue.withOpacity(0.14)
                    : AppTheme.chipFillOf(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected
                      ? AppTheme.primaryBlue
                      : AppTheme.borderOf(context),
                ),
              ),
              child: Text(
                entry.$2,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? AppTheme.primaryBlue
                      : AppTheme.textSecondaryOf(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filters(DownloadProvider provider) {
    final entries = [
      (_Filter.all, 'الكل', provider.tasks.length),
      (_Filter.active, 'قيد التنزيل', provider.activeTaskCount),
      (_Filter.completed, 'مكتملة', provider.completedTaskCount),
      (_Filter.failed, 'فاشلة', provider.failedTaskCount),
      (_Filter.cancelled, 'ملغاة',
          provider.tasks.where((t) => t.status == TaskStatus.cancelled).length),
    ];
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final selected = _filter == entry.$1;
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _filter = entry.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.accentCyan.withOpacity(0.2)
                    : Colors.black.withOpacity(0.2),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected
                      ? AppTheme.accentCyan.withOpacity(0.7)
                      : Colors.white.withOpacity(0.07),
                ),
              ),
              child: Text(
                '${entry.$2} (${entry.$3})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? AppTheme.accentCyan
                      : AppTheme.textSecondaryOf(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _emptyState() {
    return GlassCard(
      padding: const EdgeInsets.all(26),
      child: Column(
        children: [
          Icon(
            _filter == _Filter.failed
                ? Icons.check_circle_outline_rounded
                : Icons.cloud_download_outlined,
            color: AppTheme.accentCyan.withOpacity(0.75),
            size: 46,
          ),
          const SizedBox(height: 12),
          Text(
            _searchController.text.trim().isNotEmpty
                ? 'لا نتائج مطابقة للبحث'
                : 'لا توجد تنزيلات في هذا القسم',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'الصق رابطاً في الرئيسية ثم اختر الجودة لتبدأ.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondaryOf(context)),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: widget.onStartNew,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.accentCyan,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.add_link_rounded, size: 18),
            label: const Text('إضافة روابط'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClearCompleted(
    BuildContext context,
    DownloadProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.cardOf(context),
        title: const Text('مسح المكتملة'),
        content: const Text(
          'ستُزال التنزيلات المكتملة من السجل فقط، وتبقى ملفاتها في مجلد Osaid File.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (confirmed == true) provider.clearFinished();
  }

  Future<void> _confirmClearAll(
    BuildContext context,
    DownloadProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.cardOf(context),
        title: const Text('مسح السجل'),
        content: const Text(
          'سيُمسح كل السجل غير النشط. الملفات المحمّلة تبقى في مجلد Osaid File.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.accentRose,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مسح الكل'),
          ),
        ],
      ),
    );
    if (confirmed == true) provider.clearAllHistory();
  }
}

class _TaskCard extends StatelessWidget {
  final DownloadTask task;
  final SettingsProvider settings;

  const _TaskCard({super.key, required this.task, required this.settings});

  @override
  Widget build(BuildContext context) {
    // يعيد بناء بطاقة هذه المهمة وحدها عند تغيّرها (NimbleClip:
    // تتبع التقدم دون إعادة بناء القائمة كاملة).
    return Selector<DownloadProvider, DownloadTask>(
      selector: (_, provider) => provider.tasks.firstWhere(
        (t) => t.id == task.id,
        orElse: () => task,
      ),
      builder: (context, current, __) => _buildCard(context, current),
    );
  }

  Widget _buildCard(BuildContext context, DownloadTask task) {
    final provider = context.read<DownloadProvider>();
    final status = _statusInfo(context, task.status);
    final isVideo = task.kind == QualityKind.video;
    final canPlay = isVideo &&
        task.status == TaskStatus.completed &&
        (task.filePath ?? '').isNotEmpty;

    return GlassCard(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _thumb(),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title.isEmpty ? task.url : task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 7,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _chip(
                          context,
                          status.$1,
                          status.$2,
                        ),
                        if (task.site.isNotEmpty) _chip(context, task.site, null),
                        if (task.qualityLabel.isNotEmpty)
                          _chip(context, task.qualityLabel, AppTheme.accentIndigo),
                        if (task.importedToGallery)
                          _chip(context, 'في المعرض', AppTheme.accentEmerald),
                      ],
                    ),
                  ],
                ),
              ),
              if (canPlay)
                IconButton(
                  icon: const Icon(Icons.play_circle_fill_rounded,
                      color: AppTheme.accentCyan),
                  tooltip: 'مشاهدة',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => VideoPlayerScreen(
                        title: task.title,
                        localFilePath: task.filePath!,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (task.isActive) ...[
            const SizedBox(height: 11),
            LinearProgressIndicator(
              value: task.progress > 0 ? task.progress : null,
              minHeight: 6,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: Colors.black.withOpacity(0.3),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  '${(task.progress * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accentCyan,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    task.sizeText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11, color: AppTheme.textSecondaryOf(context)),
                  ),
                ),
                if (task.speed > 0)
                  Text(
                    Formatters.speed(task.speed),
                    style: const TextStyle(
                        fontSize: 11, color: AppTheme.accentEmerald),
                  ),
              ],
            ),
          ],
          if (task.status == TaskStatus.completed &&
              (task.filePath ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              task.filePath!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondaryOf(context)),
            ),
          ],
          if (task.error != null && task.error!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              task.error!,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppTheme.accentRose,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 9),
          Row(
            children: [
              if (task.status == TaskStatus.completed) ...[
                _action(
                  context,
                  icon: Icons.open_in_new_rounded,
                  label: 'فتح',
                  color: AppTheme.accentCyan,
                  onTap: () async {
                    final error = await provider.openTask(task);
                    if (error != null && context.mounted) {
                      _snack(context, error);
                    }
                  },
                ),
                _action(
                  context,
                  icon: Icons.ios_share_rounded,
                  label: 'مشاركة',
                  color: AppTheme.textPrimaryOf(context),
                  onTap: () async {
                    final error = await provider.shareTask(task);
                    if (error != null && context.mounted) {
                      _snack(context, error);
                    }
                  },
                ),
              ],
              if (task.isActive)
                _action(
                  context,
                  icon: task.paused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  label: task.paused ? 'استئناف' : 'إيقاف مؤقت',
                  color: AppTheme.accentAmber,
                  onTap: () => task.paused
                      ? provider.resumeTask(task, settings)
                      : provider.pauseTask(task),
                ),
              if (task.isActive)
                _action(
                  context,
                  icon: Icons.stop_circle_outlined,
                  label: 'إيقاف',
                  color: AppTheme.accentAmber,
                  onTap: () => provider.cancelTask(task),
                ),
              if (task.status == TaskStatus.failed ||
                  task.status == TaskStatus.cancelled)
                _action(
                  context,
                  icon: Icons.replay_rounded,
                  label: 'إعادة',
                  color: AppTheme.accentCyan,
                  onTap: () =>
                      provider.retryTaskWithRefresh(task, settings),
                ),
              const Spacer(),
              _action(
                context,
                icon: Icons.delete_outline_rounded,
                label: 'حذف',
                color: AppTheme.accentRose,
                onTap: () => _confirmDelete(context, provider),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    DownloadProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.cardOf(context),
        title: const Text('حذف التنزيل'),
        content: const Text(
          'سيُحذف السجل والملف من مجلد Osaid File. لا يمكن التراجع.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.accentRose,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed == true) await provider.deleteTask(task);
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _action(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumb() {
    final url = task.thumbnailUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: 66,
        height: 50,
        child: url != null && url.isNotEmpty
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _thumbFallback(),
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : _thumbFallback(),
              )
            : _thumbFallback(),
      ),
    );
  }

  Widget _thumbFallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: AppTheme.brandGradient,
      ),
      child: Icon(
        task.kind == QualityKind.audio
            ? Icons.music_note_rounded
            : task.kind == QualityKind.image
                ? Icons.image_rounded
                : Icons.movie_rounded,
        color: Colors.white,
        size: 22,
      ),
    );
  }

  Widget _chip(BuildContext context, String text, Color? color) {
    final effective = color ?? AppTheme.textSecondaryOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: effective.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: effective,
        ),
      ),
    );
  }

  (String, Color) _statusInfo(BuildContext context, TaskStatus status) {
    return switch (status) {
      TaskStatus.queued => ('بالانتظار', AppTheme.accentAmber),
      TaskStatus.downloading => ('قيد التنزيل', AppTheme.accentCyan),
      TaskStatus.completed => ('مكتمل', AppTheme.accentEmerald),
      TaskStatus.failed => ('فشل', AppTheme.accentRose),
      TaskStatus.cancelled => ('ملغى', AppTheme.textSecondaryOf(context)),
    };
  }
}
