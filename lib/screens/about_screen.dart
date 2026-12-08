import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// شاشة «عن التطبيق» كما في لقطة المستخدم: شعار Osaid File، الإصدار
/// 1.0.0، سياسة الخصوصية، المساعدة والدعم، وحقوق النشر.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('عن التطبيق')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: AppTheme.brandGradient,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(Icons.bolt_rounded,
                      color: Colors.white, size: 40),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Osaid File',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'إدارة ملفاتك .. بكل سهولة',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSecondaryOf(context),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'الإصدار 1.0.0',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'نبذة عن التطبيق',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'تطبيق مميز لإدارة ملفاتك وتنزيل الفيديوهات من الروابط بكل سهولة. '
                  'الصق الرابط، اختر فيديو أو صوت أو صورة والجودة، وحمّل — مع سجل '
                  'تنزيلات ومشغّل داخلي ونقل ملفات من الكمبيوتر إلى الآيفون.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.6,
                    color: AppTheme.textSecondaryOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _row(context, Icons.privacy_tip_rounded, 'سياسة الخصوصية',
              'لا يجمع التطبيق أي بيانات شخصية، ولا يرسل ملفاتك أو روابطك لأي خادم خارجي. التحليل يتم على جهازك أو عبر برنامج Osaid File على كمبيوترك أنت.'),
          _row(context, Icons.help_outline_rounded, 'المساعدة والدعم',
              'للمنصات المحمية (يوتيوب بجودة عالية، تيك توك، إنستغرام) شغّل برنامج Osaid File على الكمبيوتر على نفس شبكة Wi-Fi من الإعدادات ← جسر الكمبيوتر.'),
          _row(context, Icons.info_outline_rounded, 'معلومات التطبيق',
              'المعرّف: com.osaidfile.bridge · يتطلب iOS 13.0 أو أحدث · نزّل فقط ما تملك حق تنزيله، ولا يدعم المحتوى المحمي بـ DRM.'),
          const SizedBox(height: 16),
          Center(
            child: Text(
              '© 2026 Osaid File · جميع الحقوق محفوظة',
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _row(
      BuildContext context, IconData icon, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppTheme.primaryBlue, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.55,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
