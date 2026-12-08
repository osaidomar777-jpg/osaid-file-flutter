# Osaid Cloud — سيرفر استخراج سحابي لـ Osaid File

سيرفر خفيف بلغة Python 3.12 (مكتبة قياسية فقط + yt-dlp + ffmpeg) يطابق عقد
**جسر الكمبيوتر** في التطبيق حرفياً، فيعمل التطبيق بدونه كمبيوتر أبداً:
التطبيق يجرّب أولاً جسر الكمبيوتر (إن كان متصلاً)، ثم السحابة (إن كانت
مفعّلة)، ثم التحليل على الجهاز.

## خريطة الأكواد (code map)

نفس الأكواد التي يفهمها التطبيق (`PcBridgeService` / `ExtractorService`):

| الكود | المعنى | صيغة yt-dlp عند التنزيل |
|------:|-------|--------------------------|
| 0 | أفضل جودة (فيديو+صوت مدمج) | `bv*+ba/b` (أفضل فيديو + أفضل صوت، يدمجهما ffmpeg) |
| 1 | 2160p | `bv*[height<=2160]+ba/b[height<=2160]` |
| 2 | 1440p | `bv*[height<=1440]+ba/b[height<=1440]` |
| 3 | 1080p | `bv*[height<=1080]+ba/b[height<=1080]` |
| 4 | 720p | `bv*[height<=720]+ba/b[height<=720]` |
| 5 | 480p | `bv*[height<=480]+ba/b[height<=480]` |
| 8 | 360p | `bv*[height<=360]+ba/b[height<=360]` |
| 6 | MP3 (صوت فقط) | أفضل صوت ثم تحويله بـ ffmpeg إلى MP3 |
| 7 | M4A (صوت فقط) | أفضل صوت m4a مباشرة دون تحويل |

قواعد التحليل (`analyze`):

- الفيديو: أفضل صيغة **مدمجة** (فيديو+صوت) لكل ارتفاع، وإلا فيديو منفصل
  + أفضل صوت (حجمهما معاً هو حجم الجودة).
- الصوت: `audioBytes` = حجم أفضل صوت فقط؛ التطبيق يضيف خياري MP3 وM4A
  بنفسه من هذا الحجم.
- إن لم توجد جودة لذلك الارتفاع فلا تُرجع — لا جودات وهمية أبداً.

## نقاط النهاية (Endpoints)

| الطريقة | المسار | الطلب | الرد |
|---------|--------|-------|------|
| GET | `/health` | — | `{"status": "ok"}` (بلا مفتاح API) |
| GET | `/api/ping` | — | نص `OSAID_BRIDGE\|Osaid Cloud` |
| POST | `/api/downloads/analyze` | الجسم نص عادي: الرابط | `{"qualities":[{code,height,bytes,label,size}], "title","site","duration","maxQuality","audioBytes"}` أو `{"error": "..."}` |
| POST | `/api/downloads/start` | form: `url` + `quality` (كود) | `{"id": "<uuid>"}` فوراً، والتنزيل في الخلفية |
| GET | `/api/downloads/status?id=` | — | `{"id","status","progress","title","filename","size","error"}` حيث `status` ∈ `queued` / `downloading` / `completed` / `failed` / `cancelled` |
| GET | `/api/downloads/file?id=` | — | بث الملف النهائي مع `Content-Length` و `Content-Disposition` |

## التشغيل محلياً

```bash
cd server
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python3 server.py            # يستمع على 0.0.0.0:8765
```

اختبار سريع:

```bash
curl http://127.0.0.1:8765/api/ping
curl http://127.0.0.1:8765/health
curl -X POST --data "https://www.youtube.com/watch?v=dQw4w9WgXcQ" \
  http://127.0.0.1:8765/api/downloads/analyze
```

الاختبارات (دون شبكة):

```bash
python3 -m unittest test_server -v
```

## متغيرات البيئة

