#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Osaid File — خادم الاستخراج السحابي (yt-dlp bridge)
====================================================
خادم صغير بمكتبة Python القياسية فقط + yt-dlp و ffmpeg كبرنامجين
خارجيين. يطابق بروتوكول جسر الكمبيوتر (PcBridgeService) حرفياً حتى
يستخدمه تطبيق Osaid File دون أي تغيير في عقود API:

  GET  /health                    -> {"status": "ok"}
  GET  /api/ping                  -> نص "OSAID_BRIDGE|Osaid Cloud"
  POST /api/downloads/analyze     -> جسم نص عادي هو الرابط
  POST /api/downloads/start       -> جسم form: url + quality
  GET  /api/downloads/status?id=  -> {"id","status","progress",
                                      "title","filename","size","error"}
  GET  /api/downloads/file?id=    -> بث الملف النهائي

خريطة أكواد الجودة (نفس أكواد برنامج الكمبيوتر):
  0 = أفضل جودة (فيديو+صوت مدمج، bv*+ba/b)
  1 = 2160p   2 = 1440p   3 = 1080p   4 = 720p   5 = 480p   8 = 360p
  6 = صوت MP3 (يُحوَّل بـ ffmpeg من أفضل صوت)
  7 = صوت M4A (مباشرة من أفضل صوت)

ملاحظة مهمة عن analyze: قائمة `qualities` ترجع خيارات الفيديو فقط
(الأكواد 1/2/3/4/5/8)؛ التطبيق يضيف خياري الصوت (6 و 7) بنفسه من
`audioBytes`، تماماً كما يفعل مع برنامج الكمبيوتر. الكود 0 صالح
لـ start فقط في تحليل yt-dlp (يُستخدم كبديل عندما لا توجد جودات)،
ولا يظهر في قائمة analyze من yt-dlp حتى لا يرتّب التطبيق خياراً
بارتفاع 0 بين الفيديوهات؛ أما تحليل Cobalt فيرجع خياراً واحداً
بالكود 0 «أفضل جودة» لأن Cobalt لا يكشف قائمة الجودات أصلاً.

الأمان: مفتاح API اختياري (OSAID_API_KEY + هيدر X-Osaid-Key)،
والتحقق من الرابط يرفض http/https فقط، ويرفض أي مضيف يحلّ إلى
عنوان IP خاص أو loopback أو link-local أو metadata سحابية (حماية
SSRF على فكرة NimbleClip: كل قفزة إعادة توجيه تُعاد فحصها — وهنا
يُفحص الرابط الأصلي قبل تمريره إلى yt-dlp)، وحد أقصى لحجم الملف
ومدة المهمة، وحد لمعدل الطلبات، وتنظيف الملفات القديمة.

الاستخدام: للمحتوى العام والمملوك للمستخدم فقط. لا يدعم DRM
(Netflix/Spotify/Shahid…) ولا يتجاوز قيود المنصات.

