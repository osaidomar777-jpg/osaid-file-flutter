import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/formatters.dart';
import '../core/url_helper.dart';
import '../models/media_models.dart';
import 'extractor_service.dart';
import 'pc_bridge_service.dart';
import 'playlist_expander.dart';
import 'settings_provider.dart';
import 'storage_service.dart';

class _CancelledException implements Exception {}

/// عقل محمّل Osaid File: تحليل دفعات حتى 20 رابطاً، ثلاث عمليات معاً،
/// قوائم التشغيل، اختيار الجودة والحجم، ثم طابور تنزيل واحد متصل.
class DownloadProvider extends ChangeNotifier {
  static const _keyTasks = 'osaid.tasks';
  static const _keyRecent = 'osaid.recentLinks';
  static const _keyFailed = 'osaid.failedLinks';
  static const _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  final PcBridgeService pc;
  late final ExtractorService _extractor;
  final StorageService storage;
  final http.Client _client;

  final List<AnalysisItem> items = [];
  final List<DownloadTask> _tasks = [];
  final List<FailedLink> _failedLinks = [];
  final List<String> _recentLinks = [];

  bool isAnalyzing = false;
  String statusText = '';
  int completedAnalyses = 0;
  int totalAnalyses = 0;
  String? notice;

  bool _processingQueue = false;
  int _analysisGeneration = 0;
  bool _loaded = false;

  DownloadProvider({
    PcBridgeService? pcBridge,
    ExtractorService? extractor,
    StorageService? storageService,
    http.Client? client,
  })  : pc = pcBridge ?? PcBridgeService(),
        storage = storageService ?? StorageService(),
        _client = client ?? http.Client() {
    _extractor = extractor ?? ExtractorService(pc: pc, client: _client);
  }

  bool get loaded => _loaded;
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  List<String> get recentLinks => List.unmodifiable(_recentLinks);
  List<FailedLink> get failedLinks => List.unmodifiable(_failedLinks);

  int get activeTaskCount => _tasks.where((task) => task.isActive).length;
  int get completedTaskCount =>
      _tasks.where((task) => task.status == TaskStatus.completed).length;
  int get failedTaskCount =>
      _tasks.where((task) => task.status == TaskStatus.failed).length;

  List<DownloadTask> get activeTasks =>
      _tasks.where((task) => task.isActive).toList();
  List<DownloadTask> get completedTasks => _tasks
      .where((task) => task.status == TaskStatus.completed)
      .toList();
  List<DownloadTask> get failedTasks =>
      _tasks.where((task) => task.status == TaskStatus.failed).toList();

  List<AnalysisItem> get readyItems =>
      items.where((item) => item.isReady && !item.queued).toList();

  double get analysisProgress {
    if (totalAnalyses <= 0) return 0;
    return (completedAnalyses / totalAnalyses).clamp(0.0, 1.0);
  }

  // MARK: - التحميل من الذاكرة

  Future<void> load() async {
    final prefs = await _getPrefs();
    _recentLinks
      ..clear()
      ..addAll((prefs.getStringList(_keyRecent) ?? []).take(20));
    _failedLinks.clear();
    final failedRaw = prefs.getStringList(_keyFailed) ?? [];
    for (final raw in failedRaw.take(10)) {
      try {
        final value = jsonDecode(raw);
        if (value is Map) {
          _failedLinks.add(FailedLink.fromJson(Map<String, dynamic>.from(value)));
        }
      } catch (_) {
        // نتجاهل السجل التالف.
      }
    }
    _tasks.clear();
    final tasksRaw = prefs.getStringList(_keyTasks) ?? [];
    for (final raw in tasksRaw.take(200)) {
      try {
        final value = jsonDecode(raw);
        if (value is Map) {
          _tasks.add(DownloadTask.fromJson(Map<String, dynamic>.from(value)));
        }
      } catch (_) {
        // نتجاهل المهمة التالفة.
      }
    }
    _tasks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _loaded = true;
    notifyListeners();
  }

  Future<SharedPreferences> _getPrefs() => SharedPreferences.getInstance();

  // MARK: - التحليل

