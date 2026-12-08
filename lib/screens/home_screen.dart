import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/url_helper.dart';
import '../models/media_models.dart';
import '../services/download_provider.dart';
import '../services/media_selection.dart';
import '../services/settings_provider.dart';
import '../theme/app_theme.dart';
import 'download_choice_sheet.dart';
import 'media_picker_screen.dart';

/// الشاشة الرئيسية لمحمّل Osaid File: روابط متعددة، نتائج، جودة وحجم،
/// وروابط حديثة وفاشلة — بنفس ترتيب واجهة المحمّل الأصلي.
class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenMyFiles;

  const HomeScreen({
    super.key,
    required this.onOpenSettings,
    required this.onOpenDownloads,
    required this.onOpenMyFiles,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _urlController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _urlFocusNode = FocusNode();
  String? _lastClipboard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkClipboard());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _urlController.dispose();
    _scrollController.dispose();
    _urlFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>();
    final provider = context.read<DownloadProvider>();
    if (!settings.autoPasteClipboard) return;
    if (provider.items.isNotEmpty) return;

    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.isEmpty || text == _lastClipboard) return;
      final urls = UrlHelper.extractUrls(text);
      if (urls.isEmpty) return;
      _lastClipboard = text;
      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.link_rounded, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Expanded(child: Text('وُجد رابط في الحافظة')),
            ],
          ),
          action: SnackBarAction(
            label: 'لصق وتحليل',
            textColor: AppTheme.accentCyan,
            onPressed: () {
              _urlController.text = urls.join('\n');
              _onAnalyze();
            },
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      // نتجاهل أخطاء الحافظة على المتصفح.
    }
  }

  Future<void> _onAnalyze() async {
    final text = _urlController.text.trim();
    if (text.isEmpty) return;
    final urls = UrlHelper.extractUrls(text);
    if (urls.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رابط يبدأ بـ http في النص.')),
      );
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    FocusScope.of(context).unfocus();
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    await context.read<DownloadProvider>().analyzeBatch(
          text,
          context.read<SettingsProvider>(),
        );
    if (!mounted) return;
    // رابط واحد جاهز: نعرض نافذة اختيار النوع والجودة مباشرة بعد التحليل.
    // أما الدفعة فتبقى بطاقاتها، وزر «تحميل» في كل بطاقة يفتح النافذة نفسها.
    final provider = context.read<DownloadProvider>();
    if (provider.items.length == 1) {
      final item = provider.items.first;
      final analysis = item.analysis;
      if (item.isReady && analysis != null && !item.queued) {
        final chosen = await showDownloadChoiceSheet(
          context: context,
          analysis: analysis,
        );
        if (chosen == null || !mounted) return;
        final settings = context.read<SettingsProvider>();
        final added =
            provider.download(item, settings, quality: chosen);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(added ? 'أُضيف إلى التنزيلات' : 'تعذر إضافة التنزيل.'),
              action: added
                  ? SnackBarAction(
                      label: 'عرض',
                      onPressed: widget.onOpenDownloads,
                    )
                  : null,
            ),
          );
      }
    }
  }

  void _onClear() {
    _urlController.clear();
    context.read<DownloadProvider>().clearResults();
  }

  void _replay(String url) {
    _urlController.text = url;
    _onAnalyze();
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.trim().isEmpty) return;
      _urlController.text = UrlHelper.extractUrls(text).join('\n').isEmpty
          ? text
          : UrlHelper.extractUrls(text).join('\n');
      setState(() {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final provider = context.watch<DownloadProvider>();

    return RefreshIndicator(
      onRefresh: () async {
        _onClear();
        _urlFocusNode.requestFocus();
      },
      color: AppTheme.accentCyan,
      backgroundColor: AppTheme.cardOf(context),
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          _header(settings),
          const SizedBox(height: 16),
          _platformPills(),
          const SizedBox(height: 14),
          _shortcuts(),
          const SizedBox(height: 16),
          _inputCard(provider, settings),
          const SizedBox(height: 14),
          _pcStatusCard(settings),
          if (provider.isAnalyzing) ...[
            const SizedBox(height: 14),
            _progressCard(provider),
          ],
          if (provider.notice != null) ...[
            const SizedBox(height: 12),
            _noticeCard(provider),
          ],
          if (provider.items.isNotEmpty) ...[
            const SizedBox(height: 18),
            _resultsHeader(provider, settings),
            const SizedBox(height: 8),
            for (final item in provider.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ResultCard(
                  key: ValueKey(item.id),
                  item: item,
                  settings: settings,
                  onOpenDownloads: widget.onOpenDownloads,
                  onOpenSettings: widget.onOpenSettings,
                ),
              ),
          ],
          if (provider.failedLinks.isNotEmpty) ...[
            const SizedBox(height: 10),
            _failedLinksCard(provider, settings),
          ],
          if (provider.recentLinks.isNotEmpty) ...[
            const SizedBox(height: 10),
            _recentLinksCard(provider),
          ],
          const SizedBox(height: 10),
          _guideCard(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _header(SettingsProvider settings) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Osaid File',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: AppTheme.textPrimaryOf(context),
                ),
              ),
              Text(
                settings.hasPcHost
                    ? 'محمّل Osaid · متصل بالكمبيوتر'
                    : 'محمّل Osaid · نقل الملفات والروابط',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: widget.onOpenSettings,
          icon: const Icon(Icons.settings_rounded, size: 20),
          tooltip: 'الإعدادات',
        ),
      ],
    );
  }

  /// اختصارات لقطة المستخدم: ملفاتي والفيديوهات والصور والصوتيات.
  Widget _shortcuts() {
    final items = [
      (
        Icons.folder_rounded,
        'ملفاتي',
        AppTheme.primaryBlue,
        () => widget.onOpenMyFiles(),
      ),
      (
        Icons.movie_rounded,
        'الفيديوهات',
        AppTheme.accentIndigo,
        () {
          context
              .read<DownloadProvider>()
              .setDownloadsKindFilter(QualityKind.video);
          widget.onOpenDownloads();
        },
      ),
      (
        Icons.image_rounded,
        'الصور',
        AppTheme.accentCyan,
        () {
          context
              .read<DownloadProvider>()
              .setDownloadsKindFilter(QualityKind.image);
          widget.onOpenDownloads();
        },
      ),
      (
        Icons.music_note_rounded,
        'الصوتيات',
        AppTheme.accentAmber,
        () {
          context
              .read<DownloadProvider>()
              .setDownloadsKindFilter(QualityKind.audio);
          widget.onOpenDownloads();
        },
      ),
    ];
    return Row(
      children: [
        for (final item in items)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: item.$4,
                child: GlassCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  child: Column(
                    children: [
                      Icon(item.$1, color: item.$3, size: 24),
                      const SizedBox(height: 6),
                      Text(
                        item.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _platformPills() {
    const platforms = [
      ('YouTube', Icons.play_circle_fill_rounded, Color(0xFFFF4D4D)),
      ('TikTok', Icons.music_note_rounded, Color(0xFFF8FAFC)),
      ('Instagram', Icons.camera_alt_rounded, Color(0xFFE1306C)),
      ('Facebook', Icons.public_rounded, Color(0xFF1877F2)),
      ('X', Icons.close_rounded, Color(0xFFF8FAFC)),
      ('SoundCloud', Icons.cloud_rounded, Color(0xFFFF7700)),
      ('Vimeo', Icons.movie_rounded, Color(0xFF1AB7EA)),
      ('المزيد', Icons.apps_rounded, AppTheme.accentCyan),
    ];

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: platforms.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final platform = platforms[index];
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      '${platform.$1} مدعوم مع برنامج Osaid File على الكمبيوتر، '
                      'والروابط المباشرة تُحمّل على الآيفون.',
                    ),
                    duration: const Duration(seconds: 2),
                  ),
                );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: platform.$3.withOpacity(0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: platform.$3.withOpacity(0.25)),
              ),
              child: Row(
                children: [
                  Icon(platform.$2, size: 16, color: platform.$3),
                  const SizedBox(width: 6),
                  Text(
                    platform.$1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: platform.$3,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _inputCard(DownloadProvider provider, SettingsProvider settings) {
    final hasText = _urlController.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardOf(context).withOpacity(0.72),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderOf(context)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.22),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.accentCyan.withOpacity(0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.link_rounded,
                    color: AppTheme.accentCyan, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'الصق روابط الفيديو',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                onPressed: _pasteFromClipboard,
                tooltip: 'لصق',
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _urlController,
            focusNode: _urlFocusNode,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            minLines: 1,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _onAnalyze(),
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'https://... رابط واحد في كل سطر (حتى 20 رابطاً)',
              hintStyle: TextStyle(
                color: AppTheme.textSecondaryOf(context).withOpacity(0.55),
                fontSize: 12.5,
              ),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: hasText
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _urlController.clear();
                        setState(() {});
                      },
                      tooltip: 'مسح',
                    )
                  : null,
              filled: true,
              fillColor: AppTheme.fieldFillOf(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '${UrlHelper.extractUrls(_urlController.text).length} / ${UrlHelper.maximumBatchUrls}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: UrlHelper.extractUrls(_urlController.text).length >
                          UrlHelper.maximumBatchUrls
                      ? AppTheme.accentRose
                      : AppTheme.textSecondaryOf(context),
                ),
              ),
              const Spacer(),
              Text(
                settings.preferredQualityLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: provider.isAnalyzing ? null : _onAnalyze,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Ink(
                decoration: BoxDecoration(
                  gradient: AppTheme.actionGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: provider.isAnalyzing
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.download_rounded,
                                size: 20, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'تحليل وتنزيل',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pcStatusCard(SettingsProvider settings) {
    final connected = settings.hasPcHost;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      borderColor: connected
          ? AppTheme.accentEmerald.withOpacity(0.3)
          : AppTheme.accentAmber.withOpacity(0.25),
      child: Row(
        children: [
          Icon(
            connected ? Icons.computer_rounded : Icons.computer_outlined,
            size: 20,
            color: connected ? AppTheme.accentEmerald : AppTheme.accentAmber,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              connected
                  ? 'جسر الكمبيوتر: ${settings.pcName.isNotEmpty ? settings.pcName : settings.pcHost}'
                  : 'جسر الكمبيوتر غير متصل — يتيح يوتيوب وبقية المنصات بالجودة والحجم.',
              style: TextStyle(
                fontSize: 12,
                color: connected ? AppTheme.textPrimaryOf(context) : AppTheme.textSecondaryOf(context),
              ),
            ),
          ),
          TextButton(
            onPressed: widget.onOpenSettings,
            child: Text(
              connected ? 'تغيير' : 'ربط',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressCard(DownloadProvider provider) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  provider.statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${provider.completedAnalyses} / ${provider.totalAnalyses}',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: provider.analysisProgress,
            borderRadius: BorderRadius.circular(8),
          ),
        ],
      ),
    );
  }

  Widget _noticeCard(DownloadProvider provider) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              color: AppTheme.accentCyan, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              provider.notice!,
              style: TextStyle(
                  fontSize: 12.5, color: AppTheme.textSecondaryOf(context)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 16),
            onPressed: provider.dismissNotice,
            tooltip: 'إغلاق',
          ),
        ],
      ),
    );
  }

  Widget _resultsHeader(DownloadProvider provider, SettingsProvider settings) {
    return Row(
      children: [
        const Icon(Icons.checklist_rounded,
            size: 20, color: AppTheme.accentCyan),
        const SizedBox(width: 8),
        Text(
          'النتائج (${provider.items.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: () => provider.clearResults(),
          icon: const Icon(Icons.delete_outline_rounded, size: 16),
          label: const Text('مسح', style: TextStyle(fontSize: 12)),
        ),
        const SizedBox(width: 4),
        FilledButton.icon(
          onPressed: provider.readyItems.isEmpty
              ? null
              : () {
                  final count = provider.downloadAllReady(settings);
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(count > 0
                            ? 'أُضيف $count إلى التنزيلات'
                            : 'لا توجد نتائج جاهزة للتنزيل.'),
                        action: SnackBarAction(
                          label: 'عرض',
                          onPressed: widget.onOpenDownloads,
                        ),
                      ),
                    );
                },
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.accentCyan,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.download_rounded, size: 16),
          label: const Text(
            'تنزيل الكل',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _failedLinksCard(DownloadProvider provider, SettingsProvider settings) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'روابط فشلت (${provider.failedLinks.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
              TextButton(
                onPressed: () {
                  for (final link in [...provider.failedLinks]) {
                    provider.removeFailedLink(link.url);
                  }
                },
                child: const Text('مسح'),
              ),
            ],
          ),
          for (final link in provider.failedLinks)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link_off_rounded,
                  size: 18, color: AppTheme.accentAmber),
              title: Text(
                link.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: 'إزالة',
                    onPressed: () => provider.removeFailedLink(link.url),
                  ),
                  IconButton(
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    tooltip: 'إعادة المحاولة',
                    onPressed: () {
                      _urlController.text = link.url;
                      provider.analyzeOne(link.url, settings);
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _recentLinksCard(DownloadProvider provider) {
    final visible = provider.recentLinks.take(5).toList();
    return GlassCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            'روابط حديثة (${visible.length})',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          iconColor: AppTheme.accentCyan,
          collapsedIconColor: AppTheme.textSecondaryOf(context),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          children: [
            for (final url in visible)
              ListTile(
                dense: true,
                leading: const Icon(Icons.link_rounded,
                    size: 18, color: AppTheme.accentCyan),
                title: Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      tooltip: 'نسخ الرابط',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: url));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم نسخ الرابط')),
                        );
                      },
                    ),
                    Icon(Icons.replay_rounded,
                        size: 18, color: AppTheme.textSecondaryOf(context)),
                  ],
                ),
                onTap: () => _replay(url),
              ),
          ],
        ),
      ),
    );
  }

  Widget _guideCard() {
    return GlassCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.lightbulb_rounded,
                  color: AppTheme.accentAmber, size: 20),
              SizedBox(width: 8),
              Text('كيف يعمل محمّل Osaid File؟',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          _guideStep('1', 'الصق حتى 20 رابطاً في وقت واحد — رابط واحد في كل سطر.'),
          _guideStep('2', 'اضغط «تحليل وتنزيل» وانتظر ظهور الجودة والحجم لكل رابط.'),
          _guideStep('3', 'اختر النوع والجودة من نافذة التنزيل ثم اضغط «تحميل الآن»، أو «تنزيل الكل» بالجودة المفضلة.'),
          _guideStep('4',
              'يوتيوب يعمل الآن على الجهاز مباشرة بدون كمبيوتر، وللمنصات الأخرى المحمية شغّل برنامج Osaid File على الكمبيوتر على نفس الشبكة من الإعدادات.'),
        ],
      ),
    );
  }

  Widget _guideStep(String number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppTheme.accentCyan,
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.black,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                  fontSize: 12.5, color: AppTheme.textSecondaryOf(context), height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCard extends StatefulWidget {
  final AnalysisItem item;
  final SettingsProvider settings;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenSettings;

  const _ResultCard({
    super.key,
    required this.item,
    required this.settings,
    required this.onOpenDownloads,
    required this.onOpenSettings,
  });

  @override
  State<_ResultCard> createState() => _ResultCardState();
}

class _ResultCardState extends State<_ResultCard> {
  QualityKind _tab = QualityKind.video;

  @override
  void initState() {
    super.initState();
    _syncTab();
  }

  void _syncTab() {
    final analysis = widget.item.analysis;
    if (analysis == null) return;
    if (analysis.videoOptions.isNotEmpty) {
      _tab = QualityKind.video;
    } else if (analysis.audioOptions.isNotEmpty) {
      _tab = QualityKind.audio;
    } else {
      _tab = QualityKind.image;
    }
  }

  List<QualityOption> _options(MediaAnalysis analysis) {
    return switch (_tab) {
      QualityKind.video => analysis.videoOptions,
      QualityKind.audio => analysis.audioOptions,
      QualityKind.image => analysis.imageOptions,
      QualityKind.file => analysis.qualities,
    };
  }

  QualityOption? _selected(MediaAnalysis analysis) {
    final options = _options(analysis);
    if (options.isEmpty) return null;
    for (final option in options) {
      if (option.id == widget.item.selectedQualityId) return option;
    }
    return options.first;
  }

  void _selectTab(MediaAnalysis analysis, QualityKind kind) {
    setState(() => _tab = kind);
    final options = switch (kind) {
      QualityKind.video => analysis.videoOptions,
      QualityKind.audio => analysis.audioOptions,
      QualityKind.image => analysis.imageOptions,
      QualityKind.file => analysis.qualities,
    };
    if (options.isNotEmpty) {
      context.read<DownloadProvider>().selectQuality(
            widget.item,
            options.first.id,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DownloadProvider>();
    final analysis = widget.item.analysis;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _thumbnail(analysis),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      analysis?.title ?? UrlHelper.fileNameFromUrl(widget.item.url),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.item.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                          fontSize: 11, color: AppTheme.textSecondaryOf(context)),
                    ),
                    if (analysis != null) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (analysis.site.isNotEmpty)
                            _meta(analysis.site),
                          if (analysis.duration.isNotEmpty)
                            _meta(analysis.duration),
                          _meta(analysis.sizeText),
                          if (analysis.viaPC)
                            _meta('كمبيوتر', color: AppTheme.accentEmerald),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (analysis != null && (analysis.caption ?? '').isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  tooltip: 'نسخ الوصف',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(
                      text: [
                        analysis.title,
                        if ((analysis.caption ?? '').isNotEmpty) analysis.caption!,
                      ].join('\n'),
                    ));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم نسخ الوصف')),
                    );
                  },
                ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 17),
                tooltip: 'إزالة',
                onPressed: () => provider.removeAnalysisItem(widget.item),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (widget.item.state == AnalysisState.waiting ||
              widget.item.state == AnalysisState.analyzing)
            Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('جارٍ التحليل…',
                    style: TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondaryOf(context))),
              ],
            )
          else if (widget.item.state == AnalysisState.failed)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.item.error ?? 'تعذر تحليل هذا الرابط.',
                  style: const TextStyle(
                      fontSize: 12.5, color: AppTheme.accentRose, height: 1.45),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        await provider.retryAnalysis(
                          widget.item,
                          widget.settings,
                        );
                      },
                      icon: const Icon(Icons.replay_rounded, size: 17),
                      label: const Text('إعادة المحاولة'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: widget.onOpenSettings,
                      child: const Text('إعدادات الجسر'),
                    ),
                  ],
                ),
              ],
            )
          else if (analysis != null && widget.item.isReady)
            _readyBody(provider, analysis),
        ],
      ),
    );
  }

  Widget _readyBody(DownloadProvider provider, MediaAnalysis analysis) {
    final kinds = <QualityKind>[
      if (analysis.videoOptions.isNotEmpty) QualityKind.video,
      if (analysis.audioOptions.isNotEmpty) QualityKind.audio,
      if (analysis.imageOptions.isNotEmpty) QualityKind.image,
    ];
    if (kinds.isEmpty) return const SizedBox.shrink();

    // نعرض تبويب الجودة المختارة فعلاً حتى لا يختلف المعروض عن الذي سيُنزّل.
    QualityOption? chosen;
    for (final option in analysis.qualities) {
      if (option.id == widget.item.selectedQualityId) {
        chosen = option;
        break;
      }
    }
    if (chosen != null && kinds.contains(chosen.kind)) {
      _tab = chosen.kind;
    } else if (!kinds.contains(_tab)) {
      _tab = kinds.first;
    }
    final options = _options(analysis);
    final selected = _selected(analysis);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kinds.length > 1)
          Row(
            children: [
              for (final kind in kinds)
                Padding(
                  padding: const EdgeInsets.only(left: 6, bottom: 8),
                  child: ChoiceChip(
                    label: Text(
                      switch (kind) {
                        QualityKind.video => 'فيديو',
                        QualityKind.audio => 'صوت',
                        QualityKind.image => 'صورة',
                        QualityKind.file => 'ملف',
                      },
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _tab == kind,
                    onSelected: (_) => _selectTab(analysis, kind),
                    selectedColor: AppTheme.accentCyan.withOpacity(0.22),
                    backgroundColor: AppTheme.chipFillOf(context),
                    side: BorderSide(
                      color: _tab == kind
                          ? AppTheme.accentCyan
                          : Colors.white.withOpacity(0.08),
                    ),
                  ),
                ),
            ],
          ),
        const Text(
          'اختر جودة التنزيل',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (options.isEmpty)
          Text(
            'لا توجد خيارات في هذا النوع.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondaryOf(context)),
          )
        else
          for (final option in options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => provider.selectQuality(widget.item, option.id),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: selected?.id == option.id
                        ? AppTheme.accentCyan.withOpacity(0.14)
                        : Colors.black.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected?.id == option.id
                          ? AppTheme.accentCyan
                          : Colors.white.withOpacity(0.07),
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
                            ? AppTheme.accentCyan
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
                            color: Colors.black26,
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
        const SizedBox(height: 4),
        // منشور بعدة وسائط (كاروسيل/عدة فيديوهات): منتقي مصغرات كامل.
        if (buildPickerEntries(analysis).length > 1) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final keys = await Navigator.of(context).push<Set<String>>(
                  MaterialPageRoute(
                    builder: (_) => MediaPickerScreen(analysis: analysis),
                  ),
                );
                if (keys == null || keys.isEmpty || !context.mounted) return;
                final options = pickDownloads(
                  analysis: analysis,
                  selectedKeys: keys,
                  selectedQuality: selected,
                );
                final added = provider.downloadMultiple(
                  widget.item,
                  widget.settings,
                  options,
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(added > 0
                          ? 'أُضيف $added إلى التنزيلات'
                          : 'هذه الوسائط قيد التنزيل أو منزّلة بالفعل.'),
                      action: added > 0
                          ? SnackBarAction(
                              label: 'عرض',
                              onPressed: widget.onOpenDownloads,
                            )
                          : null,
                    ),
                  );
              },
              icon: const Icon(Icons.collections_rounded, size: 18),
              label: Text(
                'اختيار الوسائط (${buildPickerEntries(analysis).length})',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: widget.item.queued
                    ? null
                    : () async {
                        // نافذة اختيار النوع والجودة أولاً، ثم التنزيل
                        // بالخيار المحدد فيها صراحةً.
                        final chosen = await showDownloadChoiceSheet(
                          context: context,
                          analysis: analysis,
                          initialSelection: selected,
                        );
                        if (chosen == null || !context.mounted) return;
                        // تأكيد قبل إعادة تنزيل ملف مكتمل (NimbleClip).
                        final existing =
                            provider.existingCompletedFor(chosen);
                        if (existing != null && context.mounted) {
                          final again = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('منزّل بالفعل'),
                              content: const Text(
                                'هذا الملف منزّل ومكتمل. هل تريد تنزيله مجدداً؟',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('إلغاء'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(context, true),
                                  child: const Text('تنزيل مجدداً'),
                                ),
                              ],
                            ),
                          );
                          if (again != true || !context.mounted) return;
                          await provider.deleteTask(existing);
                        }
                        final added = provider.download(
                          widget.item,
                          widget.settings,
                          quality: chosen,
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(added
                                  ? 'أُضيف إلى التنزيلات'
                                  : 'تعذر إضافة التنزيل.'),
                              action: added
                                  ? SnackBarAction(
                                      label: 'عرض',
                                      onPressed: widget.onOpenDownloads,
                                    )
                                  : null,
                            ),
                          );
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: widget.item.queued
                      ? AppTheme.accentEmerald
                      : AppTheme.accentCyan,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  widget.item.queued
                      ? Icons.check_circle_rounded
                      : Icons.download_rounded,
                  size: 18,
                ),
                label: Text(
                  widget.item.queued
                      ? 'تمت الإضافة'
                      : 'تحميل ${selected?.label ?? ''}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _thumbnail(MediaAnalysis? analysis) {
    final url = analysis?.thumbnailUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 92,
        height: 62,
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
      decoration: BoxDecoration(gradient: AppTheme.brandGradient),
      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
    );
  }

  Widget _meta(String text, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: (color ?? AppTheme.textSecondaryOf(context)).withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color ?? AppTheme.textSecondaryOf(context),
        ),
      ),
    );
  }
}