Cobalt (بديل عند فشل yt-dlp): إن فشل yt-dlp في التحليل أو لم يرجع
أي جودة، يُجرَّب Cobalt — مشروع مفتوح المصدر (imputnet/cobalt،
AGPL-3.0) يُستخدم كخدمة منفصلة عبر HTTP فقط، دون نسخ كوده. يعمل
فقط عندما يضبط المستخدم رابط نسخته الخاصة المستضافة ذاتياً في
COBALT_API_URL؛ لا يُستخدم api.cobalt.tools أبداً (محمي ضد البوتات
ويوتيوب فيه معطّل وغير مخصص لمشاريع أخرى دون إذن). يرجع Cobalt
جودة واحدة مبسطة «أفضل جودة» (الكود 0) لأن API لا يكشف قائمة
الجودات، ويُعلَّم التحليل بـ source=cobalt.
"""

import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

# ---------------------------------------------------------------------------
# الإعدادات (متغيرات بيئة)
# ---------------------------------------------------------------------------

HOST = os.environ.get("HOST", "0.0.0.0")
PORT = int(os.environ.get("PORT", "8765"))
API_KEY = os.environ.get("OSAID_API_KEY", "").strip()
DOWNLOADS_DIR = Path(os.environ.get("DOWNLOADS_DIR", Path(__file__).parent / "downloads"))
MAX_FILE_BYTES = int(os.environ.get("MAX_FILE_BYTES", str(2 * 1024 * 1024 * 1024)))
TASK_TIMEOUT_SECONDS = int(os.environ.get("TASK_TIMEOUT_SECONDS", str(45 * 60)))
ANALYZE_TIMEOUT_SECONDS = int(os.environ.get("ANALYZE_TIMEOUT_SECONDS", "90"))
MAX_CONCURRENT_DOWNLOADS = int(os.environ.get("MAX_CONCURRENT_DOWNLOADS", "3"))
MAX_CONCURRENT_ANALYZES = int(os.environ.get("MAX_CONCURRENT_ANALYZES", "4"))
JOB_TTL_SECONDS = int(os.environ.get("JOB_TTL_SECONDS", str(2 * 3600)))
MAX_TOTAL_BYTES = int(os.environ.get("MAX_TOTAL_BYTES", str(10 * 1024 * 1024 * 1024)))
# Cobalt (بديل عند فشل yt-dlp) — فارغ افتراضياً = معطّل. لا تضبط هنا
# api.cobalt.tools أبداً؛ ضع رابط نسختك الخاصة المستضافة ذاتياً فقط.
COBALT_API_URL = os.environ.get("COBALT_API_URL", "").strip().rstrip("/")
COBALT_API_KEY = os.environ.get("COBALT_API_KEY", "").strip()
COBALT_TIMEOUT_SECONDS = int(os.environ.get("COBALT_TIMEOUT_SECONDS", "60"))
CLEANUP_INTERVAL_SECONDS = 600
# حد معدل الطلبات لكل IP في نافذة 60 ثانية، حسب المجموعة.
RATE_LIMITS = {
    "analyze": 10,
    "start": 20,
    "ping": 60,
    "status": 600,
    "file": 600,
}
RATE_WINDOW_SECONDS = 60

# ---------------------------------------------------------------------------
# خريطة أكواد الجودة ↔ صيغ yt-dlp
# ---------------------------------------------------------------------------

VIDEO_HEIGHTS = {1: 2160, 2: 1440, 3: 1080, 4: 720, 5: 480, 8: 360}
CODE_LABELS = {
    0: "أفضل جودة",
    1: "2160p",
    2: "1440p",
    3: "1080p",
    4: "720p",
    5: "480p",
    6: "صوت · MP3",
    7: "صوت · M4A",
    8: "360p",
}


def format_spec_for_code(code):
    """صيغة yt-dlp (-f) المقابلة لكود الجودة. ترجع None لكود غير معروف."""
    if code == 0:
        return "bv*+ba/b"
    if code in VIDEO_HEIGHTS:
        height = VIDEO_HEIGHTS[code]
        return "bv*[height<=%d]+ba/b[height<=%d]" % (height, height)
    if code in (6, 7):
        return "ba/b"
    return None


def is_audio_code(code):
    return code in (6, 7)


def audio_format_for_code(code):
    """صيغة الصوت لـ --extract-audio، أو None إن لم يكن كود صوت."""
    return {6: "mp3", 7: "m4a"}.get(code)


# ---------------------------------------------------------------------------
# أدوات صغيرة
# ---------------------------------------------------------------------------

def format_duration(seconds):
    """ثوانٍ -> mm:ss أو h:mm:ss (نفس تنسيق جسر الكمبيوتر)."""
    if seconds is None:
        return ""
    try:
        total = int(seconds)
    except (TypeError, ValueError):
        return ""
    if total < 0:
        total = 0
    hours, rem = divmod(total, 3600)
    minutes, secs = divmod(rem, 60)
    if hours:
        return "%d:%02d:%02d" % (hours, minutes, secs)
    return "%d:%02d" % (minutes, secs)


def format_bytes(num):
    """بايتات -> نص بشري (يُرسل في حقل size لكل جودة)."""
    if not num:
        return None
    num = float(num)
    for unit in ("B", "KB", "MB", "GB"):
        if num < 1024 or unit == "GB":
            if unit == "B":
                return "%d B" % num
            return "%.1f %s" % (num, unit)
        num /= 1024
    return None


def parse_size_to_bytes(text):
    """يحول '12.34MiB'/'1.2GiB'/'512KiB' إلى بايتات (لقراءة تقدّم yt-dlp)."""
    if not text:
        return None
    match = re.match(r"^\s*([\d.]+)\s*([KMGT]?i?B)\s*$", text.strip(), re.IGNORECASE)
    if not match:
        return None
    value = float(match.group(1))
    unit = match.group(2).upper().replace("IB", "")
    factor = {"B": 1, "K": 1024, "M": 1024 ** 2, "G": 1024 ** 3, "T": 1024 ** 4}.get(unit)
    if factor is None:
        return None
    return int(value * factor)


def sanitize_filename(name):
    """ينظّف عنواناً ليصلح اسم ملف: بلا مسارات ولا محارف تحكم."""
    if not name:
        return "media"
    cleaned = re.sub(r'[\\/:*?"<>|\x00-\x1f]', "_", name)
    cleaned = re.sub(r"\s+", " ", cleaned).strip().strip(".")
    if not cleaned:
        return "media"
    return cleaned[:120]


def safe_file_name(platform, short_id, title, ext):
    """اسم ملف آمن: منصة_معرف_عنوان.امتداد (مثل فكرة NimbleClip)."""
    platform = re.sub(r"[^a-z0-9]+", "", (platform or "media").lower()) or "media"
    title = sanitize_filename(title or "media")
    name = "%s_%s_%s.%s" % (platform, short_id, title, ext or "mp4")
    # حد أقصى عملي لاسم الملف الكامل.
    if len(name.encode("utf-8")) > 180:
        keep = 180 - len(("%s_%s_." % (platform, short_id)).encode("utf-8")) - len(ext.encode("utf-8"))
        title = title.encode("utf-8")[:max(keep, 1)].decode("utf-8", "ignore")
        name = "%s_%s_%s.%s" % (platform, short_id, title, ext or "mp4")
    return name


_KNOWN_HOSTS = {
    "youtube.com": "youtube", "youtu.be": "youtube",
    "youtube-nocookie.com": "youtube", "tiktok.com": "tiktok",
    "instagram.com": "instagram", "facebook.com": "facebook",
    "fb.watch": "facebook", "twitter.com": "x", "x.com": "x",
    "threads.net": "threads", "soundcloud.com": "soundcloud",
    "vimeo.com": "vimeo", "dailymotion.com": "dailymotion",
    "twitch.tv": "twitch", "reddit.com": "reddit",
    "pinterest.com": "pinterest", "pin.it": "pinterest",
}


def platform_from_url(url):
    """اسم منصة قصير من المضيف (youtube/tiktok/instagram/...)."""
    try:
        host = urllib.parse.urlparse(url).hostname or ""
    except ValueError:
        return "media"
    host = host.lower().removeprefix("www.")
    for domain, name in _KNOWN_HOSTS.items():
        if host == domain or host.endswith("." + domain):
            return name
    return re.sub(r"[^a-z0-9]+", "", host.split(".")[0]) or "media"


# ---------------------------------------------------------------------------
# حماية SSRF: رفض العناوين الخاصة/المحلية/الميتاداتا
# ---------------------------------------------------------------------------

BLOCKED_NETWORKS = [
    "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8",
    "169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24", "192.0.2.0/24",
    "192.168.0.0/16", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24",
    "224.0.0.0/4", "240.0.0.0/4", "255.255.255.255/32",
    "::/128", "::1/128", "64:ff9b::/96", "100::/64", "2001::/32",
    "2001:db8::/32", "fc00::/7", "fe80::/10", "ff00::/8",
]

try:
    import ipaddress
    _BLOCKED = [ipaddress.ip_network(n) for n in BLOCKED_NETWORKS]

    def _ip_is_blocked(ip_text):
        try:
            ip = ipaddress.ip_address(ip_text)
        except ValueError:
            return True
        if ip.is_private or ip.is_loopback or ip.is_link_local or \
                ip.is_multicast or ip.is_reserved or ip.is_unspecified:
            return True
        return any(ip in net for net in _BLOCKED)
except ImportError:  # pragma: no cover - ipaddress جزء من المكتبة القياسية
    def _ip_is_blocked(ip_text):
        return True


def validate_url(raw_url):
    """يفحص الرابط قبل تمريره إلى yt-dlp.
    يرجع (url_صحيح, رسالة_خطأ_أو_None). لا يتبع إعادة التوجيه هنا؛
    yt-dlp نفسه لا يُستخدم كوكيل عام، والرابط الأصلي هو ما يُفحص."""
    if not raw_url or not raw_url.strip():
        return None, "الرابط فارغ."
    url = raw_url.strip()
    try:
        parsed = urllib.parse.urlparse(url)
    except ValueError:
        return None, "الرابط غير صالح."
    if parsed.scheme not in ("http", "https"):
        return None, "الرابط يجب أن يبدأ بـ http أو https."
    if parsed.username or parsed.password:
        return None, "الرابط يحتوي بيانات اعتماد — مرفوض."
    host = (parsed.hostname or "").lower()
    if not host:
        return None, "الرابط بلا مضيف."
    if host in ("localhost", "metadata", "metadata.google.internal"):
        return None, "المضيف محلي — مرفوض."
    port = parsed.port
    if port is None:
        port = 443 if parsed.scheme == "https" else 80
    if port not in (80, 443):
        return None, "المنفذ غير مسموح (80 أو 443 فقط)."
    # مضيف IP حرفي: يُفحص مباشرة دون DNS.
    try:
        ipaddress.ip_address(host)
        is_literal_ip = True
    except ValueError:
        is_literal_ip = False
    if is_literal_ip:
        if _ip_is_blocked(host):
            return None, "العنوان %s محظور." % host
        return url, None
    # اسم نطاق: كل عناوينه المحلولة يجب أن تكون عامة.
    # (اختبار محلي فقط: في بيئات بروكسي تجريبية يحوّل DNS كل
    # المضيفين إلى نطاق 198.18/15 الخاص؛ عندها يمكن ضبط
    # OSAID_TEST_SKIP_DNS_CHECK=1 لتخطّي هذه الخطوة وحدها —
    # لا تستخدمه في الإنتاج أبداً.)
    if os.environ.get("OSAID_TEST_SKIP_DNS_CHECK") != "1":
        try:
            infos = socket.getaddrinfo(host, None, proto=socket.IPPROTO_TCP)
        except socket.gaierror:
            return None, "تعذّر حل اسم المضيف: %s" % host
        addresses = {info[4][0] for info in infos}
        if not addresses:
            return None, "تعذّر حل اسم المضيف: %s" % host
        for address in addresses:
            if _ip_is_blocked(address):
                return None, "المضيف %s يحلّ إلى عنوان محظور." % host
    return url, None


# ---------------------------------------------------------------------------
# حد معدل الطلبات (لكل IP، نافذة منزلقة 60 ثانية)
# ---------------------------------------------------------------------------

_RATE_BUCKETS = {}
_RATE_LOCK = threading.Lock()


def rate_limit_ok(client_ip, group):
    """صحيح إذا كان الطلب ضمن الحد لمجموعته، وإلا False (429)."""
    limit = RATE_LIMITS.get(group, 60)
    now = time.time()
    with _RATE_LOCK:
        bucket = _RATE_BUCKETS.setdefault((client_ip, group), [])
        bucket[:] = [t for t in bucket if now - t < RATE_WINDOW_SECONDS]
        if len(bucket) >= limit:
            return False
        bucket.append(now)
        return True


def rate_limit_reset_for_tests():
    with _RATE_LOCK:
        _RATE_BUCKETS.clear()


# ---------------------------------------------------------------------------
# تحويل JSON من yt-dlp إلى عقد PcAnalysis
# ---------------------------------------------------------------------------

def _format_filesize(fmt):
    size = fmt.get("filesize")
    if isinstance(size, (int, float)) and size > 0:
        return int(size)
    approx = fmt.get("filesize_approx")
    if isinstance(approx, (int, float)) and approx > 0:
        return int(approx)
    return 0


def _best_audio_size(formats):
    """حجم أفضل صوت فقط (لفقرة audioBytes)."""
    best = 0
    for fmt in formats:
        if fmt.get("vcodec") in (None, "none") and fmt.get("acodec") not in (None, "none"):
            size = _format_filesize(fmt)
            if size > best:
                best = size
    return best


def pick_entry(info):
    """إن كان JSON قائمة تشغيل، خذ أول عنصر فيديو فعلي."""
    if not isinstance(info, dict):
        return None
    entries = info.get("entries")
    if isinstance(entries, list):
        for entry in entries:
            if isinstance(entry, dict) and entry.get("formats"):
                return entry
        for entry in entries:
            if isinstance(entry, dict):
                return entry
    return info


def build_analysis(info, url):
    """يحوّل JSON الناتج من `yt-dlp -J` إلى قاموس PcAnalysis.

    qualities: خيارات فيديو فقط (أكواد 1/2/3/4/5/8). لكل ارتفاع
    يُقبل أفضل صيغة مدمجة بذلك الارتفاع، أو فيديو منفصل بذلك الارتفاع
    (يُدمج مع الصوت بـ ffmpeg عند التنزيل). إن لم توجد صيغة لارتفاع
    ما فلا يُرجع ذلك الارتفاع إطلاقاً.
    """
    info = pick_entry(info) or {}
    formats = info.get("formats") or []
    if not isinstance(formats, list):
        formats = []

    title = (info.get("title") or "").strip()
    extractor = (info.get("extractor_key") or "").strip()
    if extractor.lower() == "generic" or not extractor:
        site = platform_from_url(url)
    else:
        site = extractor

    audio_bytes = _best_audio_size(formats)

    qualities = []
    for code, height in sorted(VIDEO_HEIGHTS.items(), key=lambda kv: -kv[1]):
        merged = None
        video_only = None
        for fmt in formats:
            if fmt.get("vcodec") in (None, "none"):
                continue
            if fmt.get("height") != height:
                continue
            if fmt.get("acodec") not in (None, "none"):
                size = _format_filesize(fmt)
                if merged is None or size > merged[1]:
                    merged = (fmt, size)
            else:
                size = _format_filesize(fmt)
                if video_only is None or size > video_only[1]:
                    video_only = (fmt, size)
        if merged is not None:
            size = merged[1]
        elif video_only is not None:
            size = video_only[1] + audio_bytes
        else:
            continue
        qualities.append({
            "code": code,
            "height": height,
            "bytes": int(size),
            "label": "%dp" % height,
            "size": format_bytes(size),
        })

    max_height = max((q["height"] for q in qualities), default=0)
    return {
        "title": title,
        "site": site,
        "duration": format_duration(info.get("duration")),
        "maxQuality": ("%dp" % max_height) if max_height else "",
        "audioBytes": int(audio_bytes),
        "qualities": qualities,
    }


def _yt_dlp_error_text(stderr, returncode):
    """يستخرج سطر الخطأ الأخير المفيد من stderr الخاص بـ yt-dlp."""
    lines = [line.strip() for line in (stderr or "").splitlines() if line.strip()]
    for line in reversed(lines):
        if line.startswith("ERROR:"):
            text = line[len("ERROR:"):].strip()
            return text[:300] if text else "فشل yt-dlp (رمز %s)." % returncode
    if lines:
        return lines[-1][:300]
    return "فشل yt-dlp (رمز %s)." % returncode


def analyze_with_ytdlp(url):
    """يشغّل `yt-dlp -J` ويحوّل الناتج إلى PcAnalysis.
    يرجع (analysis_dict, None) أو (None, رسالة_خطأ)."""
    ytdlp = shutil.which("yt-dlp")
    if not ytdlp:
        return None, "yt-dlp غير مثبّت على السيرفر."
    try:
        proc = subprocess.run(
            [ytdlp, "-J", "--no-playlist", "--no-warnings", url],
            capture_output=True, text=True, timeout=ANALYZE_TIMEOUT_SECONDS,
        )
    except subprocess.TimeoutExpired:
        return None, "انتهت مهلة تحليل الرابط (90 ثانية)."
    except OSError as exc:
        return None, "تعذّر تشغيل yt-dlp: %s" % exc
    if proc.returncode != 0 or not proc.stdout.strip():
        return None, _yt_dlp_error_text(proc.stderr, proc.returncode)
    try:
        info = json.loads(proc.stdout)
    except json.JSONDecodeError:
        return None, "رد غير مفهوم من yt-dlp."
    analysis = build_analysis(info, url)
    return analysis, None


# ---------------------------------------------------------------------------
# Cobalt — بديل عند فشل yt-dlp (imputnet/cobalt، AGPL-3.0)
# ---------------------------------------------------------------------------
# يُستخدم كخدمة منفصلة عبر HTTP فقط (POST /) حسب docs/api.md الرسمية؛
# لا ننسخ كوده ولا علامته. يعمل فقط عندما يضبط المستخدم رابط نسخته
# الخاصة المستضافة ذاتياً في COBALT_API_URL — لا يُستخدم
# api.cobalt.tools أبداً (محمي ضد البوتات، ويوتيوب فيه معطّل، وغير
# مخصص لمشاريع أخرى دون إذن).

class CobaltError(Exception):
    """خطأ من نسخة Cobalt (أو من الاتصال بها)."""


def _cobalt_error_text(data):
    """رسالة مختصرة من رد خطأ Cobalt (بنية error.code حسب docs/api.md)."""
    err = data.get("error") or {}
    code = (err.get("code") or "").strip()
    if code.endswith("api-key.missing"):
        return "مفتاح Cobalt مفقود — اضبط COBALT_API_KEY."
    if code.endswith("api-key.invalid"):
        return "مفتاح Cobalt غير صحيح."
    if code.endswith("rate_limit"):
        return "تجاوزت حد طلبات Cobalt — أعد المحاولة لاحقاً."
    if code:
        return "Cobalt: %s" % code
    return "رفض Cobalt الطلب."


def cobalt_request(url, video_quality="max", download_mode="auto",
                   audio_format="mp3"):
    """POST إلى نسخة Cobalt الخاصة (POST /) حسب docs/api.md الرسمية.

    الهيدرات المطلوبة: Accept و Content-Type = application/json،
    و Authorization: Api-Key <key> إن ضُبط مفتاح. يرجع قاموس الرد
    كما هو، أو يرمي CobaltError. لا يُستدعى إطلاقاً عندما يكون
    COBALT_API_URL فارغاً.
    """
    if not COBALT_API_URL:
        raise CobaltError("Cobalt غير مفعّل — اضبط COBALT_API_URL.")
    body = {
        "url": url,
        "videoQuality": video_quality,
        "downloadMode": download_mode,
        "audioFormat": audio_format,
        "filenameStyle": "basic",
        "localProcessing": "disabled",
    }
    headers = {
        "Accept": "application/json",
        "Content-Type": "application/json",
    }
    if COBALT_API_KEY:
        headers["Authorization"] = "Api-Key %s" % COBALT_API_KEY
    req = urllib.request.Request(
        COBALT_API_URL + "/", data=json.dumps(body).encode("utf-8"),
        headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=COBALT_TIMEOUT_SECONDS) as resp:
            payload = resp.read()
    except urllib.error.HTTPError as exc:
        try:
            data = json.loads(exc.read().decode("utf-8", "replace"))
            message = _cobalt_error_text(data)
        except (json.JSONDecodeError, ValueError):
            message = "Cobalt رد برمز HTTP %s." % exc.code
        raise CobaltError(message)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        raise CobaltError("تعذّر الاتصال بنسخة Cobalt: %s" % exc)
    try:
        data = json.loads(payload.decode("utf-8", "replace"))
    except json.JSONDecodeError:
        raise CobaltError("رد غير مفهوم من Cobalt.")
    if not isinstance(data, dict) or "status" not in data:
        raise CobaltError("رد غير مفهوم من Cobalt.")
    if data.get("status") == "error":
        raise CobaltError(_cobalt_error_text(data))
    return data


def analyze_with_cobalt(url):
    """يفحص دعم Cobalt للرابط بأعلى جودة (videoQuality=max).

    Cobalt لا يكشف قائمة جودات، فيرجع خيار فيديو واحداً مبسطاً
    (الكود 0 «أفضل جودة»، ارتفاع 0 لأنه غير معروف)؛ التطبيق يضيف
    خياري الصوت (6 و 7) بنفسه. يرجع (analysis_dict, None) أو
    (None, رسالة_خطأ).
    """
    try:
        data = cobalt_request(url, video_quality="max", download_mode="auto")
    except CobaltError as exc:
        return None, str(exc)
    status = data.get("status")
    title = ""
    if status in ("tunnel", "redirect"):
        filename = (data.get("filename") or "").strip()
        if filename:
            title = Path(filename).stem
    elif status == "picker":
        items = data.get("picker") or []
        if not items and not data.get("audio"):
            return None, "Cobalt لم يرجع أي وسائط لهذا الرابط."
    elif status == "local-processing":
        return None, "Cobalt طلب معالجة محلية (غير مدعومة)."
    else:
        return None, "رد غير معروف من Cobalt: %s" % status
    _remember_cobalt_url(url)
    return {
        "title": title,
        "site": platform_from_url(url),
        "duration": "",
        "maxQuality": "أفضل جودة",
        "audioBytes": 0,
        "qualities": [{
            "code": 0, "height": 0, "bytes": 0,
            "label": "أفضل جودة", "size": None,
        }],
        "source": "cobalt",
    }, None


# روابط حُلّلت عبر Cobalt حديثاً: تُنزَّل عبر Cobalt مباشرة في start
# دون تجربة yt-dlp أولاً. أفضل جهد فقط (تُنسى عند إعادة التشغيل)؛
# فشل yt-dlp في start يجرّب Cobalt أيضاً حتى دون هذا السجل.
_COBALT_URLS = {}
_COBALT_URLS_LOCK = threading.Lock()


def _remember_cobalt_url(url):
    with _COBALT_URLS_LOCK:
        _COBALT_URLS[url] = time.time()


def _is_cobalt_url(url):
    with _COBALT_URLS_LOCK:
        at = _COBALT_URLS.get(url)
        if at is None:
            return False
        if time.time() - at > JOB_TTL_SECONDS:
            del _COBALT_URLS[url]
            return False
        return True


def _cobalt_expected_ext(job):
    if job.code == 6:
        return "mp3"
    if job.code == 7:
        return "m4a"
    return "mp4"


def _cobalt_download_file(download_url, job, deadline):
    """ينزّل رابطاً (tunnel أو redirect) إلى ملف مؤقت مع تقدّم وحدود.
    يرجع (المسار_المؤقت, حجم_الملف). يرمي CobaltError عند الفشل."""
    req = urllib.request.Request(
        download_url, headers={"User-Agent": "OsaidFile/1.0"})
    try:
        resp = urllib.request.urlopen(req, timeout=60)
    except urllib.error.HTTPError as exc:
        raise CobaltError("تعذّر جلب الملف من Cobalt (HTTP %s)." % exc.code)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        raise CobaltError("تعذّر جلب الملف من Cobalt: %s" % exc)
    with resp:
        try:
            total = int(resp.headers.get("Content-Length") or 0)
        except ValueError:
            total = 0
        if total > MAX_FILE_BYTES:
            raise CobaltError("الملف أكبر من الحد المسموح (%s)."
                              % format_bytes(MAX_FILE_BYTES))
        tmp = DOWNLOADS_DIR / (job.id + ".cobalt.part")
        downloaded = 0
        try:
            with tmp.open("wb") as out:
                while True:
                    if time.time() > deadline:
                        raise CobaltError("انتهت مهلة التنزيل (45 دقيقة).")
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    out.write(chunk)
                    downloaded += len(chunk)
                    job.downloaded_bytes = downloaded
                    if downloaded > MAX_FILE_BYTES:
                        raise CobaltError("الملف أكبر من الحد المسموح (%s)."
                                          % format_bytes(MAX_FILE_BYTES))
                    if total:
                        job.progress = max(0, min(99, int(100 * downloaded / total)))
                        job.size = total
        except CobaltError:
            try:
                tmp.unlink()
            except OSError:
                pass
            raise
        except OSError as exc:
            try:
                tmp.unlink()
            except OSError:
                pass
            raise CobaltError("تعذّر كتابة الملف: %s" % exc)
    if downloaded <= 0:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise CobaltError("الملف المنزَّل من Cobalt فارغ.")
    return tmp, downloaded


def _cobalt_normalize_file(tmp_path, job):
    """يضمن أن امتداد الملف يطابق ما يتوقعه التطبيق (mp4/mp3/m4a):
    يعيد الملف كما هو إن طابق، وإلا يحوّله بـ ffmpeg (نسخ للفيديو،
    وإعادة ترميز للصوت). بلا ffmpeg يُحتفظ بالملف كما هو."""
    expected = _cobalt_expected_ext(job)
    ext = tmp_path.suffix.lstrip(".").lower()
    if ext == expected:
        return tmp_path
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return tmp_path
    out_path = tmp_path.with_suffix("." + expected)
    if job.code in (6, 7):
        cmd = [ffmpeg, "-y", "-i", str(tmp_path), "-vn",
               "-c:a", "libmp3lame" if expected == "mp3" else "aac",
               "-b:a", "192k", str(out_path)]
    else:
        cmd = [ffmpeg, "-y", "-i", str(tmp_path), "-c", "copy", str(out_path)]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired):
        return tmp_path
    if proc.returncode != 0 or not out_path.is_file() \
            or out_path.stat().st_size <= 0:
        try:
            out_path.unlink()
        except OSError:
            pass
        return tmp_path
    try:
        tmp_path.unlink()
    except OSError:
        pass
    return out_path


def _download_via_cobalt(job):
    """ينزّل مهمة عبر نسخة Cobalt الخاصة. يرمي CobaltError عند الفشل،
    وعند النجاح يملأ حقول المهمة (file_path/filename/size/title/
    progress/status). روابط tunnel من نفس نسخة Cobalt الموثوقة،
    أما روابط redirect الخارجية فتُفحص بـ validate_url قبل جلبها."""
    job.status = "downloading"
    job.source = "cobalt"
    deadline = time.time() + TASK_TIMEOUT_SECONDS
    DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
    if is_audio_code(job.code):
        # الكود 6: MP3 مباشرة. الكود 7: best (غالباً m4a من يوتيوب)،
        # ويُحوَّل إلى m4a بـ ffmpeg إن لزم.
        fmt = "mp3" if job.code == 6 else "best"
        data = cobalt_request(job.url, download_mode="audio", audio_format=fmt)
    else:
        quality = VIDEO_HEIGHTS.get(job.code)
        data = cobalt_request(
            job.url, video_quality=str(quality) if quality else "max",
            download_mode="auto")
    status = data.get("status")
    filename = ""
    if status in ("tunnel", "redirect"):
        download_url = data.get("url") or ""
        filename = (data.get("filename") or "").strip()
        if status == "redirect":
            clean, error = validate_url(download_url)
            if error:
                raise CobaltError("رابط التنزيل من Cobalt مرفوض: %s" % error)
            download_url = clean
    elif status == "picker":
        items = data.get("picker") or []
        video_items = [i for i in items if isinstance(i, dict)
                       and i.get("type") in ("video", "gif")]
        if is_audio_code(job.code) and data.get("audio"):
            download_url = data["audio"]
        elif video_items:
            download_url = video_items[0].get("url") or ""
        elif items and isinstance(items[0], dict):
            download_url = items[0].get("url") or ""
        else:
            raise CobaltError("Cobalt لم يرجع أي وسائط لهذا الرابط.")
        if not download_url:
            raise CobaltError("Cobalt لم يرجع أي وسائط لهذا الرابط.")
        clean, error = validate_url(download_url)
        if error:
            raise CobaltError("رابط التنزيل من Cobalt مرفوض: %s" % error)
        download_url = clean
    elif status == "local-processing":
        raise CobaltError("Cobalt طلب معالجة محلية (غير مدعومة).")
    else:
        raise CobaltError("رد غير معروف من Cobalt: %s" % status)
    if not download_url:
        raise CobaltError("Cobalt لم يرجع رابط تنزيل.")
    if filename:
        job.title = Path(filename).stem
    tmp_path, _size = _cobalt_download_file(download_url, job, deadline)
    ext = ""
    if filename:
        ext = Path(filename).suffix.lstrip(".").lower()
    if not ext:
        tail = urllib.parse.urlparse(download_url).path.rsplit("/", 1)[-1]
        if "." in tail:
            ext = tail.rsplit(".", 1)[-1].lower()
    if not ext:
        ext = _cobalt_expected_ext(job)
    ext = re.sub(r"[^a-z0-9]+", "", ext) or _cobalt_expected_ext(job)
    with_ext = tmp_path.with_suffix("." + ext)
    if with_ext != tmp_path:
        try:
            tmp_path.replace(with_ext)
            tmp_path = with_ext
        except OSError:
            pass
    final_tmp = _cobalt_normalize_file(tmp_path, job)
    ext = final_tmp.suffix.lstrip(".").lower() or _cobalt_expected_ext(job)
    title = job.title or (Path(filename).stem if filename else "media")
    final_name = safe_file_name(platform_from_url(job.url), job.id[:8],
                                title, ext)
    final_path = DOWNLOADS_DIR / final_name
    try:
        final_tmp.replace(final_path)
    except OSError:
        final_path = final_tmp
        final_name = final_tmp.name
    job.file_path = final_path
    job.filename = final_name
    job.size = final_path.stat().st_size
    if filename:
        job.title = Path(filename).stem
    job.progress = 100
    job.status = "completed"


def _try_cobalt_fallback(job, ytdlp_error):
    """بعد فشل yt-dlp، يحاول التنزيل عبر Cobalt (إن كان مفعّلاً).
    يرجع True إن نجح التنزيل عبر Cobalt؛ عند الفشل يضبط المهمة
    فاشلة برسالة تجمع الخطأين."""
    if not COBALT_API_URL:
        return False
    try:
        _download_via_cobalt(job)
    except CobaltError as exc:
        job.status = "failed"
        job.error = "فشل yt-dlp (%s) وCobalt (%s)." % (ytdlp_error, exc)
        _cleanup_job_files(job)
        return False
    return job.status == "completed"


# ---------------------------------------------------------------------------
# المهام (تنزيلات خلفية)
# ---------------------------------------------------------------------------

class Job:
    """مهمة تنزيل واحدة. الحالات تطابق PcStatus تماماً:
    queued / downloading / completed / failed / cancelled."""

    def __init__(self, url, code):
        self.id = uuid.uuid4().hex
        self.url = url
        self.code = code
        self.status = "queued"
        self.progress = 0
        self.title = ""
        self.filename = ""
        self.size = 0
        self.error = ""
        self.source = ""  # "ytdlp" أو "cobalt" — أي مسار نزّل المهمة فعلاً.
        self.created_at = time.time()
        self.started_at = None
        self.total_bytes = 0
        self.downloaded_bytes = 0
        self.file_path = None
        self._process = None
        self._last_lines = []

    def to_status(self):
        return {
            "id": self.id,
            "status": self.status,
            "progress": int(self.progress),
            "title": self.title,
            "filename": self.filename,
            "size": int(self.size),
            "error": self.error,
            "source": self.source,
        }


JOBS = {}
JOBS_LOCK = threading.Lock()
DOWNLOAD_SEMAPHORE = threading.Semaphore(MAX_CONCURRENT_DOWNLOADS)
_ANALYZE_ACTIVE = [0]
_ANALYZE_LOCK = threading.Lock()


def _find_output_file(job_id):
    """الملف الناتج عن yt-dlp لبادئة المهمة (باستثناء الملفات المؤقتة)."""
    candidates = []
    for path in DOWNLOADS_DIR.glob(job_id + ".*"):
        if path.suffix.lower() in (".part", ".ytdl", ".temp", ".tmp"):
            continue
        if path.is_file():
            candidates.append(path)
    if not candidates:
        return None
    # إن تعددت (نادراً) خذ الأكبر حجماً.
    return max(candidates, key=lambda p: p.stat().st_size)


def _monitor_progress(job, proc):
    """يقرأ مخرجات yt-dlp سطراً سطراً ويحدّث تقدّم المهمة."""
    progress_re = re.compile(
        r"\[download\]\s+(\d+(?:\.\d+)?)%\s+of\s+([\d.]+)([KMGT]?i?B)")
    dest_re = re.compile(r"\[download\] Destination: (.+)$")
    for line in proc.stdout:
        line = line.strip()
        if not line:
            continue
        job._last_lines.append(line)
        job._last_lines = job._last_lines[-20:]
        match = progress_re.search(line)
        if match:
            try:
                job.progress = max(0, min(100, int(float(match.group(1)))))
            except ValueError:
                pass
            total = parse_size_to_bytes(match.group(2) + match.group(3))
            if total:
                job.total_bytes = total
                job.size = total
            continue
        dest = dest_re.search(line)
        if dest:
            # اسم الملف المؤقت الذي يكتب فيه yt-dlp الآن.
            job.downloaded_bytes = 0
    # عند انتهاء القراءة، إن كان الملف موجوداً فحجمه هو المنزَّل.
    out = _find_output_file(job.id)
    if out is not None:
        job.downloaded_bytes = out.stat().st_size


def _run_download(job):
    """ينزّل مهمة في خيط خلفية: yt-dlp ثم إعادة تسمية آمنة."""
    job.started_at = time.time()
    deadline = job.started_at + TASK_TIMEOUT_SECONDS
    acquired = DOWNLOAD_SEMAPHORE.acquire(timeout=TASK_TIMEOUT_SECONDS)
    if not acquired:
        with JOBS_LOCK:
            job.status = "failed"
            job.error = "السيرفر مشغول — أعد المحاولة لاحقاً."
        return
    try:
        job.status = "downloading"
        job.source = "ytdlp"
        if _is_cobalt_url(job.url):
            # حُلّل هذا الرابط عبر Cobalt أصلاً: نزّل عبره مباشرة
            # دون تجربة yt-dlp أولاً.
            try:
                _download_via_cobalt(job)
            except CobaltError as exc:
                job.status = "failed"
                job.error = str(exc)
                _cleanup_job_files(job)
            return
        spec = format_spec_for_code(job.code)
        if spec is None:
            job.status = "failed"
            job.error = "كود الجودة %s غير معروف." % job.code
            return
        ytdlp = shutil.which("yt-dlp")
        if not ytdlp:
            if _try_cobalt_fallback(job, "yt-dlp غير مثبّت على السيرفر."):
                return
            if job.status != "failed":
                job.status = "failed"
                job.error = "yt-dlp غير مثبّت على السيرفر."
            return
        DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
        template = str(DOWNLOADS_DIR / (job.id + ".%(ext)s"))
        cmd = [ytdlp, "--no-playlist", "--no-warnings", "--newline",
               "-f", spec, "--merge-output-format", "mp4",
               "-o", template, job.url]
        if is_audio_code(job.code):
            cmd += ["--extract-audio", "--audio-format",
                    audio_format_for_code(job.code), "--audio-quality", "0"]
        try:
            proc = subprocess.Popen(
                cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, bufsize=1, start_new_session=True,
            )
        except OSError as exc:
            job.status = "failed"
            job.error = "تعذّر تشغيل yt-dlp: %s" % exc
            return
        job._process = proc
        monitor = threading.Thread(target=_monitor_progress, args=(job, proc),
                                   daemon=True)
        monitor.start()
        # راقب المهلة وحجم الملف أثناء التنزيل.
        while proc.poll() is None:
            if time.time() > deadline:
                _kill_process_group(proc)
                job.status = "failed"
                job.error = "انتهت مهلة التنزيل (45 دقيقة)."
                _cleanup_job_files(job)
                return
            out = _find_output_file(job.id)
            if out is not None and out.stat().st_size > MAX_FILE_BYTES:
                _kill_process_group(proc)
                job.status = "failed"
                job.error = "الملف أكبر من الحد المسموح (%s)." % format_bytes(MAX_FILE_BYTES)
                _cleanup_job_files(job)
                return
            time.sleep(1)
        monitor.join(timeout=5)
        job._process = None
        if proc.returncode != 0:
            ytdlp_error = _yt_dlp_error_text("\n".join(job._last_lines),
                                             proc.returncode)
            _cleanup_job_files(job)
            if _try_cobalt_fallback(job, ytdlp_error):
                return
            if job.status != "failed":
                job.status = "failed"
                job.error = ytdlp_error
            return
        out = _find_output_file(job.id)
        if out is None:
            if _try_cobalt_fallback(job, "لم يظهر ملف بعد yt-dlp."):
                return
            if job.status != "failed":
                job.status = "failed"
                job.error = "اكتمل التنزيل لكن الملف لم يظهر."
            return
        if out.stat().st_size <= 0:
            if _try_cobalt_fallback(job, "الملف المنزَّل من yt-dlp فارغ."):
                return
            if job.status != "failed":
                job.status = "failed"
                job.error = "الملف المنزَّل فارغ."
            _cleanup_job_files(job)
            return
        if out.stat().st_size > MAX_FILE_BYTES:
            job.status = "failed"
            job.error = "الملف أكبر من الحد المسموح (%s)." % format_bytes(MAX_FILE_BYTES)
            _cleanup_job_files(job)
            return
        ext = out.suffix.lstrip(".").lower() or "mp4"
        title = job.title or "media"
        final_name = safe_file_name(platform_from_url(job.url), job.id[:8],
                                    title, ext)
        final_path = DOWNLOADS_DIR / final_name
        if final_path != out:
            try:
                out.replace(final_path)
            except OSError:
                final_path = out
                final_name = out.name
        job.file_path = final_path
        job.filename = final_name
        job.size = final_path.stat().st_size
        job.progress = 100
        job.status = "completed"
    finally:
        DOWNLOAD_SEMAPHORE.release()


def _kill_process_group(proc):
    """يقتل yt-dlp وأبناءه (ffmpeg) معاً."""
    try:
        import os as _os
        _os.killpg(proc.pid, signal.SIGKILL)
    except Exception:
        try:
            proc.kill()
        except Exception:
            pass
    try:
        proc.wait(timeout=5)
    except Exception:
        pass


def _cleanup_job_files(job):
    for path in DOWNLOADS_DIR.glob(job.id + ".*"):
        try:
            path.unlink()
        except OSError:
            pass
    if job.file_path:
        try:
            Path(job.file_path).unlink()
        except OSError:
            pass


def create_job(url, code):
    job = Job(url, code)
    with JOBS_LOCK:
        JOBS[job.id] = job
    thread = threading.Thread(target=_run_download, args=(job,), daemon=True)
    thread.start()
    return job


def janitor_loop():
    """ينظّف دورياً: مهام منتهية قديمة، وملفات تجاوزت السقف الكلي."""
    while True:
        time.sleep(CLEANUP_INTERVAL_SECONDS)
        try:
            now = time.time()
            with JOBS_LOCK:
                stale = [j for j in JOBS.values()
                         if j.status in ("completed", "failed", "cancelled")
                         and now - j.created_at > JOB_TTL_SECONDS]
                for job in stale:
                    _cleanup_job_files(job)
                    JOBS.pop(job.id, None)
            # سقف الحجم الكلي: احذف أقدم المكتملة أولاً.
            total = sum(p.stat().st_size for p in DOWNLOADS_DIR.glob("*")
                        if p.is_file())
            if total > MAX_TOTAL_BYTES:
                with JOBS_LOCK:
                    done = sorted(
                        (j for j in JOBS.values()
                         if j.status == "completed" and j.file_path),
                        key=lambda j: j.created_at)
                for job in done:
                    if total <= MAX_TOTAL_BYTES:
                        break
                    try:
                        size = Path(job.file_path).stat().st_size
                        Path(job.file_path).unlink()
                        total -= size
                        job.file_path = None
                        job.filename = ""
                    except OSError:
                        pass
        except Exception as exc:  # التنظيف لا يوقف السيرفر أبداً.
            print("[janitor] %s" % exc, file=sys.stderr, flush=True)


# ---------------------------------------------------------------------------
# خادم HTTP
# ---------------------------------------------------------------------------

class OsaidHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "OsaidFile/1.0"
    sys_version = ""

    # -- أدوات الرد ---------------------------------------------------------
    def log_message(self, fmt, *args):
        sys.stderr.write("[%s] %s %s\n" % (
            time.strftime("%Y-%m-%d %H:%M:%S"), self.address_string(),
            fmt % args))
        sys.stderr.flush()

    def _send_json(self, status, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _send_text(self, status, text, content_type="text/plain; charset=utf-8"):
        body = text.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _read_body(self, limit):
        length = self.headers.get("Content-Length")
        if length is None:
            return b""
        try:
            size = int(length)
        except ValueError:
            return b""
        if size < 0 or size > limit:
            return None
        try:
            return self.rfile.read(size)
        except (ConnectionResetError, BrokenPipeError):
            return b""

    def _client_ip(self):
        return self.client_address[0] if self.client_address else "unknown"

    def _check_auth(self):
        """مفتاح API مطلوب في كل نقطة ما عدا /health (إن ضُبط المفتاح)."""
        if not API_KEY:
            return True
        return self.headers.get("X-Osaid-Key", "") == API_KEY

    def _group(self):
        if self.path.startswith("/api/downloads/analyze"):
            return "analyze"
        if self.path.startswith("/api/downloads/start"):
            return "start"
        if self.path.startswith("/api/ping"):
            return "ping"
        if self.path.startswith("/api/downloads/status"):
            return "status"
        if self.path.startswith("/api/downloads/file"):
            return "file"
        return "ping"

    # -- GET ----------------------------------------------------------------
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        try:
            if path == "/health":
                self._send_json(200, {"status": "ok"})
                return
            if not self._check_auth():
                self._send_json(401, {"error": "مفتاح API غير صحيح أو مفقود."})
                return
            if not rate_limit_ok(self._client_ip(), self._group()):
                self.send_response(429)
                self.send_header("Retry-After", "60")
                self.send_header("Content-Type", "application/json; charset=utf-8")
                body = json.dumps({"error": "طلبات كثيرة جداً، أعد المحاولة لاحقاً."},
                                  ensure_ascii=False).encode("utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            if path == "/api/ping":
                self._send_text(200, "OSAID_BRIDGE|Osaid Cloud")
                return
            if path == "/api/downloads/status":
                self._handle_status(parsed)
                return
            if path == "/api/downloads/file":
                self._handle_file(parsed)
                return
            self._send_json(404, {"error": "غير موجود."})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:  # لا يسقط السيرفر بخطأ طلب واحد.
            self.log_message("error: %s", exc)
            try:
                self._send_json(500, {"error": "خطأ داخلي في السيرفر."})
            except Exception:
                pass

    def _handle_status(self, parsed):
        query = urllib.parse.parse_qs(parsed.query)
        job_id = (query.get("id") or [""])[0]
        with JOBS_LOCK:
            job = JOBS.get(job_id)
        if job is None:
            self._send_json(200, {
                "id": job_id, "status": "failed", "progress": 0,
                "title": "", "filename": "", "size": 0,
                "error": "المهمة غير موجودة.",
            })
            return
        self._send_json(200, job.to_status())

    def _handle_file(self, parsed):
        query = urllib.parse.parse_qs(parsed.query)
        job_id = (query.get("id") or [""])[0]
        with JOBS_LOCK:
            job = JOBS.get(job_id)
        if job is None or job.status != "completed" or not job.file_path:
            self._send_json(404, {"error": "الملف غير جاهز بعد."})
            return
        path = Path(job.file_path)
        if not path.is_file():
            self._send_json(404, {"error": "الملف غير موجود على السيرفر."})
            return
        size = path.stat().st_size
        ascii_name = re.sub(r"[^\x20-\x7e]", "_", job.filename)
        quoted = urllib.parse.quote(job.filename)
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(size))
        self.send_header(
            "Content-Disposition",
            'attachment; filename="%s"; filename*=UTF-8\'\'%s' % (ascii_name, quoted))
        self.end_headers()
        try:
            with path.open("rb") as source:
                shutil.copyfileobj(source, self.wfile, length=65536)
        except (BrokenPipeError, ConnectionResetError):
            pass

    # -- POST ---------------------------------------------------------------
    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        try:
            if path == "/health":
                self._send_json(200, {"status": "ok"})
                return
            if not self._check_auth():
                self._send_json(401, {"error": "مفتاح API غير صحيح أو مفقود."})
                return
            if not rate_limit_ok(self._client_ip(), self._group()):
                self.send_response(429)
                self.send_header("Retry-After", "60")
                self.send_header("Content-Type", "application/json; charset=utf-8")
                body = json.dumps({"error": "طلبات كثيرة جداً، أعد المحاولة لاحقاً."},
                                  ensure_ascii=False).encode("utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            if path == "/api/downloads/analyze":
                self._handle_analyze()
                return
            if path == "/api/downloads/start":
                self._handle_start()
                return
            self._send_json(404, {"error": "غير موجود."})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:
            self.log_message("error: %s", exc)
            try:
                self._send_json(500, {"error": "خطأ داخلي في السيرفر."})
            except Exception:
                pass

    def _handle_analyze(self):
        raw = self._read_body(8192)
        if raw is None:
            self._send_json(200, {"error": "جسم الطلب كبير جداً."})
            return
        url = raw.decode("utf-8", "replace").strip()
        clean, error = validate_url(url)
        if error:
            # 200 + error حتى يعرض التطبيق نص الخطأ (عقد PcBridgeService).
            self._send_json(200, {"error": error})
            return
        with _ANALYZE_LOCK:
            if _ANALYZE_ACTIVE[0] >= MAX_CONCURRENT_ANALYZES:
                self._send_json(200, {"error": "السيرفر مشغول — أعد المحاولة بعد قليل."})
                return
            _ANALYZE_ACTIVE[0] += 1
        try:
            analysis, error = analyze_with_ytdlp(clean)
        finally:
            with _ANALYZE_LOCK:
                _ANALYZE_ACTIVE[0] -= 1
        if error is None and analysis and analysis.get("qualities"):
            analysis["source"] = "ytdlp"
            self._send_json(200, analysis)
            return
        # فشل yt-dlp أو بلا جودات → جرّب Cobalt إن كان مفعّلاً.
        ytdlp_error = error or "لم يرجع yt-dlp أي جودة لهذا الرابط."
        if COBALT_API_URL:
            cobalt_analysis, cobalt_error = analyze_with_cobalt(clean)
            if cobalt_analysis is not None:
                self._send_json(200, cobalt_analysis)
                return
            self._send_json(200, {"error":
                "تعذّر التحليل عبر yt-dlp (%s) وعبر Cobalt (%s)."
                % (ytdlp_error, cobalt_error)})
            return
        self._send_json(200, {"error": ytdlp_error})

    def _handle_start(self):
        raw = self._read_body(8192)
        if raw is None:
            self._send_json(200, {"error": "جسم الطلب كبير جداً."})
            return
        form = urllib.parse.parse_qs(raw.decode("utf-8", "replace"))
        url = (form.get("url") or [""])[0].strip()
        try:
            code = int((form.get("quality") or [""])[0])
        except (TypeError, ValueError):
            code = -1
        clean, error = validate_url(url)
        if error:
            self._send_json(200, {"error": error})
            return
        if format_spec_for_code(code) is None:
            self._send_json(200, {"error": "كود الجودة %s غير معروف." % code})
            return
        job = create_job(clean, code)
        # عنوان المهمة لعرضه في الحالة قبل اكتمال التحليل.
        job.title = ""
        self._send_json(200, {"id": job.id})


def create_server(host=HOST, port=PORT):
    """ينشئ خادم HTTP (يُستخدم في main وفي الاختبارات)."""
    DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer((host, port), OsaidHandler)
    server.daemon_threads = True
    return server


def main():
    import argparse
    parser = argparse.ArgumentParser(description="Osaid File cloud server")
    parser.add_argument("--host", default=HOST)
    parser.add_argument("--port", type=int, default=PORT)
    args = parser.parse_args()
    if shutil.which("yt-dlp") is None:
        print("[warn] yt-dlp غير موجود في PATH — التحليل والتنزيل سيفشلان.",
              file=sys.stderr, flush=True)
    if shutil.which("ffmpeg") is None:
        print("[warn] ffmpeg غير موجود في PATH — دمج الفيديو وتحويل MP3 سيفشلان.",
              file=sys.stderr, flush=True)
    janitor = threading.Thread(target=janitor_loop, daemon=True)
    janitor.start()
    server = create_server(args.host, args.port)
    print("Osaid Cloud يعمل على http://%s:%d" % (args.host, args.port), flush=True)
    print("مفتاح API: %s" % ("مفعّل" if API_KEY else "غير مضبوط (مفتوح)"), flush=True)
    print("Cobalt: %s" % ("مفعّل" if COBALT_API_URL else "معطّل (اضبط COBALT_API_URL لنسختك الخاصة)"), flush=True)
    print("مجلد التنزيلات: %s" % DOWNLOADS_DIR, flush=True)
    print("الحد الأقصى للملف: %s — مهلة المهمة: %d دقيقة" % (
        format_bytes(MAX_FILE_BYTES), TASK_TIMEOUT_SECONDS // 60), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nإيقاف السيرفر…", flush=True)
        server.shutdown()


if __name__ == "__main__":
    main()
