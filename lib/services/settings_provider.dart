import 'package:flutter/material.dart';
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
  static const _keyThemeMode = 'osaid.themeMode';
  static const _keyWifiOnly = 'osaid.wifiOnlyDownloads';
  static const _keySaveSubtitles = 'osaid.saveSubtitles';
  static const _keyTagAudio = 'osaid.tagAudioFiles';
  static const _keySaveFolder = 'osaid.saveFolderName';
  static const _keyMaxConcurrent = 'osaid.maxConcurrentDownloads';
  static const _keyCloudHost = 'osaid.cloudHost';
  static const _keyCloudApiKey = 'osaid.cloudApiKey';
  static const _keyCloudEnabled = 'osaid.cloudEnabled';
  static const _keyCloudName = 'osaid.cloudName';

  static const List<String> themeModes = ['light', 'dark'];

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
  String _themeMode = 'light';
  bool _isCheckingPc = false;
  bool _wifiOnlyDownloads = false;
  bool _saveSubtitles = false;
  bool _tagAudioFiles = true;
  String _saveFolderName = '';
  int _maxConcurrentDownloads = 1;
  // السحابة (سيرفر yt-dlp) — بديل عن الكمبيوتر، تُستخدم عند غيابه.
  String _cloudHost = '';
  String _cloudApiKey = '';
  bool _cloudEnabled = false;
  String _cloudName = '';
  bool _isCheckingCloud = false;

  bool get loaded => _loaded;
  String get pcHost => _pcHost;
  String get pcName => _pcName;
  String get preferredQuality => _preferredQuality;
  bool get autoPasteClipboard => _autoPasteClipboard;
  bool get autoImportPhotos => _autoImportPhotos;
  bool get keepScreenOn => _keepScreenOn;
  bool get isCheckingPc => _isCheckingPc;
  String get themeModeValue => _themeMode;

  /// الفاتح هو الافتراضي — نفس واجهات Osaid File البيضاء/الزرقاء.
  bool get isLightTheme => _themeMode == 'light';
  ThemeMode get themeMode =>
      isLightTheme ? ThemeMode.light : ThemeMode.dark;

  /// التنزيل على Wi-Fi فقط (NimbleClip): عند التفعيل تنتظر المهام
  /// حتى يتوفر اتصال Wi-Fi/كبل، وتُستأنف وحدها.
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  /// حفظ ترجمة يوتيوب .srt بجانب الفيديو (NimbleClip).
  bool get saveSubtitles => _saveSubtitles;
  /// إضافة العنوان/الفنان إلى الصوت M4A (NimbleClip).
  bool get tagAudioFiles => _tagAudioFiles;
  /// مجلد فرعي داخل مجلد Osaid File لحفظ التنزيلات (فارغ = الافتراضي).
  String get saveFolderName => _saveFolderName;
  /// عدد التنزيلات المتزامنة في الطابور الواحد 1-5 (NimbleClip).
  int get maxConcurrentDownloads => _maxConcurrentDownloads;

  /// السحابة: رابط السيرفر، ومفتاح API الاختياري، والتفعيل، والاسم.
  String get cloudHost => _cloudHost;
  String get cloudApiKey => _cloudApiKey;
  bool get cloudEnabled => _cloudEnabled;
  String get cloudName => _cloudName;
  bool get isCheckingCloud => _isCheckingCloud;

  bool get hasCloudHost => _cloudHost.trim().isNotEmpty;

  /// السحابة مفعّلة فعلاً: مفعّلة ورابطها مضبوط.
  bool get hasCloud => _cloudEnabled && hasCloudHost;

  /// رابط السحابة المضبوط بعد التطبيع (null إن لم يُضبط).
  String? get effectiveCloudHost => hasCloud ? cloudHost : null;

  /// يعيد رابط السحابة بعد تطبيع PcBridgeService نفسه.
  String? cloudBase() => PcBridgeService.normalizeBase(_cloudHost);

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
    _themeMode = prefs.getString(_keyThemeMode) ?? 'light';
    if (!themeModes.contains(_themeMode)) _themeMode = 'light';
    _wifiOnlyDownloads = prefs.getBool(_keyWifiOnly) ?? false;
    _saveSubtitles = prefs.getBool(_keySaveSubtitles) ?? false;
    _tagAudioFiles = prefs.getBool(_keyTagAudio) ?? true;
    _saveFolderName = prefs.getString(_keySaveFolder) ?? '';
    _maxConcurrentDownloads = prefs.getInt(_keyMaxConcurrent) ?? 1;
    if (_maxConcurrentDownloads < 1 || _maxConcurrentDownloads > 5) {
      _maxConcurrentDownloads = 1;
    }
    _cloudHost = prefs.getString(_keyCloudHost) ?? '';
    _cloudApiKey = prefs.getString(_keyCloudApiKey) ?? '';
    _cloudEnabled = prefs.getBool(_keyCloudEnabled) ?? false;
    _cloudName = prefs.getString(_keyCloudName) ?? '';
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

  Future<void> setCloudHost(String value) async {
    _cloudHost = value.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCloudHost, _cloudHost);
    if (_cloudHost.isEmpty) {
      _cloudName = '';
      await prefs.remove(_keyCloudName);
    }
    notifyListeners();
  }

  Future<void> setCloudApiKey(String value) async {
    _cloudApiKey = value.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCloudApiKey, _cloudApiKey);
    notifyListeners();
  }

  Future<void> setCloudEnabled(bool value) async {
    _cloudEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCloudEnabled, value);
    notifyListeners();
  }

  /// يتحقق من سيرفر السحابة المحفوظ ويعيد اسمه عند النجاح.
  Future<String?> verifyCloud({PcBridgeService? client}) async {
    if (!hasCloudHost) return null;
    _isCheckingCloud = true;
    notifyListeners();
    final bridge = client ?? PcBridgeService();
    try {
      final name = await bridge.ping(_cloudHost, apiKey: _cloudApiKey);
      if (name != null) {
        _cloudName = name;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyCloudName, name);
      }
      return name;
    } finally {
      _isCheckingCloud = false;
      notifyListeners();
    }
  }

  Future<void> setPreferredQuality(String value) async {
    if (!qualityPreferences.contains(value)) return;
    _preferredQuality = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPreferredQuality, value);
    notifyListeners();
  }

  Future<void> setThemeMode(String value) async {
    if (!themeModes.contains(value)) return;
    _themeMode = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyThemeMode, value);
    notifyListeners();
  }

  Future<void> setWifiOnlyDownloads(bool value) async {
    _wifiOnlyDownloads = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyWifiOnly, value);
    notifyListeners();
  }

  Future<void> setSaveSubtitles(bool value) async {
    _saveSubtitles = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySaveSubtitles, value);
    notifyListeners();
  }

  Future<void> setTagAudioFiles(bool value) async {
    _tagAudioFiles = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyTagAudio, value);
    notifyListeners();
  }

  /// يطبّع اسم المجلد الفرعي: أحرف وأرقام ومسافات وشرطة فقط، بلا مسارات.
  static String normalizeSaveFolder(String value) {
    var clean = value.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    clean = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length > 40) clean = clean.substring(0, 40).trim();
    if (clean == '.' || clean == '..') return '';
    return clean;
  }

  Future<void> setSaveFolderName(String value) async {
    _saveFolderName = normalizeSaveFolder(value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySaveFolder, _saveFolderName);
    notifyListeners();
  }

  Future<void> setMaxConcurrentDownloads(int value) async {
    if (value < 1 || value > 5) return;
    _maxConcurrentDownloads = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyMaxConcurrent, value);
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
      // الفيديو أولاً، ثم الصوت، ثم الصورة: لا تفوز صورة الملصق
      // على فيديو أو صوت موجودين فعلاً.
      final best = analysis.bestVideo ??
          analysis.bestAudio ??
          analysis.image ??
          (analysis.qualities.isNotEmpty ? analysis.qualities.first : null);
      return best?.id ?? '';
    }
    final height = int.tryParse(_preferredQuality);
    if (height != null) {
      final candidates = analysis.videoOptions
          .where((option) => option.height > 0 && option.height <= height)
          .toList()
        ..sort((a, b) => b.height.compareTo(a.height));
      if (candidates.isNotEmpty) return candidates.first.id;
    }
    return (analysis.bestVideo ??
            analysis.bestAudio ??
            analysis.image ??
            (analysis.qualities.isNotEmpty ? analysis.qualities.first : null))
        ?.id ??
        '';
  }
}