| المتغير | الافتراضي | المعنى |
|---------|----------|--------|
| `PORT` | `8765` | المنفذ |
| `HOST` | `0.0.0.0` | واجهة الاستماع |
| `OSAID_API_KEY` | (فارغ) | إن ضُبط، يُطلب في هيدر `X-Osaid-Key` في كل نقطة ما عدا `/health` |
| `DOWNLOADS_DIR` | `downloads/` | مجلد الملفات المنزّلة |
| `MAX_FILE_BYTES` | `2147483648` (2GB) | أكبر ملف يُنزَّل |
| `TASK_TIMEOUT_SECONDS` | `2700` (45 دقيقة) | مهلة المهمة |
| `ANALYZE_TIMEOUT_SECONDS` | `90` | مهلة تحليل الرابط |
| `MAX_CONCURRENT_DOWNLOADS` | `3` | تنزيلات متزامنة |
| `MAX_CONCURRENT_ANALYZES` | `4` | تحليلات متزامنة |
| `JOB_TTL_SECONDS` | `7200` (ساعتان) | عمر المهمة قبل تنظيف ملفها |
| `MAX_TOTAL_BYTES` | `10737418240` (10GB) | سقف حجم مجلد التنزيلات |
| `COBALT_API_URL` | (فارغ = معطّل) | رابط نسخة Cobalt الخاصة بك (مثل `https://cobalt.example.com`) — **لا تضع `api.cobalt.tools` أبداً** |
| `COBALT_API_KEY` | (فارغ) | مفتاح نسخة Cobalt إن كانت تتطلب مصادقة (`Authorization: Api-Key`) |
| `COBALT_TIMEOUT_SECONDS` | `60` | مهلة طلب Cobalt الواحد |
| `OSAID_TEST_SKIP_DNS_CHECK` | `0` | **اختبار محلي فقط**: `1` يتخطّى التحقق من DNS في `validate_url` (لبيئات بروكسي تجريبية يحوّل فيها DNS كل المضيفين إلى عناوين خاصة). **لا تستخدمه في الإنتاج أبداً.** |

## الأمان والحدود

- **مفتاح API اختياري** عبر `OSAID_API_KEY` (هيدر `X-Osaid-Key`).
- **حماية SSRF**: تُقبل روابط `http/https` فقط على المنفذين 80/443، وتُرفض
  عناوين IP الخاصة وloopback وlink-local وبيانات التعريف السحابية
  (مثل `169.254.169.254`)، ويُعاد التحقق من المضيف بعد كل إعادة توجيه
  (yt-dlp نفسه يتبع الروابط؛ يُتحقق من الرابط الأصلي قبل التشغيل).
- **حد المعدل**: 30 طلب تحليل/دقيقة لكل IP، و60 ping في الدقيقة، و10 بدء
  تنزيل في الدقيقة.
- **تنظيف تلقائي**: ملفات المهام الأقدم من `JOB_TTL_SECONDS` تُحذف،
  والمجلد يُقصّ عند `MAX_TOTAL_BYTES`.
- السيرفر **للمحتوى العام والمملوك للمستخدم فقط**. لا يدعم DRM
  (Netflix / Spotify / Shahid…) ولا يتجاوز قيود المنصات (روابط تتطلب
  تسجيل دخول، أو محتوى محمي بعمر/منطقة، قد تفشل — هذه حدود yt-dlp نفسه).
- yt-dlp يُحدَّث باستمرار لأن المنصات تغيّر صفحاتها؛ حدّثه دورياً
  (`pip install -U yt-dlp`) أو أعد بناء صورة Docker.

## Cobalt — بديل عند فشل yt-dlp

