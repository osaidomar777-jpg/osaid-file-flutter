import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/download_provider.dart';
import '../services/settings_provider.dart';
import '../services/usb_bridge_service.dart';
import '../theme/app_theme.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'media_bridge_screen.dart';
import 'my_files_screen.dart';
import 'settings_screen.dart';
import 'text_bridge_screen.dart';

/// الشاشة الجامعة لـ Osaid File: محمّل الروابط، التنزيلات، الوسائط، النصوص،
/// والإعدادات — بنفس ترتيب واجهات Osaid File وخلفيته.
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _index = 0;
  UsbBridgeScanResult? _scanResult;
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshBridge());
  }

  Future<void> _refreshBridge() async {
    if (_isScanning) return;
    final bridge = context.read<UsbBridgeService>();
    setState(() => _isScanning = true);
    try {
      final result = await bridge.scanInbox();
      if (mounted) setState(() => _scanResult = result);
    } catch (_) {
      // يبقى آخر فحص معروضاً عند تعذر القراءة.
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  void _goTo(int index) {
    setState(() => _index = index);
    if (index == 3 || index == 4) {
      _refreshBridge();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bridge = context.read<UsbBridgeService>();
    final settings = context.watch<SettingsProvider>();

    final screens = <Widget>[
      HomeScreen(
        onOpenSettings: () => _goTo(5),
        onOpenDownloads: () => _goTo(1),
        onOpenMyFiles: () => _goTo(2),
      ),
      DownloadsScreen(onStartNew: () => _goTo(0)),
      const MyFilesScreen(),
      MediaBridgeScreen(
        bridge: bridge,
        scanResult: _scanResult,
        isScanning: _isScanning,
        onRefresh: _refreshBridge,
      ),
      TextBridgeScreen(
        bridge: bridge,
        scanResult: _scanResult,
        onRefresh: _refreshBridge,
      ),
      const SettingsScreen(),
    ];

    final body = IndexedStack(
      index: _index,
      children: screens,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: settings.isLightTheme
          ? LightBackground(child: body)
          : ProBackground(child: body),
      bottomNavigationBar: _BottomBar(
        index: _index,
        onChanged: _goTo,
        activeDownloads: context.watch<DownloadProvider>().activeTaskCount,
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  final int activeDownloads;

  const _BottomBar({
    required this.index,
    required this.onChanged,
    required this.activeDownloads,
  });

  static const _items = [
    (Icons.bolt_rounded, 'الرئيسية'),
    (Icons.download_rounded, 'التنزيلات'),
    (Icons.folder_rounded, 'ملفاتي'),
    (Icons.perm_media_rounded, 'الوسائط'),
    (Icons.article_rounded, 'النصوص'),
    (Icons.settings_rounded, 'الإعدادات'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.navBarOf(context).withOpacity(0.96),
        border: Border(
          top: BorderSide(color: AppTheme.borderOf(context)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onChanged(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: index == i
                                ? AppTheme.accentCyan.withOpacity(0.14)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                _items[i].$1,
                                size: 22,
                                color: index == i
                                    ? AppTheme.accentCyan
                                    : AppTheme.textSecondaryOf(context),
                              ),
                              if (i == 1 && activeDownloads > 0)
                                Positioned(
                                  left: -7,
                                  top: -5,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.accentRose,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '$activeDownloads',
                                      style: const TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _items[i].$2,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: index == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: index == i
                                ? AppTheme.accentCyan
                                : AppTheme.textSecondaryOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
