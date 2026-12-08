/// تنسيق الأحجام والسرعات والمدة بنفس أسلوب Osaid File.
class Formatters {
  static String bytes(int? value) {
    if (value == null || value <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var size = value.toDouble();
    var index = 0;
    while (size >= 1024 && index < units.length - 1) {
      size /= 1024;
      index++;
    }
    final digits = size >= 100 || index == 0 ? 0 : (size >= 10 ? 1 : 2);
    return '${size.toStringAsFixed(digits)} ${units[index]}';
  }

  static String speed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '';
    return '${bytes(bytesPerSecond.round())}/ث';
  }

  static String duration(Duration? value) {
    if (value == null || value.inSeconds <= 0) return '';
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static String remaining(int bytesLeft, double speed) {
    if (speed <= 0 || bytesLeft <= 0) return '';
    final seconds = (bytesLeft / speed).round();
    if (seconds < 60) return 'باقٍ $seconds ث';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return 'باقٍ $minutes د';
    final hours = minutes ~/ 60;
    return 'باقٍ $hours س';
  }

  static String relative(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inSeconds < 60) return 'الآن';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
    if (diff.inDays < 30) return 'قبل ${diff.inDays} يوم';
    return '${time.year}/${time.month}/${time.day}';
  }
}
