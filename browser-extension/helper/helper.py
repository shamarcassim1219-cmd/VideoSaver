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
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HOST, PORT = "127.0.0.1", 8765
OUT_DIR = os.path.join(os.path.expanduser("~"), "Downloads", "VideoSaver")
JOBS = {}
LOCK = threading.Lock()
PROGRESS = re.compile(r"\[download\]\s+(\d+(?:\.\d+)?)%")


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
        if urlparse(self.path).path != "/download":
            return self._send(404, {"error": "not found"})
        try:
            n = int(self.headers.get("Content-Length", "0"))
            data = json.loads(self.rfile.read(min(n, 10000)) or b"{}")
        except Exception:
            return self._send(400, {"error": "bad json"})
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
    print(f"VideoSaver helper listening on http://{HOST}:{PORT}")
    print(f"Saving to {OUT_DIR}")
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
