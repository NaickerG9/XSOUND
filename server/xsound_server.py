#!/usr/bin/env python3
"""
XSOUND helper server
====================

Pequeño servicio local que resuelve audio de YouTube para la app XSOUND.

  * Busca en YouTube
  * Entrega URLs de audio listas para reproducir (googlevideo)
  * Descarga/remuxea el audio a m4a y lo sirve con soporte de Range
    (perfecto para guardar canciones offline en el telefono)

Solo requiere: python3 + yt-dlp + ffmpeg

Uso:
    python3 xsound_server.py                 # puerto 8321 en toda la LAN
    python3 xsound_server.py --port 9000
"""

from __future__ import annotations

import argparse
import json
import mimetypes
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

try:
    import yt_dlp
except ImportError:  # pragma: no cover
    sys.exit("Falta yt-dlp. Instalalo con:  pip install -U yt-dlp   (o pacman -S yt-dlp)")

APP_VERSION = "1.0.0"
CACHE_DIR = Path(os.environ.get("XSOUND_CACHE", Path.home() / ".cache" / "xsound"))
CACHE_DIR.mkdir(parents=True, exist_ok=True)

M4A_DIR = CACHE_DIR / "m4a"
M4A_DIR.mkdir(exist_ok=True)

# ---------------------------------------------------------------- utilidades

_URL_CACHE: dict[str, tuple[float, dict]] = {}
_URL_CACHE_LOCK = threading.Lock()
URL_TTL = 60 * 60 * 2  # 2 h

_DOWNLOAD_LOCKS: dict[str, threading.Lock] = {}
_DOWNLOAD_LOCKS_LOCK = threading.Lock()

_VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{6,20}$")


def log(*args):
    print(time.strftime("[%H:%M:%S]"), *args, flush=True)


def ydl_opts(**extra):
    base = {
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "noplaylist": True,
        "skip_download": True,
        "extractor_args": {"youtube": {"player_client": ["default"]}},
    }
    base.update(extra)
    return base


def seconds_to_hms(seconds) -> str:
    if not seconds:
        return ""
    seconds = int(seconds)
    return f"{seconds // 60}:{seconds % 60:02d}"


def best_thumbnail(video_id: str) -> str:
    return f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"


def clean_text(value) -> str:
    return (value or "").replace("\u200b", "").strip()


def pick_audio_format(info: dict) -> dict | None:
    formats = [f for f in (info.get("formats") or []) if f.get("vcodec") == "none"]
    if not formats:
        formats = [f for f in (info.get("formats") or []) if f.get("acodec") not in (None, "none")]
    if not formats:
        return None

    def score(f: dict):
        # m4a / aac primero (compatibilidad total en Android), luego bitrate
        ext_bonus = 1 if f.get("ext") == "m4a" else 0
        return (ext_bonus, f.get("abr") or 0)

    return sorted(formats, key=score)[-1]


def extract_info(video_id: str, timeout: float = 30.0) -> dict:
    with yt_dlp.YoutubeDL(ydl_opts()) as ydl:
        return ydl.extract_info(
            f"https://www.youtube.com/watch?v={video_id}", download=False
        )


def cached_stream(video_id: str, refresh: bool = False) -> dict:
    now = time.time()
    with _URL_CACHE_LOCK:
        hit = _URL_CACHE.get(video_id)
        if hit and not refresh and hit[0] > now:
            return hit[1]

    info = extract_info(video_id)
    fmt = pick_audio_format(info)
    if not fmt:
        raise RuntimeError("YouTube no devolvio pistas de audio para este video")

    payload = {
        "id": video_id,
        "title": clean_text(info.get("title")),
        "artist": clean_text(info.get("uploader") or info.get("channel")),
        "duration": int(info.get("duration") or 0),
        "thumbnail": info.get("thumbnail") or best_thumbnail(video_id),
        "url": fmt["url"],
        "expires": now + URL_TTL,
        "ext": fmt.get("ext"),
        "abr": fmt.get("abr"),
        "filesize": fmt.get("filesize") or fmt.get("filesize_approx"),
    }
    with _URL_CACHE_LOCK:
        _URL_CACHE[video_id] = (now + URL_TTL, payload)
    return payload