[Cobalt](https://github.com/imputnet/cobalt) مشروع مفتوح المصدر لاستخراج
الوسائط. سيرفرنا يستخدمه **كخدمة منفصلة عبر HTTP فقط** (POST إلى نسخته)،
ولا ينسخ كوده أو علامته داخل التطبيق:

- **الترتيب:** yt-dlp أولاً دائماً. في `analyze`، إن فشل yt-dlp أو لم يرجع
  أي جودة، يُجرَّب Cobalt (بأعلى جودة `videoQuality=max` للتحقق من دعم
  الرابط) ويُرجع خيار فيديو واحداً مبسطاً «أفضل جودة» (الكود 0) لأن
  API لا يكشف قائمة الجودات، مع `source=cobalt` في الرد. في `start`،
  المهمة التي حُلّلت عبر Cobalt تُنزَّل عبره مباشرة (تُتبع `redirect`
  أو تُنزَّل عبر `tunnel`)، وإن فشل yt-dlp أثناء التنزيل يُجرَّب Cobalt
  أيضاً؛ وإن فشل الاثنان يُرجع السيرفر خطأً واضحاً يجمع السببين.
- **معطّل افتراضياً:** `COBALT_API_URL` فارغ = لا يُستدعى Cobalt إطلاقاً.
  يعمل فقط عندما يضبط المستخدم رابط نسخته الخاصة المستضافة ذاتياً.
- **لا تستخدم `api.cobalt.tools` أبداً:** النسخة العامة محمية ضد البوتات،
  ويوتيوب فيها معطّل، وغير مخصصة لمشاريع أخرى دون إذن صريح (حسب توثيق
  Cobalt الرسمي `docs/api.md`).

### نشر نسخة Cobalt خاصة

**Docker** (صورة رسمية):

```bash
docker run -d --name cobalt -p 9000:9000 ghcr.io/imputnet/cobalt:latest
```

ثم رابط نسختك هو `http://<الخادم>:9000` (أو نطاقك إن وضعت خلفها HTTPS).

**Railway:** في Railway ← New Project ← Deploy from GitHub ← اختر ريبو
`imputnet/cobalt` (أو استخدم قالب Railway الجاهز لـ Cobalt)، ثم انسخ رابط
الخدمة. متغير `API_URL` في نسخة Cobalt نفسها هو الرابط العام الذي تعلن
عنه النسخة (يُستخدم في روابط الـ tunnel).

**متغيرات نسخة Cobalt نفسها** (في `docker run -e ...` أو Railway Variables):
`API_URL` (رابطها العام)، وإن أردت مفتاح مصادقة فانظر توثيق
`docs/run-an-instance.md` في ريبو Cobalt (ملف مفاتيح API).

### ضبط COBALT_API_URL في سيرفرنا

```bash
COBALT_API_URL=https://cobalt.example.com   # رابط نسختك الخاصة فقط
COBALT_API_KEY=مفتاحك_إن_وجد                  # اختياري
```

أو في Render: أضف المتغيرين في لوحة الخدمة ← Environment (موجودان
فارغين في `render.yaml`). بعد الضبط أعد تشغيل السيرفر؛ ستظهر سطر
«Cobalt: مفعّل» عند الإقلاع.

### حدود Cobalt

- المحتوى العام فقط، لا DRM، ولا يتجاوز قيود المنصات (روابط تتطلب تسجيل
  دخول أو محتوى خاص قد تفشل).
- جودات محدودة أحياناً: Cobalt يرجع ملفاً واحداً بأفضل جودة متاحة، دون
  قائمة جودات (1080p/720p/…) — المستخدم يختار «أفضل جودة» أو الصوت فقط.
- بعض الخدمات (مثل يوتيوب في النسخة العامة) معطّلة؛ في نسختك الخاصة
  يعتمد الدعم على إعدادات نسختك.
- `local-processing` غير مدعوم في سيرفرنا (نطلب `localProcessing=disabled`)؛
  وروابط `redirect` الخارجية تُفحص بـ `validate_url` قبل جلبها، أما
  `tunnel` فهو من نسختك الموثوقة نفسها.

### الترخيص

Cobalt مرخّص **AGPL-3.0**. نستخدمه كخدمة شبكية منفصلة عبر HTTP، ولا
نضمّن كوده أو نعدّل عليه داخل Osaid File؛ إن نشرت نسخة Cobalt الخاصة
بك فالتزم بشروط AGPL (منها إتاحة كود النسخة المعدّلة إن عدّلتها).

## النشر

### Render (الخطة المجانية) — الموصى به للبدء

1. ادفع هذا الريبو إلى GitHub (الملفات جاهزة: `render.yaml` في `server/`).
2. في [Render Dashboard](https://dashboard.render.com) ← **New +** ←
   **Blueprint** ← اختر الريبو. سيُنشئ خدمة `osaid-cloud` من `render.yaml`:
   خطة Free، أمر البناء `pip install -r server/requirements.txt`،
   وأمر التشغيل `python server/server.py`، وفحص الصحة على `/health`.
3. بعد النشر انسخ رابط الخدمة (مثل `https://osaid-cloud.onrender.com`).
4. في Render ← الخدمة ← **Environment** ← انسخ قيمة `OSAID_API_KEY`
   (تُولَّد تلقائياً) واحفظها في التطبيق.
5. **تنبيه الخطة المجانية**: الخدمة تنام بعد ~15 دقيقة بلا طلبات، وأول
   طلب بعد النوم يتأخر 30–60 ثانية. القرص مؤقت: الملفات تُحذف عند
   إعادة النشر، فاجلب الملف فور اكتمال التنزيل. أكبر ملف عملياً ~1GB
   (مضبوط في `render.yaml`).

### Railway

```bash
railway init
railway up
railway variables set OSAID_API_KEY=ضع_مفتاحاً_قوياً
```

ثم انسخ رابط الخدمة من لوحة Railway. (النشر من `Dockerfile` أو من
`requirements.txt` تلقائياً.)

### Fly.io

```bash
fly launch --no-deploy
fly secrets set OSAID_API_KEY=ضع_مفتاحاً_قوياً
fly deploy
fly open   # لنسخ الرابط
```

### VPS (Ubuntu + systemd)

```bash
sudo apt install python3 python3-venv ffmpeg
git clone <repo> && cd app/server
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
sudo tee /etc/systemd/system/osaid-cloud.service <<'EOF'
[Unit]
Description=Osaid Cloud extraction server
After=network.target
[Service]
WorkingDirectory=/opt/osaid-cloud
Environment=PORT=8765
Environment=OSAID_API_KEY=ضع_مفتاحاً_قوياً
ExecStart=/opt/osaid-cloud/.venv/bin/python server.py
Restart=always
[Install]
WantedBy=multi-user.target
EOF
sudo systemctl enable --now osaid-cloud
```

ضع خلفه Nginx/Caddy مع HTTPS إن أردت رابطاً عاماً آمناً.

## ضبط التطبيق

1. في Osaid File ← **الإعدادات** ← قسم **«السحابة — بدون كمبيوتر»**.
2. فعّل المفتاح، والصق رابط السيرفر (مثل `https://osaid-cloud.onrender.com`)،
   والصق مفتاح API إن كان للسيرفر مفتاح.
3. اضغط **«اختبار الاتصال»** — يجب أن تظهر «تم الاتصال بـ Osaid Cloud».

بعدها يعمل التطبيق بدون كمبيوتر: عند تحليل أي رابط يُجرَّب جسر الكمبيوتر
أولاً (إن كان متصلاً)، ثم السحابة، ثم التحليل على الجهاز.

## التكلفة المتوقعة

- **Render Free**: ‏0$ — كافٍ للاستخدام الشخصي، مع النوم عند الخمول
  والقرص المؤقت. الخطة المدفوعة (~7$/شهر) تلغي النوم وتزيد القرص.
- **Railway / Fly.io**: خطط مجانية محدودة (رصيد شهري)، ثم دفع حسب
  الاستهلاك (~5$/شهر للاستخدام الخفيف).
- **VPS**: ~4–6$/شهر لأصغر خادم، بلا نوم وبلا حدود قرص عملياً — الأفضل
  للاستخدام اليومي الثقيل.
