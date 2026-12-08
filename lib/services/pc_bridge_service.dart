import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class PcQuality {
  final int code;
  final int height;
  final int bytes;
  final String label;
  final String? size;

  const PcQuality({
    required this.code,
    required this.height,
    required this.bytes,
    required this.label,
    this.size,
  });
}

class PcAnalysis {
  final String title;
  final String site;
  final String duration;
  final String maxQuality;
  final int audioBytes;
  final List<PcQuality> qualities;
  final String? error;

  const PcAnalysis({
    required this.title,
    required this.site,
    required this.duration,
    required this.maxQuality,
    required this.audioBytes,
    required this.qualities,
    this.error,
  });
}

class PcStatus {
  final String id;
  final String status;
  final int progress;
  final String title;
  final String filename;
  final int size;
  final String error;

  const PcStatus({
    required this.id,
    required this.status,
    required this.progress,
    required this.title,
    required this.filename,
    required this.size,
    required this.error,
  });

  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed' || status == 'cancelled';
}

/// عميل جسر Osaid File على الكمبيوتر (نفس بروتوكول برنامج ويندوز):
/// التحليل عبر yt-dlp، بدء التنزيل، متابعة الحالة، وجلب الملف النهائي.
class PcBridgeService {
  static const int defaultPort = 8765;

  final http.Client _client = http.Client();

