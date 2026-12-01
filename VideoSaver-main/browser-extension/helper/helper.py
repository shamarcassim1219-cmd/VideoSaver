#!/usr/bin/env python3
"""Local helper for the VideoSaver browser extension.

Listens on 127.0.0.1:8765 only, accepts YouTube URLs from the extension and
runs yt-dlp. Files go to ~/Downloads/VideoSaver.

Requirements:  pip install -U yt-dlp      (and ffmpeg on PATH for merging video+audio)
Run:           python helper.py
"""
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

# >>> Put your deployed license server address here (or set the VS_LICENSE_URL env variable) <<<
LICENSE_URL = os.environ.get("VS_LICENSE_URL", "https://videosaver-license.YOUR-SUBDOMAIN.workers.dev").rstrip("/")
RECHECK_SECONDS = 60 * 60          # ask the server again after 1 hour
OFFLINE_GRACE_SECONDS = 48 * 3600  # keep working this long if the server cannot be reached

HOST, PORT = "127.0.0.1", 8765
CONF_DIR = os.path.join(os.path.expanduser("~"), ".videosaver")
CONF_FILE = os.path.join(CONF_DIR, "license.json")
OUT_DIR = os.path.join(os.path.expanduser("~"), "Downloads", "VideoSaver")
JOBS = {}
LOCK = threading.Lock()
PROGRESS = re.compile(r"\[download\]\s+(\d+(?:\.\d+)?)%")


# ------------------------------------------------------------------ licensing
_lic_lock = threading.Lock()
_lic = {"key": "", "device": "", "checked": 0, "ok_at": 0, "ok": False, "expires": None, "lifetime": False, "msg": ""}


def _load_conf():
    try:
        with open(CONF_FILE, "r", encoding="utf-8") as f:
            d = json.load(f)
        _lic["key"] = d.get("key", "")
        _lic["device"] = d.get("device", "")
        _lic["ok_at"] = d.get("ok_at", 0)
        _lic["expires"] = d.get("expires")
        _lic["lifetime"] = d.get("lifetime", False)
    except Exception:
        pass
    if not _lic["device"]:
        _lic["device"] = uuid.uuid4().hex
        _save_conf()


def _save_conf():
    os.makedirs(CONF_DIR, exist_ok=True)
    with open(CONF_FILE, "w", encoding="utf-8") as f:
        json.dump({k: _lic[k] for k in ("key", "device", "ok_at", "expires", "lifetime")}, f)
    try:
        os.chmod(CONF_FILE, 0o600)
    except Exception:
        pass


def _ask_server(key):
    req = urllib.request.Request(
        LICENSE_URL + "/api/validate",
        data=json.dumps({"key": key, "device": _lic["device"]}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "VideoSaverHelper/1.0"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=10) as r:
        return json.loads(r.read().decode())


def license_state(force=False):
    """Returns the current license state; asks the server when the cached answer is old."""
    with _lic_lock:
        if not _lic["key"]:
            _lic.update(ok=False, msg="Enter your license key")
            return dict(_lic)
        now = time.time()
        if not force and _lic["ok"] and now - _lic["checked"] < RECHECK_SECONDS:
            return dict(_lic)
        try:
            j = _ask_server(_lic["key"])
            _lic["checked"] = now
            if j.get("ok"):
                _lic.update(ok=True, msg="", ok_at=now, expires=j.get("expires_at"), lifetime=bool(j.get("lifetime")))
                _save_conf()
            else:
                _lic.update(ok=False, msg=j.get("error", "License rejected"))
        except Exception:
            # server unreachable: allow for a limited time if it was valid recently
            if _lic["ok_at"] and now - _lic["ok_at"] < OFFLINE_GRACE_SECONDS:
                _lic.update(ok=True, msg="Offline mode")
            else:
                _lic.update(ok=False, msg="Cannot reach the license server")
        return dict(_lic)


def license_public(st):
    return {"active": bool(st["ok"]), "message": st["msg"], "expires": st["expires"],
            "lifetime": st["lifetime"], "has_key": bool(st["key"])}


def is_youtube(url):
    try:
        u = urlparse(url)
    except Exception:
        return False
    if u.scheme not in ("http", "https"):
        return False
    h = (u.hostname or "").lower()
    return h == "youtu.be" or h == "youtube.com" or h.endswith(".youtube.com")


def format_args(quality):
    if quality == "audio":
        return ["-f", "bestaudio[ext=m4a]/bestaudio"]
    if quality in ("1080", "720", "480", "360"):
        h = quality
        f = f"bv*[height<={h}]+ba/b[height<={h}]"
    else:
        f = "bv*+ba/b"
    return ["-f", f, "--merge-output-format", "mp4"]


def yt_dlp_cmd():
    exe = shutil.which("yt-dlp")
    if exe:
        return [exe]
    return [sys.executable, "-m", "yt_dlp"]


def run_job(job_id, url, quality):
    job = JOBS[job_id]
    os.makedirs(OUT_DIR, exist_ok=True)
    cmd = yt_dlp_cmd() + [
        "--newline", "--no-playlist",
        "-o", os.path.join(OUT_DIR, "%(title).150B [%(id)s].%(ext)s"),
        "--print", "after_move:filepath",
    ] + format_args(quality) + ["--", url]
    try:
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             text=True, encoding="utf-8", errors="replace")
        last_line = ""
        for line in p.stdout:
            line = line.strip()
            if not line:
                continue
            last_line = line
            m = PROGRESS.search(line)
            if m:
                job["text"] = f"Downloading {m.group(1)}%"
            elif line.startswith("[Merger]"):
                job["text"] = "Merging video + audio…"
            elif os.path.isabs(line) and os.path.exists(line):
                job["file"] = line
        rc = p.wait()
        if rc == 0:
            job["state"] = "done"
        else:
            job["state"] = "error"
            job["text"] = last_line[-300:] or f"yt-dlp exited with code {rc}"
    except FileNotFoundError:
        job["state"] = "error"
        job["text"] = "yt-dlp is not installed (pip install -U yt-dlp)"
    except Exception as e:  # noqa: BLE001
        job["state"] = "error"
        job["text"] = str(e)


