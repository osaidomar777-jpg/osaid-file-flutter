import '../core/formatters.dart';

enum QualityKind { video, audio, image, file }

/// خيار جودة واحد لكل رابط: التسمية والحجم والصيغة.
class QualityOption {
  final String id;
  final String label;
  final QualityKind kind;
  final int height;
  final int? sizeBytes;
  final String extension;
  final String url;
  final int? pcCode;
  final Map<String, String> headers;

  const QualityOption({
    required this.id,
    required this.label,
    required this.kind,
    required this.height,
    required this.extension,
    required this.url,
    this.sizeBytes,
    this.pcCode,
    this.headers = const {},
  });

  String get sizeText => Formatters.bytes(sizeBytes);

  bool get isAudio => kind == QualityKind.audio;
  bool get isImage => kind == QualityKind.image;
  bool get isVideo => kind == QualityKind.video;

  String get formatBadge {
    if (kind == QualityKind.audio) return extension.toUpperCase();
    if (kind == QualityKind.image) return extension.toUpperCase();
    return 'MP4';
  }
}

/// نتيجة تحليل رابط واحد.
class MediaAnalysis {
  final String url;
  final String title;
  final String site;
  final String duration;
  final List<QualityOption> qualities;
  final String? thumbnailUrl;
  final String? caption;
  final bool viaPC;

  /// مضيف الجسر الذي حلّل هذا الرابط (كمبيوتر أو سحابة)، أو null
  /// إن كان التحليل على الجهاز. يُستخدم عند التنزيل ليعرف التطبيق
  /// من أي خادم يجلب الملف — لا يُحفظ إلا في المهمة.
  final String? bridgeHost;

  const MediaAnalysis({
    required this.url,
    required this.title,
    required this.site,
    required this.duration,
    required this.qualities,
    this.thumbnailUrl,
    this.caption,
    this.viaPC = false,
    this.bridgeHost,
  });

  int? get totalBytes {
    for (final option in qualities) {
      if (option.sizeBytes != null && option.sizeBytes! > 0) {
        return option.sizeBytes;
      }
    }
    return null;
  }

  String get sizeText {
    final preferredBytes = bestVideo?.sizeBytes ??
        bestAudio?.sizeBytes ??
        image?.sizeBytes ??
        totalBytes;
    return Formatters.bytes(preferredBytes);
  }

  /// الأنواع الموجودة فعلاً في التحليل، بالترتيب فيديو ثم صوت ثم صورة ثم ملف.
  /// تُستخدم لنافذة اختيار التنزيل فلا تعرض تبويباً فارغاً أبداً.
  List<QualityKind> get availableKinds => [
        if (videoOptions.isNotEmpty) QualityKind.video,
        if (audioOptions.isNotEmpty) QualityKind.audio,
        if (imageOptions.isNotEmpty) QualityKind.image,
        if (qualities.any((q) => q.kind == QualityKind.file))
          QualityKind.file,
      ];

  /// صحيح عندما يكون الرابط صورة فقط (لا فيديو ولا صوت).
  bool get isImageOnly =>
      availableKinds.length == 1 &&
      availableKinds.first == QualityKind.image;

  /// خيارات نوع واحد مرتبة: الفيديو بالأعلى جودة أولاً، والصوت بالأكبر
  /// حجماً أولاً، والصور بترتيب الصفحة.
  List<QualityOption> sortedOptionsFor(QualityKind kind) {
    final options = switch (kind) {
      QualityKind.video => videoOptions,
      QualityKind.audio => audioOptions,
      QualityKind.image => imageOptions,
      QualityKind.file =>
        qualities.where((q) => q.kind == QualityKind.file).toList(),
    };
    final sorted = [...options];
    switch (kind) {
      case QualityKind.video:
        sorted.sort((a, b) {
          final byHeight = b.height.compareTo(a.height);
          if (byHeight != 0) return byHeight;
          return (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0);
        });
      case QualityKind.audio:
      case QualityKind.file:
        sorted.sort((a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0));
      case QualityKind.image:
        break;
    }
    return sorted;
  }

  QualityOption? bestFor(QualityKind kind) {
    final options = sortedOptionsFor(kind);
    return options.isEmpty ? null : options.first;
  }

  List<QualityOption> get videoOptions =>
      qualities.where((q) => q.kind == QualityKind.video).toList();

  List<QualityOption> get audioOptions =>
      qualities.where((q) => q.kind == QualityKind.audio).toList();

  List<QualityOption> get imageOptions =>
      qualities.where((q) => q.kind == QualityKind.image).toList();

  QualityOption? get bestVideo {
    if (videoOptions.isEmpty) return null;
    final sorted = [...videoOptions]
      ..sort((a, b) => b.height.compareTo(a.height));
    return sorted.first;
  }

  QualityOption? get bestAudio {
    if (audioOptions.isEmpty) return null;
    final sorted = [...audioOptions]
      ..sort((a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0));
    return sorted.first;
  }

  QualityOption? get image =>
      imageOptions.isNotEmpty ? imageOptions.first : null;
}

enum AnalysisState { waiting, analyzing, ready, failed }

/// صف واحد في قائمة نتائج التحليل (قبل التنزيل).
class AnalysisItem {
  final String id;
  final String url;
  AnalysisState state;
  MediaAnalysis? analysis;
  String? error;
  String? selectedQualityId;
  bool queued;

