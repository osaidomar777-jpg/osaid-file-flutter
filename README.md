# Osaid File — آيفون

تطبيق Flutter للآيفون بنفس هوية **Osaid File**: خلفية `ProBackground` الداكنة،
بطاقات `GlassCard`، واجهة عربية RTL، ونقل ملفات من الكمبيوتر إلى الآيفون.

المعرّف: `com.osaidfile.bridge` — الاسم الظاهر: **Osaid File**.

## المزايا

- **محمّل روابط**: حتى 20 رابطاً في الدفعة، تحليل 3 روابط بالتزامن،
  عرض الجودة والحجم قبل التنزيل وأثناءه.
- **يوتيوب وساوند كلاود**: توسيع قوائم التشغيل والمجموعات إلى عناصرها.
- **جسر الكمبيوتر**: اتصال Wi-Fi ببرنامج Osaid File على ويندوز (yt-dlp)
  لتحليل وتنزيل أكثر من 1800 منصة، مع نقل الملف النهائي إلى الآيفون.
- **تنزيل مباشر** على الجهاز للروابط المباشرة وصفحات Open Graph.
- **شاشة تنزيلات** بفلاتر (الكل/قيد التنزيل/مكتملة/فاشلة) وبحث،
  وإعادة المحاولة والحذف والمشاركة والفتح، ومشغّل فيديو داخلي.
- **روابط فاشلة وحديثة** محفوظة لإعادة المحاولة.
- **تنزيل الكل** بأفضل جودة، وجودة مفضلة في الإعدادات.
- **استيراد إلى المعرض** وحفظ داخل مجلد Osaid File.
- **نقل الملفات**:
  - من الكمبيوتر: ضع الملفات في `Documents` الخاص بالتطبيق
    (تطبيق «الملفات» ← على iPhone ← Osaid File، أو عبر AFC من برنامج ويندوز).
  - إلى الكمبيوتر: مجلد `إلى الكمبيوتر` + إرسال نصوص.
- **إعدادات**: جسر الكمبيوتر والاكتشاف التلقائي، الجودة المفضلة،
  لصق تلقائي، استيراد تلقائي، وإبقاء الشاشة مضاءة.

## البناء

لا يحتاج macOS محلياً: يبني GitHub Actions نسخة **IPA غير موقّعة**.

1. ادفع إلى فرع `main`.
2. افتح تبويب **Actions** ← **Build Osaid File (unsigned IPA)**.
3. نزّل الأثر `OsaidFile-unsigned-ipa`.

التثبيت على الآيفون يتم عبر AltStore أو Sideloadly أو أي أداة توقيع
تملكها (التطبيق غير موقّع عمداً، ولا يطلب Apple ID).

### خطوات CI

1. `flutter create --platforms=ios` لتوليد مشروع Xcode.
2. نسخ `ios_bridge/Info.plist` و`ios_bridge/Podfile`.
3. ضبط `PRODUCT_BUNDLE_IDENTIFIER = com.osaidfile.bridge`.
4. `flutter test` ثم `flutter build ios --release --no-codesign`.
5. تجميع `Payload/Runner.app` في `OsaidFile-unsigned.ipa`.

## جسر الكمبيوتر

يعمل مع برنامج **Osaid File** على ويندوز على نفس شبكة Wi-Fi:

| المسار | الوظيفة |
| --- | --- |
| `GET /api/ping` | `OSAID_BRIDGE\|اسم الجهاز` |
| `POST /api/downloads/analyze` | تحليل الرابط (العنوان، المدة، الجودات والأحجام) |
| `POST /api/downloads/start` | بدء التنزيل (`url` + `quality`) |
| `GET /api/downloads/status?id=` | الحالة والتقدّم |
| `GET /api/downloads/file?id=` | الملف النهائي |

في الإعدادات: «اكتشاف تلقائي» أو أدخل `192.168.x.x` يدوياً.

## البنية

```
lib/
  core/          formatters, url_helper
  models/        media_models
  services/      extractor, pc_bridge, download_provider, storage,
                 settings, playlist_expander, usb_bridge
  screens/       main_navigation, home, downloads, settings,
                 media_bridge, text_bridge, video_player
  theme/         app_theme (ProBackground + GlassCard)
ios_bridge/      Info.plist + Podfile المستخدمة في CI
test/            اختبارات Dart
```

## الحدود

- لا يدعم المحتوى المدفوع المحمي بـ DRM (Netflix، Disney+، Prime Video،
  Spotify، Shahid…)، ولا يتجاوز قيود حقوق النشر.
- المنصات غير المباشرة تحتاج تشغيل برنامج Osaid File على الكمبيوتر.
- IPA غير موقّع: يلزم توقيع شخصي للتثبيت.