class Handler(BaseHTTPRequestHandler):
    server_version = "VideoSaverHelper/1.0"

    def log_message(self, *a):
        pass

    def _origin_ok(self):
        o = self.headers.get("Origin", "")
        # Only the browser extension itself (or YouTube pages via its content script) may call us.
        return (o.startswith("chrome-extension://") or o.startswith("moz-extension://")
                or o in ("https://www.youtube.com", "https://m.youtube.com"))

    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        o = self.headers.get("Origin")
        if o and self._origin_ok():
            self.send_header("Access-Control-Allow-Origin", o)
            self.send_header("Vary", "Origin")
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        if not self._origin_ok():
            return self._send(403, {"error": "forbidden"})
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", self.headers["Origin"])
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Private-Network", "true")
        self.send_header("Access-Control-Max-Age", "600")
        self.end_headers()

    def do_GET(self):
        if not self._origin_ok():
            return self._send(403, {"error": "forbidden"})
        u = urlparse(self.path)
        if u.path == "/ping":
            return self._send(200, {"ok": True})
        if u.path == "/license":
            return self._send(200, license_public(license_state()))
        if u.path == "/status":
            jid = parse_qs(u.query).get("id", [""])[0]
            job = JOBS.get(jid)
            if not job:
                return self._send(404, {"error": "unknown job"})
            return self._send(200, job)
        self._send(404, {"error": "not found"})

    def do_POST(self):
        if not self._origin_ok():
            return self._send(403, {"error": "forbidden"})
        path = urlparse(self.path).path
        if path not in ("/download", "/activate", "/deactivate"):
            return self._send(404, {"error": "not found"})
        if path == "/deactivate":
            with _lic_lock:
                _lic.update(key="", ok=False, ok_at=0, expires=None, lifetime=False, msg="")
                _save_conf()
            return self._send(200, license_public(license_state()))
        try:
            n = int(self.headers.get("Content-Length", "0"))
            data = json.loads(self.rfile.read(min(n, 10000)) or b"{}")
        except Exception:
            return self._send(400, {"error": "bad json"})
        if path == "/activate":
            key = str(data.get("key", "")).strip().upper()[:64]
            if not key:
                return self._send(400, {"error": "Enter a key"})
            with _lic_lock:
                prev = _lic["key"]
                _lic["key"] = key
            st = license_state(force=True)
            if not st["ok"]:
                with _lic_lock:
                    _lic["key"] = prev  # keep the old working key
                    _lic["ok"] = False
                    _lic["checked"] = 0
                st = dict(st, msg=st["msg"])
            return self._send(200 if st["ok"] else 403, dict(license_public(st), error=st["msg"]))
        st = license_state()
        if not st["ok"]:
            return self._send(403, {"error": "License: " + (st["msg"] or "not active"), "license": True})
        url = str(data.get("url", ""))
        quality = str(data.get("quality", "best"))
        if not is_youtube(url):
            return self._send(400, {"error": "only YouTube links are accepted"})
        if quality not in ("best", "1080", "720", "480", "360", "audio"):
            quality = "best"
        jid = uuid.uuid4().hex[:12]
        with LOCK:
            JOBS[jid] = {"state": "running", "text": "Starting…", "file": ""}
        threading.Thread(target=run_job, args=(jid, url, quality), daemon=True).start()
        self._send(200, {"id": jid})


if __name__ == "__main__":
    _load_conf()
    print(f"VideoSaver helper listening on http://{HOST}:{PORT}")
    print(f"Saving to {OUT_DIR}")
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