def search_youtube(query: str, limit: int = 20) -> list[dict]:
    opts = ydl_opts(extract_flat="in_playlist", playlistend=max(1, min(limit, 50)))
    with yt_dlp.YoutubeDL(opts) as ydl:
        info = ydl.extract_info(f"ytsearch{limit}:{query}", download=False)

    out = []
    for e in (info.get("entries") or []):
        if not e or not e.get("id"):
            continue
        video_id = e["id"]
        duration = e.get("duration") or 0
        out.append(
            {
                "id": video_id,
                "title": clean_text(e.get("title")),
                "artist": clean_text(e.get("uploader") or e.get("channel") or ""),
                "duration": int(duration),
                "durationLabel": seconds_to_hms(duration),
                "thumbnail": best_thumbnail(video_id),
                "views": e.get("view_count"),
            }
        )
    return out


def download_lock(video_id: str) -> threading.Lock:
    with _DOWNLOAD_LOCKS_LOCK:
        return _DOWNLOAD_LOCKS.setdefault(video_id, threading.Lock())


def cached_m4a(video_id: str) -> Path | None:
    for ext in ("m4a", "webm", "opus", "mp3"):
        p = M4A_DIR / f"{video_id}.{ext}"
        if p.exists() and p.stat().st_size > 1024:
            return p
    return None


def download_m4a(video_id: str) -> Path:
    existing = cached_m4a(video_id)
    if existing:
        return existing

    lock = download_lock(video_id)
    with lock:
        existing = cached_m4a(video_id)
        if existing:
            return existing

        outtmpl = str(M4A_DIR / f"{video_id}.%(ext)s")
        opts = {
            "quiet": True,
            "no_warnings": True,
            "noprogress": True,
            "noplaylist": True,
            "format": "bestaudio[ext=m4a]/bestaudio/best",
            "outtmpl": outtmpl,
            "remuxvideo": None,
            "extract_audio": True,
            "audio_format": "m4a",
            "audio_quality": "0",
            "postprocessors": [
                {"key": "FFmpegExtractAudio", "preferredcodec": "m4a", "preferredquality": "0"}
            ],
            "extractor_args": {"youtube": {"player_client": ["default"]}},
        }
        log("descargando audio", video_id)
        with yt_dlp.YoutubeDL(opts) as ydl:
            ydl.download([f"https://www.youtube.com/watch?v={video_id}"])

        result = cached_m4a(video_id)
        if not result:
            raise RuntimeError("No se pudo generar el archivo de audio")
        log("listo", video_id, f"{result.stat().st_size/1e6:.1f} MB")
        return result


# ---------------------------------------------------------------- HTTP