  Future<void> analyzeBatch(String text, SettingsProvider settings) async {
    final rawUrls = UrlHelper.extractUrls(text);
    if (rawUrls.isEmpty) {
      notice = 'لم أجد رابطاً صالحاً. الصق رابطاً واحداً أو أكثر يبدأ بـ http.';
      notifyListeners();
      return;
    }

    final generation = ++_analysisGeneration;
    isAnalyzing = true;
    completedAnalyses = 0;
    totalAnalyses = 0;
    notice = null;
    items.clear();
    notifyListeners();

    var urls = rawUrls;
    if (urls.length > UrlHelper.maximumBatchUrls) {
      urls = urls.take(UrlHelper.maximumBatchUrls).toList();
      notice = 'الحد الأقصى ${UrlHelper.maximumBatchUrls} رابطاً في الدفعة؛ '
          'تم الاحتفاظ بأول ${UrlHelper.maximumBatchUrls}.';
    }

    // قائمة التشغيل رابط واحد يقف مكان عدة فيديوهات، فتُوسّع قبل التحليل.
    final expanded = <String>[];
    for (final url in urls) {
      if (generation != _analysisGeneration) return;
      if (PlaylistExpander.isPlaylist(url)) {
        statusText = 'جارٍ قراءة قائمة التشغيل…';
        notifyListeners();
        final result = await PlaylistExpander.expand(url);
        if (result.links.isNotEmpty) {
          expanded.addAll(result.links);
          if (result.truncated) {
            notice = 'قائمة التشغيل أطول من ${UrlHelper.maximumBatchUrls}؛ '
                'تم الاحتفاظ بأول ${UrlHelper.maximumBatchUrls}.';
          }
        } else {
          expanded.add(url);
        }
      } else {
        expanded.add(url);
      }
      if (expanded.length >= UrlHelper.maximumBatchUrls) break;
    }

    if (generation != _analysisGeneration) return;

    final seen = <String>{};
    final finalUrls = expanded
        .where((url) => seen.add(url.toLowerCase()))
        .take(UrlHelper.maximumBatchUrls)
        .toList();

    if (finalUrls.isEmpty) {
      isAnalyzing = false;
      statusText = '';
      notice = 'تعذر قراءة قائمة التشغيل أو أنها لا تحتوي روابط.';
      notifyListeners();
      return;
    }

    for (final url in finalUrls) {
      items.add(AnalysisItem(id: _taskId(), url: url));
    }
    totalAnalyses = items.length;
    statusText = 'جارٍ تحليل ${items.length} رابطاً…';
    notifyListeners();

    for (var start = 0; start < items.length; start += 3) {
      if (generation != _analysisGeneration) return;
      final end = (start + 3) > items.length ? items.length : start + 3;
      final batch = items.sublist(start, end);
      for (final item in batch) {
        item.state = AnalysisState.analyzing;
      }
      notifyListeners();

      await Future.wait(batch.map((item) => _analyzeItem(item, settings, generation)));
      if (generation != _analysisGeneration) return;
    }

    isAnalyzing = false;
    statusText = '';
    final failed = items.where((item) => item.state == AnalysisState.failed).length;
    if (failed == 0) {
      notice = 'تم تحليل ${items.length} رابطاً بنجاح.';
    } else {
      notice = 'اكتمل التحليل: ${items.length - failed} جاهز و$failed فشل.';
    }
    notifyListeners();
  }

  Future<void> _analyzeItem(
    AnalysisItem item,
    SettingsProvider settings,
    int generation,
  ) async {
    try {
      final analysis = await _extractor.analyze(
        item.url,
        pcHost: settings.pcHost,
      );
      if (generation != _analysisGeneration) return;
      item.analysis = analysis;
      item.state = AnalysisState.ready;
      item.error = null;
      item.selectedQualityId = settings.pickQualityId(analysis);
      _addRecent(item.url);
      _removeFailed(item.url);
    } catch (error) {
      if (generation != _analysisGeneration) return;
      item.state = AnalysisState.failed;
      item.error = _message(error);
      _addFailed(item.url);
    }
    completedAnalyses++;
    notifyListeners();
  }

  Future<void> retryAnalysis(AnalysisItem item, SettingsProvider settings) async {
    item.state = AnalysisState.analyzing;
    item.error = null;
    notifyListeners();
    try {
      final analysis = await _extractor.analyze(item.url, pcHost: settings.pcHost);
      item.analysis = analysis;
      item.state = AnalysisState.ready;
      item.selectedQualityId = settings.pickQualityId(analysis);
      _addRecent(item.url);
      _removeFailed(item.url);
    } catch (error) {
      item.state = AnalysisState.failed;
      item.error = _message(error);
      _addFailed(item.url);
    }
    notifyListeners();
  }

