import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media_models.dart';
import 'pc_bridge_service.dart';

class SettingsProvider extends ChangeNotifier {
  static const _keyPcHost = 'osaid.pcHost';
  static const _keyPcName = 'osaid.pcName';
  static const _keyPreferredQuality = 'osaid.preferredQuality';
  static const _keyAutoPaste = 'osaid.autoPasteClipboard';
  static const _keyAutoImport = 'osaid.autoImportPhotos';
  static const _keyKeepAwake = 'osaid.keepScreenOn';

  static const List<String> qualityPreferences = [
    'best',
    '2160',
    '1440',
    '1080',
    '720',
    '480',
    'audio',
  ];

  bool _loaded = false;
  String _pcHost = '';
  String _pcName = '';
  String _preferredQuality = 'best';
  bool _autoPasteClipboard = true;
  bool _autoImportPhotos = true;
  bool _keepScreenOn = true;
  bool _isCheckingPc = false;

  bool get loaded => _loaded;
  String get pcHost => _pcHost;
  String get pcName => _pcName;
  String get preferredQuality => _preferredQuality;
  bool get autoPasteClipboard => _autoPasteClipboard;
  bool get autoImportPhotos => _autoImportPhotos;
  bool get keepScreenOn => _keepScreenOn;
  bool get isCheckingPc => _isCheckingPc;

  bool get hasPcHost => _pcHost.trim().isNotEmpty;

  QualityKind get preferredKind =>
      _preferredQuality == 'audio' ? QualityKind.audio : QualityKind.video;

  String get preferredQualityLabel {
    return switch (_preferredQuality) {
      'best' => 'أفضل جودة',
      '2160' => '2160p · 4K',
      '1440' => '1440p · 2K',
      '1080' => '1080p · Full HD',
      '720' => '720p · HD',
      '480' => '480p',
      'audio' => 'صوت فقط',
      _ => 'أفضل جودة',
    };
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _pcHost = prefs.getString(_keyPcHost) ?? '';
    _pcName = prefs.getString(_keyPcName) ?? '';
    _preferredQuality = prefs.getString(_keyPreferredQuality) ?? 'best';
    if (!qualityPreferences.contains(_preferredQuality)) {
      _preferredQuality = 'best';
    }
    _autoPasteClipboard = prefs.getBool(_keyAutoPaste) ?? true;
    _autoImportPhotos = prefs.getBool(_keyAutoImport) ?? true;
    _keepScreenOn = prefs.getBool(_keyKeepAwake) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setPcHost(String value) async {
    _pcHost = value.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPcHost, _pcHost);
    if (_pcHost.isEmpty) {
      _pcName = '';
      await prefs.remove(_keyPcName);
    }
    notifyListeners();
  }

  Future<void> setPreferredQuality(String value) async {
    if (!qualityPreferences.contains(value)) return;
    _preferredQuality = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPreferredQuality, value);
    notifyListeners();
  }

  Future<void> setAutoPasteClipboard(bool value) async {
    _autoPasteClipboard = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoPaste, value);
    notifyListeners();
  }

  Future<void> setAutoImportPhotos(bool value) async {
    _autoImportPhotos = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoImport, value);
    notifyListeners();
  }

  Future<void> setKeepScreenOn(bool value) async {
    _keepScreenOn = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyKeepAwake, value);
    notifyListeners();
  }

  /// يتحقق من جسر الكمبيوتر المحفوظ ويعيد اسم الجهاز عند النجاح.
  Future<String?> verifyPc({PcBridgeService? client}) async {
    if (!hasPcHost) return null;
    _isCheckingPc = true;
    notifyListeners();
    final bridge = client ?? PcBridgeService();
    try {
      final name = await bridge.ping(_pcHost);
      if (name != null) {
        _pcName = name;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyPcName, name);
      }
      return name;
    } finally {
      _isCheckingPc = false;
      notifyListeners();
    }
  }

  /// يبحث عن Osaid File على الكمبيوتر في نفس شبكة Wi-Fi ويحفظ عنوانه.
  Future<String?> discoverPc({PcBridgeService? client}) async {
    _isCheckingPc = true;
    notifyListeners();
    try {
      final host = await PcBridgeService.discover();
      if (host == null || host.isEmpty) return null;

      final bridge = client ?? PcBridgeService();
      final name = await bridge.ping(host) ?? 'Osaid File';
      _pcHost = host;
      _pcName = name;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyPcHost, host);
      await prefs.setString(_keyPcName, name);
      return name;
    } finally {
      _isCheckingPc = false;
      notifyListeners();
    }
  }

  /// اختيار الجودة المفضلة من نتيجة تحليل.
  String pickQualityId(MediaAnalysis analysis) {
    if (_preferredQuality == 'audio') {
      return analysis.bestAudio?.id ??
          analysis.bestVideo?.id ??
          analysis.qualities.first.id;
    }
    if (_preferredQuality == 'best') {
      return (analysis.bestVideo ?? analysis.image ?? analysis.bestAudio)!
          .id;
    }
    final height = int.tryParse(_preferredQuality);
    if (height != null) {
      final candidates = analysis.videoOptions
          .where((option) => option.height > 0 && option.height <= height)
          .toList()
        ..sort((a, b) => b.height.compareTo(a.height));
      if (candidates.isNotEmpty) return candidates.first.id;
    }
    return (analysis.bestVideo ?? analysis.qualities.first).id;
  }
}
