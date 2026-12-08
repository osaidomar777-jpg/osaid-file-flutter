#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""اختبارات سيرفر Osaid Cloud — دون شبكة (ما عدا DNS المُحاكى).

التشغيل من مجلد server/:
    python3 -m unittest test_server -v
"""
import json
import os
import shutil
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import server as srv


class TestCodeMap(unittest.TestCase):
    def test_all_codes_defined(self):
        for code in (0, 1, 2, 3, 4, 5, 6, 7, 8):
            self.assertIsNotNone(srv.format_spec_for_code(code), code)
        self.assertIsNone(srv.format_spec_for_code(9))
        self.assertIsNone(srv.format_spec_for_code(-1))

    def test_video_specs_use_height_cap(self):
        self.assertIn("height<=1080", srv.format_spec_for_code(3))
        self.assertIn("height<=360", srv.format_spec_for_code(8))
        self.assertIn("bv*", srv.format_spec_for_code(0))
        self.assertIn("+ba", srv.format_spec_for_code(3))

    def test_audio_codes(self):
        self.assertTrue(srv.is_audio_code(6))
        self.assertTrue(srv.is_audio_code(7))
        self.assertFalse(srv.is_audio_code(3))
        self.assertEqual(srv.audio_format_for_code(6), "mp3")
        self.assertEqual(srv.audio_format_for_code(7), "m4a")
        self.assertIsNone(srv.audio_format_for_code(3))


class TestHelpers(unittest.TestCase):
    def test_format_duration(self):
        self.assertEqual(srv.format_duration(0), "0:00")
        self.assertEqual(srv.format_duration(65), "1:05")
        self.assertEqual(srv.format_duration(213), "3:33")
        self.assertEqual(srv.format_duration(3661), "1:01:01")
        self.assertEqual(srv.format_duration(None), "")

    def test_format_bytes(self):
        self.assertEqual(srv.format_bytes(512), "512 B")
        self.assertEqual(srv.format_bytes(1536), "1.5 KB")
        self.assertEqual(srv.format_bytes(12 * 1024 * 1024), "12.0 MB")
        self.assertIsNone(srv.format_bytes(0))

    def test_parse_size_to_bytes(self):
        self.assertEqual(srv.parse_size_to_bytes("12.34MiB"), 12939427)
        self.assertEqual(srv.parse_size_to_bytes("512KiB"), 524288)
        self.assertIsNone(srv.parse_size_to_bytes("nonsense"))

    def test_sanitize_filename(self):
        name = srv.sanitize_filename("فيديو/تجريبي: الجزء 1 *؟")
        self.assertNotIn("/", name)
        self.assertNotIn(":", name)
        self.assertNotIn("*", name)
        self.assertIn("فيديو", name)
        self.assertEqual(srv.sanitize_filename(""), "media")

    def test_safe_file_name(self):
        name = srv.safe_file_name("youtube", "a1b2c3d4", "عنوان تجريبي", "mp4")
        self.assertEqual(name, "youtube_a1b2c3d4_عنوان تجريبي.mp4")

    def test_platform_from_url(self):
        self.assertEqual(srv.platform_from_url("https://www.youtube.com/watch?v=x"), "youtube")
        self.assertEqual(srv.platform_from_url("https://youtu.be/x"), "youtube")
        self.assertEqual(srv.platform_from_url("https://www.tiktok.com/@a/video/1"), "tiktok")
        self.assertEqual(srv.platform_from_url("https://example.com/v.mp4"), "example")


class TestBuildAnalysis(unittest.TestCase):
    def setUp(self):
        fixture = Path(__file__).parent / "sample_yt_dlp.json"
        self.info = json.loads(fixture.read_text(encoding="utf-8"))

    def test_fixture_converts_to_pc_analysis(self):
        analysis = srv.build_analysis(
            self.info, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        self.assertEqual(analysis["title"],
                         "Rick Astley - Never Gonna Give You Up (Official Video)")
        self.assertEqual(analysis["site"], "Youtube")
        self.assertEqual(analysis["duration"], "3:33")
        self.assertEqual(analysis["maxQuality"], "1080p")
        # أفضل صوت فقط هو m4a بحجم 3.4MB (أكبر من opus).
        self.assertEqual(analysis["audioBytes"], 3400000)
        by_code = {q["code"]: q for q in analysis["qualities"]}
        self.assertEqual(set(by_code), {3, 4, 8})
        self.assertEqual(by_code[3]["height"], 1080)
        # 1080p فيديو منفصل + أفضل صوت.
        self.assertEqual(by_code[3]["bytes"], 31457280 + 3400000)
        self.assertEqual(by_code[3]["label"], "1080p")
        self.assertEqual(by_code[8]["bytes"], 5242880)  # مدمج 360p كما هو.
        # مرتبة من الأعلى.
        heights = [q["height"] for q in analysis["qualities"]]
        self.assertEqual(heights, sorted(heights, reverse=True))

    def test_merged_only_video(self):
        info = {"title": "t", "extractor_key": "Youtube", "duration": 60,
                "formats": [{"vcodec": "avc1", "acodec": "mp4a",
                             "height": 360, "filesize": 1000,
                             "format_id": "18"}]}
        analysis = srv.build_analysis(info, "https://youtu.be/x")
        self.assertEqual([q["code"] for q in analysis["qualities"]], [8])
        self.assertEqual(analysis["maxQuality"], "360p")

    def test_missing_height_is_not_returned(self):
        info = {"title": "t", "extractor_key": "Youtube", "duration": 60,
                "formats": [{"vcodec": "avc1", "acodec": "mp4a",
                             "height": 360, "filesize": 1000,
                             "format_id": "18"}]}
        analysis = srv.build_analysis(info, "https://youtu.be/x")
        codes = {q["code"] for q in analysis["qualities"]}
        self.assertNotIn(3, codes)  # لا 1080p وهمية.
        self.assertNotIn(4, codes)

    def test_playlist_picks_first_entry(self):
        info = {"entries": [None, dict(self.info)], "_type": "playlist"}
        analysis = srv.build_analysis(
            info, "https://www.youtube.com/playlist?list=PLx")
        self.assertEqual(analysis["maxQuality"], "1080p")

    def test_direct_file_without_formats(self):
        info = {"title": "clip.mp4", "extractor_key": "Generic",
                "duration": None, "formats": [], "url": "https://example.com/c.mp4"}
        analysis = srv.build_analysis(info, "https://example.com/c.mp4")
        self.assertEqual(analysis["qualities"], [])
        self.assertEqual(analysis["maxQuality"], "")


class TestValidateUrl(unittest.TestCase):
    def test_rejects_private_literal_ips(self):
        for url in ("http://127.0.0.1/x.mp4", "http://10.0.0.5/x",
                    "http://192.168.1.1/x", "http://169.254.169.254/latest/meta-data/",
                    "http://172.16.0.9/x", "http://[::1]/x"):
            clean, error = srv.validate_url(url)
            self.assertIsNone(clean, url)
            self.assertTrue(error, url)

    def test_rejects_bad_schemes_and_hosts(self):
        for url in ("ftp://example.com/x.mp4", "javascript:alert(1)", "",
                    "http://localhost:8765/x", "https://metadata.google.internal/"):
            clean, error = srv.validate_url(url)
            self.assertIsNone(clean, url)

    def test_rejects_non_standard_ports(self):
        clean, error = srv.validate_url("https://example.com:8443/x.mp4")
        self.assertIsNone(clean)

    def test_accepts_public_url_with_mocked_dns(self):
        with mock.patch.object(srv.socket, "getaddrinfo",
                               return_value=[(2, 1, 6, "", ("142.250.184.206", 443))]):
            clean, error = srv.validate_url(
                "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        self.assertEqual(clean, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        self.assertIsNone(error)

    def test_rejects_host_resolving_to_private(self):
        with mock.patch.object(srv.socket, "getaddrinfo",
                               return_value=[(2, 1, 6, "", ("10.1.2.3", 443))]):
            clean, error = srv.validate_url("https://internal.example/x")
        self.assertIsNone(clean)
        self.assertIn("محظور", error)


class TestServerContracts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self._old_downloads = srv.DOWNLOADS_DIR
        srv.DOWNLOADS_DIR = Path(self.tmp.name)
        self._old_key = srv.API_KEY
        srv.API_KEY = ""
        srv.rate_limit_reset_for_tests()
        self.server = srv.create_server("127.0.0.1", 0)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever,
                                       daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)
        srv.DOWNLOADS_DIR = self._old_downloads
        srv.API_KEY = self._old_key
        srv.rate_limit_reset_for_tests()
        self.tmp.cleanup()

    def _get(self, path, headers=None):
        req = urllib.request.Request(
            "http://127.0.0.1:%d%s" % (self.port, path), headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read()

    def _post(self, path, body, headers=None):
        data = body if isinstance(body, bytes) else body.encode("utf-8")
        req = urllib.request.Request(
            "http://127.0.0.1:%d%s" % (self.port, path), data=data,
            headers=headers or {}, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read()

    def test_health(self):
        status, body = self._get("/health")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"status": "ok"})

    def test_ping_returns_bridge_prefix(self):
        status, body = self._get("/api/ping")
        self.assertEqual(status, 200)
        self.assertTrue(body.decode("utf-8").startswith("OSAID_BRIDGE|"))

    def test_unknown_status_is_failed(self):
        status, body = self._get("/api/downloads/status?id=missing")
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertEqual(data["status"], "failed")
        self.assertEqual(data["id"], "missing")

    def test_unknown_file_is_404(self):
        status, _ = self._get("/api/downloads/file?id=missing")
        self.assertEqual(status, 404)

    def test_analyze_rejects_private_url_without_ytdlp(self):
        status, body = self._post("/api/downloads/analyze",
                                  "http://127.0.0.1/secret.mp4",
                                  {"Content-Type": "text/plain; charset=utf-8"})
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertIn("error", data)

    def test_start_rejects_bad_quality(self):
        # محاكاة DNS تعيد عنواناً عاماً لـ example.com فقط؛
        # اتصال الاختبار نفسه بـ 127.0.0.1 يجب أن يحلّ حقيقياً.
        real_getaddrinfo = srv.socket.getaddrinfo

        def fake_getaddrinfo(host, *args, **kwargs):
            if host in ("127.0.0.1", "localhost"):
                return real_getaddrinfo(host, *args, **kwargs)
            return [(2, 1, 6, "", ("93.184.216.34", 443))]

        with mock.patch.object(srv.socket, "getaddrinfo",
                               side_effect=fake_getaddrinfo):
            status, body = self._post(
                "/api/downloads/start",
                "url=https%3A%2F%2Fexample.com%2Fx.mp4&quality=99",
                {"Content-Type": "application/x-www-form-urlencoded"})
        self.assertEqual(status, 200)
        self.assertIn("error", json.loads(body))

    def test_api_key_enforced_except_health(self):
        srv.API_KEY = "secret123"
        try:
            status, _ = self._get("/api/ping")
            self.assertEqual(status, 401)
            status, _ = self._get("/health")
            self.assertEqual(status, 200)
            status, body = self._get("/api/ping",
                                     {"X-Osaid-Key": "secret123"})
            self.assertEqual(status, 200)
            self.assertTrue(body.decode("utf-8").startswith("OSAID_BRIDGE|"))
        finally:
            srv.API_KEY = ""

    def test_rate_limit_on_ping(self):
        old = dict(srv.RATE_LIMITS)
        srv.RATE_LIMITS["ping"] = 2
        srv.rate_limit_reset_for_tests()
        try:
            self.assertEqual(self._get("/api/ping")[0], 200)
            self.assertEqual(self._get("/api/ping")[0], 200)
            self.assertEqual(self._get("/api/ping")[0], 429)
        finally:
            srv.RATE_LIMITS.update(old)
            srv.rate_limit_reset_for_tests()


FAKE_MP4 = b"\x00\x00\x00\x18ftypisom\x00\x00\x00\x00isomiso2" + bytes(200)
FAKE_MP3 = b"\xff\xfb\x90\x00" + bytes(100)


class _MockCobaltHandler(BaseHTTPRequestHandler):
    """نسخة Cobalt وهمية: تسجّل طلبات POST / وترد بما يضبطه الاختبار،
    وتقدّم ملفات وهمية صغيرة على GET /file.mp4 و /file.mp3."""
    protocol_version = "HTTP/1.1"
    server_version = "MockCobalt/1.0"
    sys_version = ""

    def log_message(self, fmt, *args):
        pass

    def _send_json(self, status, obj):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _send_bytes(self, data, content_type):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        try:
            body = json.loads(raw.decode("utf-8"))
        except Exception:
            body = None
        self.server.requests.append({
            "path": self.path,
            "headers": dict(self.headers),
            "body": body,
        })
        response = self.server.post_response
        if callable(response):
            response = response(body)
        status = 200
        if isinstance(response, tuple):
            status, response = response
        self._send_json(status, response)

    def do_GET(self):
        if self.path == "/file.mp4":
            self._send_bytes(self.server.file_bytes_mp4, "video/mp4")
            return
        if self.path == "/file.mp3":
            self._send_bytes(self.server.file_bytes_mp3, "audio/mpeg")
            return
        self.send_response(404)
        self.send_header("Content-Length", "0")
        self.end_headers()


def _tunnel_response(port, filename, path="/file.mp4"):
    return {"status": "tunnel",
            "url": "http://127.0.0.1:%d%s" % (port, path),
            "filename": filename}


class TestCobaltFallback(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self._old_downloads = srv.DOWNLOADS_DIR
        srv.DOWNLOADS_DIR = Path(self.tmp.name)
        self._old_key = srv.API_KEY
        srv.API_KEY = ""
        self._old_cobalt_url = srv.COBALT_API_URL
        self._old_cobalt_key = srv.COBALT_API_KEY
        srv.COBALT_API_KEY = ""
        # DNS الوهمي في بيئة الاختبار يحلّ كل مضيف إلى 198.18/15؛
        # تخطّي فحص DNS هنا فقط (الفحص الحرفي للـ IP يبقى فعالاً).
        self._old_skip_dns = os.environ.get("OSAID_TEST_SKIP_DNS_CHECK")
        os.environ["OSAID_TEST_SKIP_DNS_CHECK"] = "1"
        srv._COBALT_URLS.clear()
        srv.JOBS.clear()
        srv.rate_limit_reset_for_tests()

        self.cobalt = ThreadingHTTPServer(("127.0.0.1", 0), _MockCobaltHandler)
        self.cobalt.daemon_threads = True
        self.cobalt.requests = []
        self.cobalt.file_bytes_mp4 = FAKE_MP4
        self.cobalt.file_bytes_mp3 = FAKE_MP3
        self.cobalt_port = self.cobalt.server_address[1]
        self.cobalt.post_response = lambda body: _tunnel_response(
            self.cobalt_port, "Test Video.mp4")
        self.cobalt_thread = threading.Thread(
            target=self.cobalt.serve_forever, daemon=True)
        self.cobalt_thread.start()
        srv.COBALT_API_URL = "http://127.0.0.1:%d" % self.cobalt_port

        self.server = srv.create_server("127.0.0.1", 0)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever,
                                       daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)
        self.cobalt.shutdown()
        self.cobalt.server_close()
        self.cobalt_thread.join(timeout=5)
        srv.DOWNLOADS_DIR = self._old_downloads
        srv.API_KEY = self._old_key
        srv.COBALT_API_URL = self._old_cobalt_url
        srv.COBALT_API_KEY = self._old_cobalt_key
        if self._old_skip_dns is None:
            os.environ.pop("OSAID_TEST_SKIP_DNS_CHECK", None)
        else:
            os.environ["OSAID_TEST_SKIP_DNS_CHECK"] = self._old_skip_dns
        srv._COBALT_URLS.clear()
        srv.JOBS.clear()
        srv.rate_limit_reset_for_tests()
        self.tmp.cleanup()

    def _post(self, path, body, headers=None):
        data = body if isinstance(body, bytes) else body.encode("utf-8")
        req = urllib.request.Request(
            "http://127.0.0.1:%d%s" % (self.port, path), data=data,
            headers=headers or {}, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read()

    def _get(self, path, headers=None):
        req = urllib.request.Request(
            "http://127.0.0.1:%d%s" % (self.port, path), headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read()

    def _wait_job(self, job, timeout=20):
        deadline = time.time() + timeout
        while time.time() < deadline:
            if job.status in ("completed", "failed", "cancelled"):
                return job
            time.sleep(0.2)
        return job

    def test_cobalt_request_shape(self):
        data = srv.cobalt_request("https://example.com/v/1")
        self.assertEqual(data["status"], "tunnel")
        self.assertEqual(len(self.cobalt.requests), 1)
        req = self.cobalt.requests[0]
        self.assertEqual(req["path"], "/")
        self.assertEqual(req["headers"].get("Accept"), "application/json")
        self.assertEqual(req["headers"].get("Content-Type"), "application/json")
        self.assertNotIn("Authorization", req["headers"])
        body = req["body"]
        self.assertEqual(body["url"], "https://example.com/v/1")
        self.assertEqual(body["videoQuality"], "max")
        self.assertEqual(body["downloadMode"], "auto")
        self.assertEqual(body["audioFormat"], "mp3")
        self.assertEqual(body["filenameStyle"], "basic")
        self.assertEqual(body["localProcessing"], "disabled")
        # مع مفتاح يُرسل Authorization: Api-Key.
        srv.COBALT_API_KEY = "key-123"
        try:
            srv.cobalt_request("https://example.com/v/1")
        finally:
            srv.COBALT_API_KEY = ""
        self.assertEqual(self.cobalt.requests[1]["headers"].get("Authorization"),
                         "Api-Key key-123")

    def test_cobalt_disabled_raises(self):
        srv.COBALT_API_URL = ""
        with self.assertRaises(srv.CobaltError):
            srv.cobalt_request("https://example.com/v/1")

    def test_cobalt_error_mapping(self):
        self.cobalt.post_response = {
            "status": "error",
            "error": {"code": "error.api.auth.api-key.missing"}}
        with self.assertRaises(srv.CobaltError) as ctx:
            srv.cobalt_request("https://example.com/v/1")
        self.assertIn("مفتاح Cobalt مفقود", str(ctx.exception))
        self.cobalt.post_response = {
            "status": "error",
            "error": {"code": "error.api.content.video.unavailable"}}
        with self.assertRaises(srv.CobaltError) as ctx:
            srv.cobalt_request("https://example.com/v/1")
        self.assertIn("error.api.content.video.unavailable", str(ctx.exception))

    def test_analyze_falls_back_to_cobalt_after_ytdlp_failure(self):
        with mock.patch.object(srv, "analyze_with_ytdlp",
                               return_value=(None, "yt-dlp boom")):
            status, body = self._post(
                "/api/downloads/analyze", "https://example.com/v/1",
                {"Content-Type": "text/plain; charset=utf-8"})
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertEqual(data["source"], "cobalt")
        self.assertEqual(data["title"], "Test Video")
        self.assertEqual([q["code"] for q in data["qualities"]], [0])
        self.assertEqual(data["qualities"][0]["label"], "أفضل جودة")
        self.assertEqual(len(self.cobalt.requests), 1)
        self.assertEqual(self.cobalt.requests[0]["body"]["videoQuality"], "max")

    def test_both_fail_returns_combined_error(self):
        self.cobalt.post_response = {
            "status": "error",
            "error": {"code": "error.api.content.video.unavailable"}}
        with mock.patch.object(srv, "analyze_with_ytdlp",
                               return_value=(None, "yt-dlp boom")):
            status, body = self._post(
                "/api/downloads/analyze", "https://example.com/v/1",
                {"Content-Type": "text/plain; charset=utf-8"})
        data = json.loads(body)
        self.assertIn("error", data)
        self.assertIn("yt-dlp boom", data["error"])
        self.assertIn("Cobalt", data["error"])

    def test_cobalt_not_called_when_disabled(self):
        srv.COBALT_API_URL = ""
        with mock.patch.object(srv, "analyze_with_ytdlp",
                               return_value=(None, "yt-dlp boom")):
            status, body = self._post(
                "/api/downloads/analyze", "https://example.com/v/1",
                {"Content-Type": "text/plain; charset=utf-8"})
        data = json.loads(body)
        self.assertEqual(data["error"], "yt-dlp boom")
        self.assertEqual(len(self.cobalt.requests), 0)

    def test_ytdlp_success_never_calls_cobalt(self):
        fixture = Path(__file__).parent / "sample_yt_dlp.json"
        info = json.loads(fixture.read_text(encoding="utf-8"))
        analysis = srv.build_analysis(
            info, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        with mock.patch.object(srv, "analyze_with_ytdlp",
                               return_value=(analysis, None)):
            status, body = self._post(
                "/api/downloads/analyze",
                "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                {"Content-Type": "text/plain; charset=utf-8"})
        data = json.loads(body)
        self.assertEqual(data["source"], "ytdlp")
        self.assertEqual(data["maxQuality"], "1080p")
        self.assertEqual(len(self.cobalt.requests), 0)

    def test_analyze_cobalt_picker(self):
        self.cobalt.post_response = {
            "status": "picker",
            "picker": [
                {"type": "video", "url": "https://cdn.example/v1.mp4"},
                {"type": "video", "url": "https://cdn.example/v2.mp4"},
            ]}
        analysis, error = srv.analyze_with_cobalt("https://example.com/v/1")
        self.assertIsNone(error)
        self.assertEqual(analysis["source"], "cobalt")
        self.assertEqual([q["code"] for q in analysis["qualities"]], [0])

    def test_start_downloads_via_cobalt_end_to_end(self):
        with mock.patch.object(srv, "analyze_with_ytdlp",
                               return_value=(None, "yt-dlp boom")):
            status, body = self._post(
                "/api/downloads/analyze", "https://example.com/v/1",
                {"Content-Type": "text/plain; charset=utf-8"})
        self.assertEqual(json.loads(body)["source"], "cobalt")
        status, body = self._post(
            "/api/downloads/start",
            "url=https%3A%2F%2Fexample.com%2Fv%2F1&quality=0",
            {"Content-Type": "application/x-www-form-urlencoded"})
        job_id = json.loads(body)["id"]
        deadline = time.time() + 20
        final = None
        while time.time() < deadline:
            status, body = self._get("/api/downloads/status?id=" + job_id)
            final = json.loads(body)
            if final["status"] in ("completed", "failed"):
                break
            time.sleep(0.2)
        self.assertEqual(final["status"], "completed", final)
        self.assertEqual(final["source"], "cobalt")
        self.assertEqual(final["title"], "Test Video")
        status, body = self._get("/api/downloads/file?id=" + job_id)
        self.assertEqual(status, 200)
        self.assertEqual(body, FAKE_MP4)
        # طلبا Cobalt: تحليل ثم تنزيل، كلاهما بأعلى جودة.
        self.assertEqual(len(self.cobalt.requests), 2)
        self.assertEqual(self.cobalt.requests[1]["body"]["videoQuality"], "max")

    def test_start_falls_back_to_cobalt_when_ytdlp_missing(self):
        real_which = shutil.which
        with mock.patch.object(
                srv.shutil, "which",
                side_effect=lambda name: None if name == "yt-dlp"
                else real_which(name)):
            job = srv.create_job("https://example.com/v/2", 0)
            self._wait_job(job)
        self.assertEqual(job.status, "completed", job.error)
        self.assertEqual(job.source, "cobalt")
        self.assertTrue(Path(job.file_path).is_file())
        self.assertEqual(Path(job.file_path).read_bytes(), FAKE_MP4)

    def test_start_audio_via_cobalt(self):
        self.cobalt.post_response = lambda body: _tunnel_response(
            self.cobalt_port, "song.mp3", "/file.mp3")
        srv._remember_cobalt_url("https://example.com/a/1")
        job = srv.create_job("https://example.com/a/1", 6)
        self._wait_job(job)
        self.assertEqual(job.status, "completed", job.error)
        self.assertTrue(str(job.file_path).endswith(".mp3"))
        self.assertEqual(Path(job.file_path).read_bytes(), FAKE_MP3)
        self.assertEqual(self.cobalt.requests[0]["body"]["downloadMode"], "audio")
        self.assertEqual(self.cobalt.requests[0]["body"]["audioFormat"], "mp3")


if __name__ == "__main__":
    unittest.main()