  Future<void> analyzeOne(String url, SettingsProvider settings) async {
    final item = AnalysisItem(id: _taskId(), url: url, state: AnalysisState.analyzing);
    items.insert(0, item);
    notifyListeners();
    try {
      final analysis = await _extractor.analyze(url, pcHost: settings.pcHost);
      item.analysis = analysis;
      item.state = AnalysisState.ready;
      item.selectedQualityId = settings.pickQualityId(analysis);
      _addRecent(url);
      _removeFailed(url);
    } catch (error) {
      item.state = AnalysisState.failed;
      item.error = _message(error);
      _addFailed(url);
    }
    notifyListeners();
  }

  void clearResults() {
    _analysisGeneration++;
    items.clear();
    isAnalyzing = false;
    statusText = '';
    completedAnalyses = 0;
    totalAnalyses = 0;
    notice = null;
    notifyListeners();
  }

  void removeAnalysisItem(AnalysisItem item) {
    items.removeWhere((entry) => entry.id == item.id);
    notifyListeners();
  }

  void selectQuality(AnalysisItem item, String qualityId) {
    item.selectedQualityId = qualityId;
    notifyListeners();
  }

  void dismissNotice() {
    notice = null;
    notifyListeners();
  }

  void removeFailedLink(String url) {
    _removeFailed(url);
    notifyListeners();
  }

  // MARK: - الطابور

  bool download(AnalysisItem item, SettingsProvider settings) {
    final analysis = item.analysis;
    if (analysis == null || item.queued) return false;
    final quality = item.qualityFor(analysis, preferred: settings.preferredKind);
    if (quality == null) return false;

    final task = DownloadTask(
      id: _taskId(),
      url: analysis.url,
      title: analysis.title,
      site: analysis.site,
      thumbnailUrl: analysis.thumbnailUrl,
      kind: quality.kind,
      qualityLabel: quality.label,
      createdAt: DateTime.now(),
      totalBytes: quality.sizeBytes,
      status: TaskStatus.queued,
      downloadUrl: quality.url,
      extension: quality.extension,
      headers: quality.headers,
      pcCode: quality.pcCode,
    );

    item.queued = true;
    _tasks.insert(0, task);
    _persistTasks();
    notifyListeners();
    _enqueue(settings);
    return true;
  }

  int downloadAllReady(SettingsProvider settings) {
    var added = 0;
    for (final item in items) {
      if (item.isReady && !item.queued) {
        if (download(item, settings)) added++;
      }
    }
    return added;
  }

  void retryTask(DownloadTask task, SettingsProvider settings) {
    if (task.isActive) return;
    task.status = TaskStatus.queued;
    task.error = null;
    task.cancelled = false;
    task.receivedBytes = 0;
    task.remoteProgress = 0;
    task.speed = 0;
    _persistTasks();
    notifyListeners();
    _enqueue(settings);
  }

  void cancelTask(DownloadTask task) {
    task.cancelled = true;
    if (task.status == TaskStatus.queued) {
      task.status = TaskStatus.cancelled;
      task.error = 'أُلغي التنزيل.';
      _persistTasks();
    }
    notifyListeners();
  }

  Future<void> deleteTask(DownloadTask task) async {
    task.cancelled = true;
    await storage.deleteFile(task.filePath);
    _tasks.removeWhere((entry) => entry.id == task.id);
    _persistTasks();
    notifyListeners();
  }

  void clearFinished() {
    _tasks.removeWhere((task) =>
        task.status == TaskStatus.completed ||
        task.status == TaskStatus.cancelled);
    _persistTasks();
    notifyListeners();
  }

  void clearAllHistory() {
    _tasks.removeWhere((task) => !task.isActive);
    _persistTasks();
    notifyListeners();
  }

  Future<String?> openTask(DownloadTask task) async {
    final path = task.filePath;
    if (path == null || path.isEmpty) return 'الملف غير موجود.';
    if (!await storage.fileExists(path)) {
      return 'حُذف الملف من مجلد Osaid File.';
    }
    final result = await OpenFilex.open(path);
    if (result.type != ResultType.done) {
      return 'تعذر فتح الملف: ${result.message}';
    }
    return null;
  }

  Future<String?> shareTask(DownloadTask task) async {
    final path = task.filePath;
    if (path == null || path.isEmpty || !await storage.fileExists(path)) {
      return 'الملف غير موجود.';
    }
    await Share.shareXFiles([XFile(path)], text: task.title);
    return null;
  }