  /// يقبل عنوان خادم كامل (https) أو عنوان IP محلي.
  static String? normalizeBase(String raw) {
    var clean = raw.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.isEmpty) return null;
    final lower = clean.toLowerCase();
    if (lower.startsWith('https://') || lower.startsWith('http://')) {
      return clean;
    }
    if (RegExp(r':\d+$').hasMatch(clean)) {
      return 'http://$clean';
    }
    return 'http://$clean:$defaultPort';
  }

  /// يتحقق من الخادم ويعيد اسم الكمبيوتر إن كان جسر Osaid File.
  /// مفتاح API اختياري: يُرسل في هيدر X-Osaid-Key لسيرفر السحابة.
  Future<String?> ping(String host, {String? apiKey}) async {
    final base = normalizeBase(host);
    if (base == null) return null;
    try {
      final response = await _client
          .get(Uri.parse('$base/api/ping'),
              headers: _keyHeaders(apiKey))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      final text = response.body;
      if (!text.startsWith('OSAID_BRIDGE|')) return null;
      final name = text.substring('OSAID_BRIDGE|'.length).trim();
      return name.isEmpty ? 'Osaid File' : name;
    } catch (_) {
      return null;
    }
  }

  Map<String, String> _keyHeaders(String? apiKey) =>
      apiKey != null && apiKey.trim().isNotEmpty
          ? {'X-Osaid-Key': apiKey.trim()}
          : const {};

  /// البحث التلقائي عن برنامج Osaid File على نفس شبكة Wi-Fi.
  static Future<String?> discover({Duration timeout = const Duration(seconds: 3)}) async {
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? subscription;
    final completer = Completer<String?>();

    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? datagram;
        try {
          datagram = socket?.receive();
        } catch (_) {
          datagram = null;
        }
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        if (text.startsWith('OSAID_BRIDGE|') && !completer.isCompleted) {
          completer.complete(datagram.address.address);
        }
      });
      socket.send(
        utf8.encode('OSAID_DISCOVER'),
        InternetAddress('255.255.255.255'),
        defaultPort,
      );
    } catch (_) {
      // يُترك النتيجة فارغة عند تعذر البث.
    }

    final result = await completer.future.timeout(timeout, onTimeout: () => null);
    await subscription?.cancel();
    socket?.close();
    return result;
  }

  /// تحليل رابط على الكمبيوتر عبر yt-dlp.
  /// يعمل مع سيرفر السحابة أيضاً بنفس العقد (يُمرَّر apiKey عندها).
  Future<PcAnalysis> analyze(String url, String host, {String? apiKey}) async {
    final base = normalizeBase(host);
    if (base == null) throw Exception('عنوان جسر الكمبيوتر غير صالح.');
    final response = await _client
        .post(
          Uri.parse('$base/api/downloads/analyze'),
          headers: {'Content-Type': 'text/plain; charset=utf-8', ..._keyHeaders(apiKey)},
          body: url,
        )
        .timeout(const Duration(seconds: 90));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر الاتصال ببرنامج Osaid File على الكمبيوتر.');
    }

    final decoded = _decodeJson(response.body);
    final error = (decoded['error'] as String?)?.trim() ?? '';
    if (error.isNotEmpty) throw Exception(error);

    final rawQualities = (decoded['qualities'] as List<dynamic>?) ?? const [];
    final qualities = <PcQuality>[];
    for (final raw in rawQualities) {
      if (raw is! Map) continue;
      qualities.add(PcQuality(
        code: (raw['code'] as num?)?.toInt() ?? 0,
        height: (raw['height'] as num?)?.toInt() ?? 0,
        bytes: (raw['bytes'] as num?)?.toInt() ?? 0,
        label: raw['label'] as String? ?? 'جودة',
        size: raw['size'] as String?,
      ));
    }

    return PcAnalysis(
      title: decoded['title'] as String? ?? '',
      site: decoded['site'] as String? ?? 'Osaid PC',
      duration: decoded['duration'] as String? ?? '',
      maxQuality: decoded['maxQuality'] as String? ?? '',
      audioBytes: (decoded['audioBytes'] as num?)?.toInt() ?? 0,
      qualities: qualities,
    );
  }

  /// يبدأ تنزيلاً على الكمبيوتر ويعيد معرّف المهمة.
  Future<String> start(String url, int quality, String host, {String? apiKey}) async {
    final base = normalizeBase(host);
    if (base == null) throw Exception('عنوان جسر الكمبيوتر غير صالح.');
    final form = 'url=${Uri.encodeQueryComponent(url)}&quality=$quality';
    final response = await _client
        .post(
          Uri.parse('$base/api/downloads/start'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded', ..._keyHeaders(apiKey)},
          body: form,
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر بدء التنزيل على الكمبيوتر.');
    }

    final decoded = _decodeJson(response.body);
    final error = (decoded['error'] as String?)?.trim() ?? '';
    if (error.isNotEmpty) throw Exception(error);
    final id = decoded['id'] as String? ?? '';
    if (id.isEmpty) throw Exception('لم يصل معرّف التنزيل من الكمبيوتر.');
    return id;
  }

  Future<PcStatus> status(String id, String host, {String? apiKey}) async {
    final base = normalizeBase(host);
    if (base == null) throw Exception('عنوان جسر الكمبيوتر غير صالح.');
    final response = await _client
        .get(Uri.parse('$base/api/downloads/status?id=${Uri.encodeQueryComponent(id)}'),
            headers: _keyHeaders(apiKey))
        .timeout(const Duration(seconds: 15));

    final decoded = _decodeJson(response.body);
    return PcStatus(
      id: decoded['id'] as String? ?? id,
      status: decoded['status'] as String? ?? 'failed',
      progress: (decoded['progress'] as num?)?.toInt() ?? 0,
      title: decoded['title'] as String? ?? '',
      filename: decoded['filename'] as String? ?? '',
      size: (decoded['size'] as num?)?.toInt() ?? 0,
      error: decoded['error'] as String? ?? '',
    );
  }

  /// يفتح الملف النهائي من الكمبيوتر كتيار بيانات مع تقدّم القراءة.
  Future<http.StreamedResponse> openFile(String id, String host, {String? apiKey}) async {
    final base = normalizeBase(host);
    if (base == null) throw Exception('عنوان جسر الكمبيوتر غير صالح.');
    final request = http.Request(
      'GET',
      Uri.parse('$base/api/downloads/file?id=${Uri.encodeQueryComponent(id)}'),
    )..headers.addAll(_keyHeaders(apiKey));
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('الملف غير جاهز على الكمبيوتر بعد.');
    }
    return response;
  }

  /// إرسال نص من الآيفون إلى برنامج الكمبيوتر عبر Wi-Fi.
  Future<bool> sendText(String text, String host) async {
    final base = normalizeBase(host);
    if (base == null) return false;
    try {
      final response = await _client
          .post(
            Uri.parse('$base/api/send'),
            headers: {'Content-Type': 'text/plain; charset=utf-8'},
            body: text,
          )
          .timeout(const Duration(seconds: 12));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _decodeJson(String body) {
    try {
      final value = jsonDecode(body);
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return Map<String, dynamic>.from(value);
    } catch (_) {
      // يُترك الخطأ للرسالة العامة.
    }
    throw Exception('رد غير مفهوم من برنامج الكمبيوتر.');
  }

  void close() {
    _client.close();
  }
}
