import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/download_provider.dart';
import '../services/settings_provider.dart';
import '../theme/app_theme.dart';
import 'about_screen.dart';

/// إعدادات Osaid File: جسر الكمبيوتر، السحابة، الجودة المفضلة، وخيارات التنزيل.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _hostController;
  late final TextEditingController _folderController;
  late final TextEditingController _cloudHostController;
  late final TextEditingController _cloudKeyController;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(
      text: context.read<SettingsProvider>().pcHost,
    );
    _folderController = TextEditingController(
      text: context.read<SettingsProvider>().saveFolderName,
    );
    _cloudHostController = TextEditingController(
      text: context.read<SettingsProvider>().cloudHost,
    );
    _cloudKeyController = TextEditingController(
      text: context.read<SettingsProvider>().cloudApiKey,
    );
  }

  @override
  void dispose() {
    _hostController.dispose();
    _folderController.dispose();
    _cloudHostController.dispose();
    _cloudKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveAndCheck() async {
    final settings = context.read<SettingsProvider>();
    final value = _hostController.text.trim();
    if (value.isEmpty) {
      await settings.setPcHost('');
      _snack('تم فصل جسر الكمبيوتر.');
      return;
    }
    await settings.setPcHost(value);
    final name = await settings.verifyPc();
    if (!mounted) return;
    _snack(
      name != null
          ? 'تم الاتصال بـ $name'
          : 'لم يرد برنامج Osaid File على هذا العنوان. تأكد أن الكمبيوتر يعمل على نفس شبكة Wi-Fi.',
    );
  }

  Future<void> _discover() async {
    final settings = context.read<SettingsProvider>();
    final name = await settings.discoverPc();
    if (!mounted) return;
    if (name != null) {
      _hostController.text = settings.pcHost;
      _snack('تم العثور على $name');
    } else {
      _snack(
        'لم يُعثر على برنامج Osaid File تلقائياً. أدخل عنوان الكمبيوتر يدوياً أو تأكد من الشبكة.',
      );
    }
  }

  /// يحفظ رابط السحابة ومفتاحها ويختبر الاتصال بها.
  Future<void> _saveAndCheckCloud() async {
    final settings = context.read<SettingsProvider>();
    final host = _cloudHostController.text.trim();
    await settings.setCloudHost(host);
    await settings.setCloudApiKey(_cloudKeyController.text.trim());
    if (host.isEmpty) {
      _snack('تم فصل سيرفر السحابة.');
      return;
    }
    final name = await settings.verifyCloud();
    if (!mounted) return;
    _snack(
      name != null
          ? 'تم الاتصال بـ $name'
          : 'لم يرد سيرفر السحابة على هذا الرابط. تأكد من الرابط ومن مفتاح API إن كان للسيرفر مفتاح.',
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final provider = context.watch<DownloadProvider>();

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      children: [
        Text(
          'الإعدادات',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPrimaryOf(context),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'كل ما يخص محمّل Osaid File ونقل الملفات',
          style: TextStyle(fontSize: 12, color: AppTheme.textSecondaryOf(context)),
        ),
        const SizedBox(height: 16),

        // جسر الكمبيوتر
        GlassCard(
          borderColor: settings.hasPcHost
              ? AppTheme.accentEmerald.withOpacity(0.3)
              : AppTheme.accentAmber.withOpacity(0.25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: (settings.hasPcHost
                              ? AppTheme.accentEmerald
                              : AppTheme.accentAmber)
                          .withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.computer_rounded,
                      color: settings.hasPcHost
                          ? AppTheme.accentEmerald
                          : AppTheme.accentAmber,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'جسر الكمبيوتر',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  _statusPill(settings),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'شغّل برنامج Osaid File على الكمبيوتر، ثم اربط الجهاز تلقائياً أو أدخل عنوانه. '
                'يتيح هذا الجسر تحليل وتنزيل يوتيوب وبقية المنصات بالجودة والحجم عبر yt-dlp على الكمبيوتر.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hostController,
                keyboardType: TextInputType.url,
                style: const TextStyle(fontSize: 13),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: '192.168.1.5 أو 192.168.1.5:8765',
                  hintStyle: TextStyle(
                    color: AppTheme.textSecondaryOf(context).withOpacity(0.55),
                    fontSize: 12.5,
                  ),
                  prefixIcon: const Icon(Icons.lan_rounded, size: 20),
                  filled: true,
                  fillColor: AppTheme.fieldFillOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _saveAndCheck(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: settings.isCheckingPc ? null : _saveAndCheck,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.accentCyan,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: settings.isCheckingPc
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(Icons.link_rounded, size: 18),
                      label: const Text(
                        'حفظ وفحص',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: settings.isCheckingPc ? null : _discover,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.accentCyan,
                        side: BorderSide(
                          color: AppTheme.accentCyan.withOpacity(0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.wifi_find_rounded, size: 18),
                      label: const Text(
                        'اكتشاف تلقائي',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
              if (settings.hasPcHost) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 15, color: AppTheme.accentEmerald),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        settings.pcName.isNotEmpty
                            ? 'متصل: ${settings.pcName}'
                            : 'محفوظ: ${settings.pcHost}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.accentEmerald,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // السحابة — بدون كمبيوتر
        GlassCard(
          borderColor: settings.hasCloud
              ? AppTheme.accentEmerald.withOpacity(0.3)
              : AppTheme.accentIndigo.withOpacity(0.25),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: (settings.hasCloud
                              ? AppTheme.accentEmerald
                              : AppTheme.accentIndigo)
                          .withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.cloud_rounded,
                      color: settings.hasCloud
                          ? AppTheme.accentEmerald
                          : AppTheme.accentIndigo,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'السحابة — بدون كمبيوتر',
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Switch(
                    value: settings.cloudEnabled,
                    onChanged: (value) => settings.setCloudEnabled(value),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'سيرفر Osaid Cloud يحلّل وينزّل الروابط من الإنترنت مباشرة، فيعمل التطبيق بدون كمبيوتر أبداً. '
                'إن كان مضبوطاً يُستخدم عند غياب الكمبيوتر.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cloudHostController,
                keyboardType: TextInputType.url,
                enabled: settings.cloudEnabled,
                style: const TextStyle(fontSize: 13),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'https://osaid-cloud.onrender.com',
                  hintStyle: TextStyle(
                    color: AppTheme.textSecondaryOf(context).withOpacity(0.55),
                    fontSize: 12.5,
                  ),
                  prefixIcon: const Icon(Icons.cloud_queue_rounded, size: 20),
                  filled: true,
                  fillColor: AppTheme.fieldFillOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _saveAndCheckCloud(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cloudKeyController,
                enabled: settings.cloudEnabled,
                obscureText: true,
                style: const TextStyle(fontSize: 13),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'مفتاح API (اختياري)',
                  hintStyle: TextStyle(
                    color: AppTheme.textSecondaryOf(context).withOpacity(0.55),
                    fontSize: 12.5,
                  ),
                  prefixIcon: const Icon(Icons.key_rounded, size: 20),
                  filled: true,
                  fillColor: AppTheme.fieldFillOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _saveAndCheckCloud(),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: settings.isCheckingCloud || !settings.cloudEnabled
                      ? null
                      : _saveAndCheckCloud,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.accentIndigo,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: settings.isCheckingCloud
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.cloud_done_rounded, size: 18),
                  label: const Text(
                    'اختبار الاتصال',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (settings.hasCloudHost) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 15, color: AppTheme.accentEmerald),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        settings.cloudName.isNotEmpty
                            ? 'متصل: ${settings.cloudName}'
                            : 'محفوظ: ${settings.cloudHost}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.accentEmerald,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // الجودة المفضلة
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.high_quality_rounded,
                      color: AppTheme.accentIndigo, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'الجودة المفضلة',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'تُحدَّد تلقائياً عند تحليل الروابط، ويمكنك تغييرها لكل رابط قبل التنزيل.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondaryOf(context)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final value in SettingsProvider.qualityPreferences)
                    ChoiceChip(
                      label: Text(
                        _qualityLabel(value),
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: settings.preferredQuality == value,
                      onSelected: (_) => settings.setPreferredQuality(value),
                      selectedColor: AppTheme.accentCyan.withOpacity(0.22),
                      backgroundColor: AppTheme.chipFillOf(context),
                      side: BorderSide(
                        color: settings.preferredQuality == value
                            ? AppTheme.accentCyan
                            : Colors.white.withOpacity(0.08),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // المظهر
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.palette_rounded,
                      color: AppTheme.primaryBlue, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'المظهر',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'الفاتح هو الافتراضي — خلفية بيضاء/زرقاء باهتة وبطاقات بيضاء مثل واجهات Osaid File.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondaryOf(context)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mode in SettingsProvider.themeModes)
                    ChoiceChip(
                      label: Text(
                        mode == 'light' ? 'فاتح' : 'داكن',
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: settings.themeModeValue == mode,
                      onSelected: (_) => settings.setThemeMode(mode),
                      selectedColor: AppTheme.primaryBlue.withOpacity(0.16),
                      backgroundColor: AppTheme.chipFillOf(context),
                      side: BorderSide(
                        color: settings.themeModeValue == mode
                            ? AppTheme.primaryBlue
                            : Colors.white.withOpacity(0.08),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // خيارات التنزيل (NimbleClip)
        GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                value: settings.wifiOnlyDownloads,
                onChanged: settings.setWifiOnlyDownloads,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.wifi_rounded,
                    color: AppTheme.accentCyan, size: 21),
                title: const Text(
                  'التنزيل عبر Wi-Fi فقط',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'تنتظر المهام حتى يتوفر Wi-Fi ثم تستأنف وحدها',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              SwitchListTile(
                value: settings.saveSubtitles,
                onChanged: settings.setSaveSubtitles,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.subtitles_rounded,
                    color: AppTheme.accentIndigo, size: 21),
                title: const Text(
                  'حفظ ترجمة الفيديو .srt',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'ترجمة يوتيوب بجانب الفيديو (العربية أولاً)',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              SwitchListTile(
                value: settings.tagAudioFiles,
                onChanged: settings.setTagAudioFiles,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.label_rounded,
                    color: AppTheme.accentAmber, size: 21),
                title: const Text(
                  'إضافة العنوان والفنان للصوت',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'يُكتب العنوان والفنان داخل ملفات M4A',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.download_rounded,
                            color: AppTheme.accentCyan, size: 20),
                        const SizedBox(width: 8),
                        const Text(
                          'تنزيلات متزامنة',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        Text(
                          '${settings.maxConcurrentDownloads}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (var n = 1; n <= 5; n++)
                          ChoiceChip(
                            label: Text('$n',
                                style: const TextStyle(fontSize: 12)),
                            selected:
                                settings.maxConcurrentDownloads == n,
                            onSelected: (_) =>
                                settings.setMaxConcurrentDownloads(n),
                            selectedColor:
                                AppTheme.accentCyan.withOpacity(0.22),
                            backgroundColor: AppTheme.chipFillOf(context),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'مجلد الحفظ الفرعي',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _folderController,
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'مثال: رحلات (فارغ = الافتراضي)',
                        hintStyle: TextStyle(
                          color:
                              AppTheme.textSecondaryOf(context).withOpacity(0.55),
                          fontSize: 12.5,
                        ),
                        filled: true,
                        fillColor: AppTheme.fieldFillOf(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.check_rounded, size: 18),
                          tooltip: 'حفظ',
                          onPressed: () async {
                            await settings.setSaveFolderName(
                                _folderController.text);
                            _snack('تم حفظ مجلد التنزيلات.');
                          },
                        ),
                      ),
                      onSubmitted: (v) async {
                        await settings.setSaveFolderName(v);
                        _snack('تم حفظ مجلد التنزيلات.');
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // خيارات
        GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                value: settings.autoPasteClipboard,
                onChanged: settings.setAutoPasteClipboard,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.content_paste_rounded,
                    color: AppTheme.accentCyan, size: 21),
                title: const Text(
                  'لصق الرابط تلقائياً',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'يعرض اقتراحاً عند وجود رابط في الحافظة',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              SwitchListTile(
                value: settings.autoImportPhotos,
                onChanged: settings.setAutoImportPhotos,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.photo_library_rounded,
                    color: AppTheme.accentIndigo, size: 21),
                title: const Text(
                  'استيراد الصور والفيديو إلى المعرض',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'يُحفظ أيضاً داخل مجلد Osaid File',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              SwitchListTile(
                value: settings.keepScreenOn,
                onChanged: settings.setKeepScreenOn,
                activeTrackColor: AppTheme.accentCyan,
                secondary: const Icon(Icons.light_mode_rounded,
                    color: AppTheme.accentAmber, size: 21),
                title: const Text(
                  'إبقاء الشاشة مضاءة أثناء التنزيل',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'يمنع إيقاف التنزيل عند ترك الهاتف',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // المجلدات
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.folder_copy_rounded,
                      color: AppTheme.accentAmber, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'مجلدات Osaid File',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _folderRow('الملفات المحمّلة',
                  'تطبيق «الملفات» ← على iPhone ← Osaid File'),
              _folderRow('إلى الكمبيوتر',
                  'انقل نصوصاً وملفات إلى برنامج Osaid File على ويندوز'),
              _folderRow('من الكمبيوتر',
                  'ضع الملفات هنا فيظهر زر استيرادها إلى المعرض'),
              const SizedBox(height: 4),
              Text(
                'عدد التنزيلات في السجل: ${provider.tasks.length}',
                style: TextStyle(
                    fontSize: 11.5, color: AppTheme.textSecondaryOf(context)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // حول — افتح شاشة «عن التطبيق»
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const AboutScreen()),
          ),
          child: GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      gradient: AppTheme.brandGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.bolt_rounded,
                        color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Osaid File',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'الإصدار 1.0.0',
                          style: TextStyle(
                              fontSize: 11.5, color: AppTheme.textSecondaryOf(context)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'محمّل روابط ونقل ملفات من الكمبيوتر إلى الآيفون. '
                'يدعم الروابط المباشرة على الجهاز، ويستخدم برنامج Osaid File على الكمبيوتر '
                'لتشغيل yt-dlp على أكثر من 1800 منصة، مع عرض الجودة والحجم قبل وأثناء التنزيل.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondaryOf(context),
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.accentAmber.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.accentAmber.withOpacity(0.25),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded,
                        size: 16, color: AppTheme.accentAmber),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'لا يدعم Osaid File المحتوى المدفوع المحمي بـ DRM '
                        '(Netflix وDisney+ وPrime Video وSpotify وShahid وغيرها)، '
                        'ولا يتجاوز أي قيود حقوق نشر. نزّل فقط ما تملك حق تنزيله.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondaryOf(context),
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _statusPill(SettingsProvider settings) {
    final connected = settings.hasPcHost;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: (connected ? AppTheme.accentEmerald : AppTheme.accentAmber)
            .withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        connected ? 'مرتبط' : 'غير مرتبط',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: connected ? AppTheme.accentEmerald : AppTheme.accentAmber,
        ),
      ),
    );
  }

  Widget _folderRow(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.subdirectory_arrow_right_rounded,
              size: 16, color: AppTheme.textSecondaryOf(context)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                      fontSize: 11, color: AppTheme.textSecondaryOf(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _qualityLabel(String value) {
    return switch (value) {
      'best' => 'أفضل جودة',
      '2160' => '4K',
      '1440' => '2K',
      '1080' => '1080p',
      '720' => '720p',
      '480' => '480p',
      'audio' => 'صوت فقط',
      _ => value,
    };
  }
}