  void _enqueue(SettingsProvider settings) {
    if (_processingQueue) return;
    _processingQueue = true;
    unawaited(_runQueue(settings));
  }

  Future<void> _runQueue(SettingsProvider settings) async {
    if (settings.keepScreenOn) {
      try {
        await WakelockPlus.enable();
      } catch (_) {}
    }
    try {
      while (true) {
        DownloadTask? next;
        for (final task in _tasks) {
          if (task.status == TaskStatus.queued && !task.cancelled) {
            next = task;
            break;
          }
        }
        if (next == null) break;
        await _processTask(next, settings);
      }
    } finally {
      _processingQueue = false;
      try {
        await WakelockPlus.disable();
      } catch (_) {}
      notifyListeners();
    }
  }

  Future<void> _processTask(DownloadTask task, SettingsProvider settings) async {
    task.status = TaskStatus.downloading;
    task.error = null;
    task.receivedBytes = 0;
    task.remoteProgress = 0;
    task.speed = 0;
    notifyListeners();

    try {
      if (task.pcCode != null) {
        await _downloadViaPc(task, settings);
      } else {
        await _downloadDirect(task);
      }
      if (task.cancelled) throw _CancelledException();

      task.status = TaskStatus.completed;
      task.remoteProgress = 1;
      task.speed = 0;

      final isMedia = task.kind == QualityKind.video ||
          task.kind == QualityKind.image;
      if (settings.autoImportPhotos && isMedia && task.filePath != null) {
        task.importedToGallery =
            await storage.importToGallery(task.filePath!, task.kind);
      }
    } on _CancelledException {
      await _cleanupPartial(task);
      task.status = TaskStatus.cancelled;
      task.error = 'أُلغي التنزيل.';
      task.speed = 0;
    } catch (error) {
      await _cleanupPartial(task);
      task.status = TaskStatus.failed;
      task.error = _message(error);
      task.speed = 0;
    }

    _persistTasks();
    notifyListeners();
  }

  Future<void> _downloadDirect(DownloadTask task) async {
    final raw = task.downloadUrl.isNotEmpty ? task.downloadUrl : task.url;
    final uri = Uri.tryParse(raw);
    if (uri == null) throw Exception('رابط التنزيل غير صالح.');

    final request = http.Request('GET', uri)
      ..headers.addAll({'User-Agent': _userAgent, ...task.headers});
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر تنزيل الملف (رمز ${response.statusCode}).');
    }

    final fileName = _resolveFileName(
      task,
      StorageService.fileNameFromDisposition(
        response.headers['content-disposition'],
      ),
    );
    final path = await storage.uniquePath(fileName, task.kind);
    final file = File(path);
    final sink = file.openWrite();

    final total = response.contentLength;
    if (total != null && total > 0) task.totalBytes = total;
    task.receivedBytes = 0;

    var lastTick = DateTime.now();
    var lastBytes = 0;
    try {
      await for (final chunk in response.stream) {
        if (task.cancelled) throw _CancelledException();
        sink.add(chunk);
        task.receivedBytes += chunk.length;
        final now = DateTime.now();
        final elapsed = now.difference(lastTick).inMilliseconds;
        if (elapsed >= 600) {
          task.speed = (task.receivedBytes - lastBytes) * 1000 / elapsed;
          lastTick = now;
          lastBytes = task.receivedBytes;
          notifyListeners();
        }
      }
    } finally {
      await sink.flush();
      await sink.close();
    }