class DualStackServer(ThreadingHTTPServer):
    """Escucha en IPv4 e IPv6 a la vez (localhost puede resolver a ::1)."""

    address_family = socket.AF_INET6
    daemon_threads = True

    def server_bind(self):
        try:
            self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        except OSError:
            pass
        super().server_bind()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = f"XSOUND/{APP_VERSION}"

    # silencio en consola para requests normales
    def log_message(self, fmt, *args):
        pass

    # -- helpers ------------------------------------------------------------
    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Methods", "GET,HEAD,OPTIONS")

    def _json(self, payload, status=HTTPStatus.OK):
        body = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self._cors()
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _error(self, message, status=HTTPStatus.INTERNAL_SERVER_ERROR):
        self._json({"error": str(message)}, status)

    def _redirect(self, url: str):
        self.send_response(HTTPStatus.FOUND)
        self.send_header("Location", url)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", "0")
        self._cors()
        self.end_headers()

    # -- rutas --------------------------------------------------------------
    def do_OPTIONS(self):
        self.send_response(HTTPStatus.NO_CONTENT)
        self._cors()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_HEAD(self):
        self.do_GET(head_only=True)

    def do_GET(self, head_only: bool = False):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        qs = urllib.parse.parse_qs(parsed.query)
        parts = [p for p in path.split("/") if p]

        try:
            if path == "/" or path == "/api/health":
                return self._json({
                    "ok": True,
                    "app": "XSOUND",
                    "version": APP_VERSION,
                    "ytdlp": yt_dlp.version.__version__,
                    "cache": str(CACHE_DIR),
                    "tracks": len(list(M4A_DIR.glob("*"))),
                })

            if parts[:2] == ["api", "search"]:
                q = (qs.get("q") or [""])[0].strip()
                if not q:
                    return self._error("Falta el parametro q", HTTPStatus.BAD_REQUEST)
                limit = int((qs.get("limit") or ["20"])[0])
                t0 = time.time()
                results = search_youtube(q, limit)
                log(f"search '{q}' -> {len(results)} ({time.time()-t0:.1f}s)")
                return self._json({"query": q, "results": results})

            if len(parts) == 3 and parts[:2] == ["api", "stream"]:
                video_id = parts[2]
                if not _VIDEO_ID_RE.match(video_id):
                    return self._error("id invalido", HTTPStatus.BAD_REQUEST)
                data = cached_stream(video_id)
                return self._redirect(data["url"])

            if len(parts) == 3 and parts[:2] == ["api", "track"]:
                video_id = parts[2]
                if not _VIDEO_ID_RE.match(video_id):
                    return self._error("id invalido", HTTPStatus.BAD_REQUEST)
                data = cached_stream(video_id)
                return self._json({k: v for k, v in data.items() if k != "url"})

            if len(parts) == 3 and parts[:2] == ["api", "audio"]:
                video_id = parts[2]
                if not _VIDEO_ID_RE.match(video_id):
                    return self._error("id invalido", HTTPStatus.BAD_REQUEST)
                file = download_m4a(video_id)
                return self._send_file(file, head_only=head_only,
                                       download_name=f"{video_id}.m4a")

            if len(parts) == 3 and parts[:2] == ["api", "cover"]:
                return self._redirect(best_thumbnail(parts[2]))

            return self._error("Ruta no encontrada", HTTPStatus.NOT_FOUND)

        except yt_dlp.utils.DownloadError as exc:
            return self._error(f"YouTube: {exc}", HTTPStatus.BAD_GATEWAY)
        except Exception as exc:  # noqa: BLE001
            log("ERROR", repr(exc))
            return self._error(exc)

    # -- envio de archivos con Range ---------------------------------------
    def _send_file(self, file: Path, head_only=False, download_name=None):
        size = file.stat().st_size
        ctype = mimetypes.guess_type(file.name)[0] or "audio/mp4"
        start, end = 0, size - 1
        status = HTTPStatus.OK

        rng = self.headers.get("Range")
        if rng:
            m = re.match(r"bytes=(\d*)-(\d*)", rng)
            if m:
                if m.group(1):
                    start = int(m.group(1))
                if m.group(2):
                    end = min(int(m.group(2)), size - 1)
                if start > end or start >= size:
                    self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.send_header("Content-Length", "0")
                    self._cors()
                    self.end_headers()
                    return
                status = HTTPStatus.PARTIAL_CONTENT

        length = end - start + 1
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "public, max-age=86400")
        if download_name:
            self.send_header("Content-Disposition", f'inline; filename="{download_name}"')
        if status == HTTPStatus.PARTIAL_CONTENT:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self._cors()
        self.end_headers()

        if head_only:
            return
        with open(file, "rb") as fh:
            fh.seek(start)
            remaining = length
            while remaining > 0:
                chunk = fh.read(min(256 * 1024, remaining))
                if not chunk:
                    break
                try:
                    self.wfile.write(chunk)
                except (BrokenPipeError, ConnectionResetError):
                    return
                remaining -= len(chunk)


def local_ips() -> list[str]:
    ips = set()
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("8.8.8.8", 80))
            ips.add(s.getsockname()[0])
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ips.add(info[4][0])
    except OSError:
        pass
    return sorted(i for i in ips if not i.startswith("127."))


def main():
    ap = argparse.ArgumentParser(description="XSOUND helper server")
    ap.add_argument("--host", default="::")
    ap.add_argument("--port", type=int, default=8321)
    args = ap.parse_args()

    if not shutil.which("ffmpeg"):
        log("AVISO: ffmpeg no esta instalado; la conversion a m4a fallara.")

    try:
        server = DualStackServer((args.host, args.port), Handler)
    except OSError:
        server = ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
        server.daemon_threads = True

    log(f"XSOUND server {APP_VERSION} listo (yt-dlp {yt_dlp.version.__version__})")
    log(f"cache: {CACHE_DIR}")
    for ip in local_ips():
        log(f"  ->  http://{ip}:{args.port}")
    log(f"  ->  http://localhost:{args.port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log("adios")


if __name__ == "__main__":
    main()