  AnalysisItem({
    required this.id,
    required this.url,
    this.state = AnalysisState.waiting,
    this.analysis,
    this.error,
    this.selectedQualityId,
    this.queued = false,
  });

  bool get isReady => state == AnalysisState.ready && analysis != null;

  QualityOption? qualityFor(MediaAnalysis result, {QualityKind? preferred}) {
    if (selectedQualityId != null) {
      for (final option in result.qualities) {
        if (option.id == selectedQualityId) return option;
      }
    }
    switch (preferred) {
      case QualityKind.audio:
        return result.bestAudio ?? result.bestVideo ?? result.image;
      case QualityKind.image:
        return result.image ?? result.bestVideo;
      case QualityKind.video:
      case QualityKind.file:
      case null:
        // الفيديو أولاً، ثم الصوت، ثم الصورة: لا يفوز ملصق صورة على
        // فيديو أو صوت موجودين فعلاً في التحليل.
        return result.bestVideo ?? result.bestAudio ?? result.image;
    }
  }
}

class FailedLink {
  final String url;
  final DateTime addedAt;

  const FailedLink({required this.url, required this.addedAt});

  Map<String, dynamic> toJson() => {
        'url': url,
        'addedAt': addedAt.toIso8601String(),
      };

  factory FailedLink.fromJson(Map<String, dynamic> json) => FailedLink(
        url: json['url'] as String? ?? '',
        addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

enum TaskStatus { queued, downloading, completed, failed, cancelled }

/// مهمة تنزيل واحدة في سجل Osaid File.
class DownloadTask {
  final String id;
  final String url;
  String title;
  String site;
  String? thumbnailUrl;
  QualityKind kind;
  String qualityLabel;
  int? totalBytes;
  int receivedBytes;
  TaskStatus status;
  String? filePath;
  String? error;
  bool importedToGallery;
  final DateTime createdAt;
  String downloadUrl;
  String extension;
  Map<String, String> headers;

  // حقول مؤقتة أثناء التشغيل فقط.
  bool cancelled;
  bool paused;
  double speed;
  double remoteProgress;
  String? pcId;
  int? pcCode;

  /// مضيف الجسر (كمبيوتر أو سحابة) الذي يملك هذا التنزيل؛ فارغ
  /// للتنزيل المباشر وللمهام القديمة (تعود حينها لجسر الكمبيوتر).
  String bridgeHost;

  DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    required this.site,
    required this.kind,
    required this.qualityLabel,
    required this.createdAt,
    this.thumbnailUrl,
    this.totalBytes,
    this.receivedBytes = 0,
    this.status = TaskStatus.queued,
    this.filePath,
    this.error,
    this.importedToGallery = false,
    this.downloadUrl = '',
    this.extension = '',
    this.headers = const {},
    this.cancelled = false,
    this.paused = false,
    this.speed = 0,
    this.remoteProgress = 0,
    this.pcId,
    this.pcCode,
    this.bridgeHost = '',
  });

  double get progress {
    if (status == TaskStatus.completed) return 1;
    final total = totalBytes ?? 0;
    if (total > 0) return (receivedBytes / total).clamp(0.0, 1.0);
    return remoteProgress.clamp(0.0, 1.0);
  }

  bool get isActive =>
      (status == TaskStatus.queued || status == TaskStatus.downloading) &&
      !paused;

  String get sizeText {
    if (totalBytes != null && totalBytes! > 0) {
      return '${Formatters.bytes(receivedBytes)} / ${Formatters.bytes(totalBytes)}';
    }
    if (remoteProgress > 0) return '${(remoteProgress * 100).round()}%';
    return '';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'site': site,
        'thumbnailUrl': thumbnailUrl,
        'kind': kind.name,
        'qualityLabel': qualityLabel,
        'totalBytes': totalBytes,
        'receivedBytes': receivedBytes,
        'status': status.name,
        'filePath': filePath,
        'error': error,
        'importedToGallery': importedToGallery,
        'createdAt': createdAt.toIso8601String(),
        'downloadUrl': downloadUrl,
        'extension': extension,
        'headers': headers,
        'pcCode': pcCode,
        'paused': paused,
        'bridgeHost': bridgeHost,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    var status = TaskStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => TaskStatus.failed,
    );
    var error = json['error'] as String?;
    if (status == TaskStatus.downloading || status == TaskStatus.queued) {
      status = TaskStatus.failed;
      error ??= 'توقف التنزيل قبل اكتماله. اضغط إعادة للمتابعة.';
    }
    return DownloadTask(
      id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      site: json['site'] as String? ?? '',
      thumbnailUrl: json['thumbnailUrl'] as String?,
      kind: QualityKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => QualityKind.file,
      ),
      qualityLabel: json['qualityLabel'] as String? ?? '',
      totalBytes: (json['totalBytes'] as num?)?.toInt(),
      receivedBytes: (json['receivedBytes'] as num?)?.toInt() ?? 0,
      status: status,
      filePath: json['filePath'] as String?,
      error: error,
      importedToGallery: json['importedToGallery'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      downloadUrl: json['downloadUrl'] as String? ?? '',
      extension: json['extension'] as String? ?? '',
      headers: (json['headers'] as Map?)?.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          ) ??
          const {},
      pcCode: (json['pcCode'] as num?)?.toInt(),
      paused: json['paused'] as bool? ?? false,
      bridgeHost: json['bridgeHost'] as String? ?? '',
    );
  }
}