    task.filePath = path;
    task.totalBytes ??= task.receivedBytes;
  }

  Future<void> _downloadViaPc(DownloadTask task, SettingsProvider settings) async {
    if (!settings.hasPcHost) {
      throw Exception('جسر الكمبيوتر غير متصل. افتح الإعدادات وشغّل الاكتشاف.');
    }
    final originalUrl = task.url;
    final pcId = await pc.start(originalUrl, task.pcCode!, settings.pcHost);
    task.pcId = pcId;

    final deadline = DateTime.now().add(const Duration(minutes: 45));
    String? fileName;
    int? finalSize;

    while (true) {
      if (task.cancelled) throw _CancelledException();
      if (DateTime.now().isAfter(deadline)) {
        throw Exception('انتهت مهلة انتظار الكمبيوتر.');
      }

      final status = await pc.status(pcId, settings.pcHost);
      if (status.size > 0) {
        task.totalBytes = status.size;
      } else {
        task.remoteProgress = (status.progress.clamp(0, 100)) / 100.0;
      }
      if (status.filename.isNotEmpty) fileName = status.filename;
      if (status.title.isNotEmpty) {
        task.title = status.title;
      }

      if (status.isCompleted) {
        finalSize = status.size > 0 ? status.size : null;
        break;
      }
      if (status.isFailed) {
        throw Exception(
          status.error.isNotEmpty ? status.error : 'فشل التنزيل على الكمبيوتر.',
        );
      }

      notifyListeners();
      await Future.delayed(const Duration(seconds: 1));
    }

    final response = await pc.openFile(pcId, settings.pcHost);
    final fallbackName = StorageService.sanitizeFileName(
      '${task.title}.${task.extension.isNotEmpty ? task.extension : 'mp4'}',
    );
    final fileNameToUse = (fileName != null && fileName!.isNotEmpty)
        ? fileName!
        : fallbackName;
    final path = await storage.uniquePath(fileNameToUse, task.kind);
    final file = File(path);
    final sink = file.openWrite();

    task.totalBytes = response.contentLength ?? finalSize ?? task.totalBytes;
    task.receivedBytes = 0;

    var lastTick = DateTime.now();
    var lastBytes = 0;
    try {
      await for (final chunk in response.stream) {
        if (task.cancelled) throw _CancelledException();
        sink.add(chunk);
        task.receivedBytes += chunk.length;
        final now = DateTime.now();
        final elapsed = now.difference(lastTick).inMilliseconds;
        if (elapsed >= 600) {
          task.speed = (task.receivedBytes - lastBytes) * 1000 / elapsed;
          lastTick = now;
          lastBytes = task.receivedBytes;
          notifyListeners();
        }
      }
    } finally {
      await sink.flush();
      await sink.close();
    }

    task.filePath = path;
    task.totalBytes ??= task.receivedBytes;
  }

  String _resolveFileName(DownloadTask task, String fromHeader) {
    var name = fromHeader;
    if (name.isEmpty) name = task.title;
    var extension = task.extension;
    if (extension.isEmpty) {
      extension = StorageService.extensionForMime('');
    }
    if (extension.isEmpty) extension = 'mp4';
    final lower = name.toLowerCase();
    if (!lower.endsWith('.$extension')) {
      final dot = name.lastIndexOf('.');
      if (dot > 0) {
        name = name.substring(0, dot);
      }
      name = '$name.$extension';
    }
    return StorageService.sanitizeFileName(name);
  }

  Future<void> _cleanupPartial(DownloadTask task) async {
    final path = task.filePath;
    task.filePath = null;
    if (path != null && path.isNotEmpty) {
      await storage.deleteFile(path);
    }
  }

  String _message(Object error) {
    var message = error.toString();
    if (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }
    return message.trim().isEmpty ? 'حدث خطأ غير متوقع.' : message.trim();
  }

  String _taskId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_tasks.length}-${items.length}';

  // MARK: - حفظ الحالة

  Future<void> _persistTasks() async {
    final prefs = await _getPrefs();
    final raw = _tasks.take(200).map((task) => jsonEncode(task.toJson())).toList();
    await prefs.setStringList(_keyTasks, raw);
  }

  void _addRecent(String url) {
    _recentLinks.removeWhere((link) => link.toLowerCase() == url.toLowerCase());
    _recentLinks.insert(0, url);
    if (_recentLinks.length > 20) {
      _recentLinks.removeRange(20, _recentLinks.length);
    }
    _persistLists();
  }

  void _addFailed(String url) {
    _failedLinks.removeWhere(
      (link) => link.url.toLowerCase() == url.toLowerCase(),
    );
    _failedLinks.insert(0, FailedLink(url: url, addedAt: DateTime.now()));
    if (_failedLinks.length > 10) {
      _failedLinks.removeRange(10, _failedLinks.length);
    }
    _persistLists();
  }

  void _removeFailed(String url) {
    final before = _failedLinks.length;
    _failedLinks.removeWhere(
      (link) => link.url.toLowerCase() == url.toLowerCase(),
    );
    if (_failedLinks.length != before) _persistLists();
  }

  Future<void> _persistLists() async {
    final prefs = await _getPrefs();
    await prefs.setStringList(_keyRecent, _recentLinks);
    await prefs.setStringList(
      _keyFailed,
      _failedLinks.map((link) => jsonEncode(link.toJson())).toList(),
    );
  }

  @override
  void dispose() {
    _client.close();
    pc.close();
    super.dispose();
  }
}
