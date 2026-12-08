import 'dart:ui';
import 'package:flutter/material.dart';

/// نفس ألوان Osaid File المستخدمة في مشروع الكمبيوتر والآيفون.
class AppTheme {
  static const Color bgDark = Color(0xFF070B14);
  static const Color bgNavy = Color(0xFF0D1526);
  static const Color cardSurface = Color(0xFF131C31);
  static const Color accentCyan = Color(0xFF38BDF8);
  static const Color accentIndigo = Color(0xFF818CF8);
  static const Color accentEmerald = Color(0xFF34D399);
  static const Color accentAmber = Color(0xFFFBBF24);
  static const Color accentRose = Color(0xFFFB7185);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);

  // ألوان الثيم الفاتح — نفس واجهات Osaid File في لقطة المستخدم:
  // خلفية بيضاء/زرقاء باهتة، بطاقات بيضاء، أزرق #2563EB و #0EA5E9.
  static const Color lightBackgroundTop = Color(0xFFF8FAFF);
  static const Color lightBackgroundBottom = Color(0xFFDBEAFE);
  static const Color primaryBlue = Color(0xFF2563EB);
  static const Color lightBlue = Color(0xFF0EA5E9);
  static const Color lightTextPrimary = Color(0xFF0F172A);
  static const Color lightTextSecondary = Color(0xFF64748B);
  static const Color lightBorder = Color(0xFFE2E8F0);
  static const Color lightFieldFill = Color(0xFFF1F5F9);

  static bool isLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static Color textPrimaryOf(BuildContext context) =>
      isLight(context) ? lightTextPrimary : textPrimary;

  static Color textSecondaryOf(BuildContext context) =>
      isLight(context) ? lightTextSecondary : textSecondary;

  static Color cardOf(BuildContext context) =>
      isLight(context) ? Colors.white : cardSurface;

  static Color fieldFillOf(BuildContext context) => isLight(context)
      ? lightFieldFill
      : Colors.black.withOpacity(0.22);

  static Color chipFillOf(BuildContext context) => isLight(context)
      ? const Color(0xFFE2E8F0)
      : Colors.black.withOpacity(0.18);

  static Color navBarOf(BuildContext context) =>
      isLight(context) ? Colors.white : bgNavy;

  static Color borderOf(BuildContext context) => isLight(context)
      ? lightBorder
      : Colors.white.withOpacity(0.08);

  static LinearGradient get brandGradient => const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [accentIndigo, accentCyan],
      );

  static LinearGradient get actionGradient => const LinearGradient(
        begin: Alignment.centerRight,
        end: Alignment.centerLeft,
        colors: [accentCyan, Color(0xFF0EA5E9)],
      );

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: lightBackgroundTop,
      colorScheme: const ColorScheme.light(
        primary: primaryBlue,
        secondary: lightBlue,
        surface: Colors.white,
        onSurface: lightTextPrimary,
        error: Color(0xFFDC2626),
      ),
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: lightTextPrimary,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Color(0xFF0F172A),
        contentTextStyle: TextStyle(color: Colors.white),
      ),
    );
  }

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDark,
      colorScheme: const ColorScheme.dark(
        primary: accentCyan,
        secondary: accentIndigo,
        surface: cardSurface,
        error: accentRose,
      ),
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Color(0xFF1B2640),
        contentTextStyle: TextStyle(color: textPrimary),
      ),
    );
  }
}

/// خلفية Osaid File الاحترافية المتدرجة مع الإضاءة والشبكة الهندسية.
class ProBackground extends StatelessWidget {
  final Widget child;
  const ProBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Color(0xFF0A1124),
                Color(0xFF070B14),
                Color(0xFF0D162B),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _ProBackgroundPainter(),
              isComplex: true,
              willChange: false,
            ),
          ),
        ),
        Positioned(
          top: -120,
          right: -80,
          child: Container(
            width: 340,
            height: 340,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTheme.accentCyan.withOpacity(0.18),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -140,
          left: -90,
          child: Container(
            width: 380,
            height: 380,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTheme.accentIndigo.withOpacity(0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        SafeArea(child: child),
      ],
    );
  }
}

/// خلفية Osaid File الفاتحة: تدرج أبيض/أزرق باهت مع دوائر زرقاء شاحبة
/// في الأعلى والأسفل — كما في لقطات واجهات التطبيق.
class LightBackground extends StatelessWidget {
  final Widget child;
  const LightBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFFFFFFF),
                AppTheme.lightBackgroundTop,
                AppTheme.lightBackgroundBottom,
              ],
            ),
          ),
        ),
        Positioned(
          top: -110,
          left: -70,
          child: Container(
            width: 320,
            height: 320,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTheme.lightBlue.withOpacity(0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 140,
          right: -110,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTheme.primaryBlue.withOpacity(0.10),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -130,
          left: -80,
          child: Container(
            width: 340,
            height: 340,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  AppTheme.lightBlue.withOpacity(0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        SafeArea(child: child),
      ],
    );
  }
}

class _ProBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withOpacity(0.022)
      ..strokeWidth = 1;

    const step = 56.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = AppTheme.accentCyan.withOpacity(0.075);

    final center = Offset(size.width * 0.92, size.height * 0.06);
    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(center, 90.0 * i, arc);
    }

    final arc2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = AppTheme.accentIndigo.withOpacity(0.06);
    final center2 = Offset(size.width * 0.06, size.height * 0.94);
    for (int i = 1; i <= 3; i++) {
      canvas.drawCircle(center2, 110.0 * i, arc2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// بطاقة زجاجية احترافية (Glassmorphism Card) بنفس هوية Osaid File.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    // في الثيم الفاتح تصبح البطاقة بيضاء بظل خفيف؛ وفي الداكن تبقى
    // زجاجية كما كانت، دون أي تغيير على الثيم الداكن الحالي.
    final isLight = AppTheme.isLight(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: isLight
                ? Colors.white.withOpacity(0.94)
                : AppTheme.cardSurface.withOpacity(0.68),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: borderColor ??
                  (isLight
                      ? AppTheme.lightBorder
                      : Colors.white.withOpacity(0.08)),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: isLight
                    ? const Color(0xFF2563EB).withOpacity(0.08)
                    : Colors.black.withOpacity(0.25),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}
