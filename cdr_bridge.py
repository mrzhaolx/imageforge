# -*- coding: utf-8 -*-
"""
ImageForge 矢量格式转换引擎（本地服务）
使用 GitHub 开源项目 tracedraw/tracedraw 的 tracedraw-cli.exe 原生读写矢量文件：
  输入 .cdr/.cmx/.tdraw/.svg/.pdf/.ai/.eps/.ps/.prn/.dxf/.psd/.emf/.wmf/.plt/.txt/.rtf/.docx
  输出 .cdr(v7~v27)/.svg/.pdf/.eps/.dxf/.png/.psd/.emf/.wmf/.html/.tdraw/.ps/.prn/.plt
不依赖本机是否安装 CorelDRAW。仅监听 127.0.0.1，文件全部在本机处理，不上传。
"""
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 17865
MIN_VERSION = 7
MAX_VERSION = 27
ENGINE_NAME = "TraceDraw v0.63.0"

VERSIONS = [
    (7,  "CorelDRAW 7"), (8,  "CorelDRAW 8"), (9,  "CorelDRAW 9"),
    (10, "CorelDRAW 10"), (11, "CorelDRAW 11"), (12, "CorelDRAW 12"),
    (13, "CorelDRAW X3 (v13)"), (14, "CorelDRAW X4 (v14)"),
    (15, "CorelDRAW X5 (v15)"), (16, "CorelDRAW X6 (v16)"),
    (17, "CorelDRAW X7 (v17)"), (18, "CorelDRAW X8 (v18)"),
    (19, "CorelDRAW 2019 (v19)"), (20, "CorelDRAW 2020 (v20)"),
    (21, "CorelDRAW 2021 (v21)"), (22, "CorelDRAW 2022 (v22)"),
    (23, "CorelDRAW 2023 (v23)"), (24, "CorelDRAW 2024 (v24)"),
    (25, "CorelDRAW 2025 (v25)"), (26, "CorelDRAW 2026 (v26)"),
    (27, "CorelDRAW 2027 (v27)"),
]
VALID_VERSIONS = {v for v, _ in VERSIONS}

OUTPUT_FORMATS = [
    ("cdr",   "CDR 矢量（可指定低版本）", "application/x-cdr"),
    ("svg",   "SVG 矢量", "image/svg+xml"),
    ("pdf",   "PDF 文档", "application/pdf"),
    ("eps",   "EPS 印刷", "application/postscript"),
    ("dxf",   "DXF 工程图", "application/dxf"),
    ("png",   "PNG 图片", "image/png"),
    ("psd",   "PSD 分层", "image/vnd.adobe.photoshop"),
    ("emf",   "EMF 矢量", "image/x-emf"),
    ("wmf",   "WMF 矢量", "image/x-wmf"),
    ("html",  "HTML 预览", "text/html"),
    ("tdraw", "TDraw 原生", "application/x-tdraw"),
    ("ps",    "PostScript", "application/postscript"),
    ("prn",   "PRN 打印", "application/octet-stream"),
    ("plt",   "HPGL / PLT", "application/octet-stream"),
]
FORMAT_MAP = {fid: (label, mime) for fid, label, mime in OUTPUT_FORMATS}
INPUT_EXTS = [".cdr", ".cmx", ".tdraw", ".svg", ".pdf", ".ai", ".eps",
              ".ps", ".prn", ".dxf", ".psd", ".emf", ".wmf", ".plt",
              ".txt", ".rtf", ".docx"]
MAX_FILES = 60
MAX_FILE_BYTES = 80 * 1024 * 1024
CLI_TIMEOUT = 180


def find_cli():
    env = os.environ.get("TRACEDRAW_CLI")
    if env and os.path.isfile(env):
        return env
    here = os.path.dirname(os.path.abspath(__file__))
    for rel in ("tracedraw/tracedraw-cli.exe", "tracedraw-cli.exe"):
        p = os.path.join(here, rel)
        if os.path.isfile(p):
            return p
    return ""


CLI = find_cli()
_used_lock = threading.Lock()
_used = set()


def engine_ok():
    return bool(CLI) and os.path.isfile(CLI)


def safe_out_name(name, target_format, target_version, idx):
    origin = os.path.basename(name or ("file_%d" % (idx + 1)))
    stem = os.path.splitext(origin)[0]
    stem = re.sub(r"_v\d{1,2}$", "", stem)
    stem = re.sub(r'[\\/:*?"<>|]', "_", stem) or "drawing"
    candidate = ("%s_v%d.cdr" % (stem, target_version)) if target_format == "cdr" \
        else ("%s.%s" % (stem, target_format))
    with _used_lock:
        if candidate == origin or candidate in _used:
            k = 2
            while candidate in _used or candidate == origin:
                candidate = ("%s_v%d_%d.cdr" % (stem, target_version, k)) if target_format == "cdr" \
                    else ("%s_%d.%s" % (stem, k, target_format))
                k += 1
        _used.add(candidate)
    return candidate


def clean_stderr(err):
    lines = [ln.strip() for ln in (err or "").splitlines()
             if ln.strip() and "WARN" not in ln and "fontdb" not in ln]
    return " | ".join(lines[-2:])[:260]


def verify_output(path, fmt, version):
    """核对输出文件格式（及 CDR 版本号），防止返回错误或空文件。"""
    with open(path, "rb") as fp:
        head = fp.read(512)
    if not head:
        return False
    if fmt == "cdr":
        if 7 <= version <= 14:
            return ("CDR%d" % version).encode("ascii") in head[:24]
        return head[:2] == b"PK"
    if fmt == "svg":
        return b"<svg" in head or b"<?xml" in head
    if fmt == "pdf":
        return head.startswith(b"%PDF")
    if fmt in ("eps", "ps"):
        return head.startswith(b"%!PS")
    if fmt == "png":
        return head.startswith(b"\x89PNG\r\n\x1a\n")
    if fmt == "psd":
        return head.startswith(b"8BPS")
    if fmt == "dxf":
        return b"SECTION" in head or b"ENTITIES" in head
    if fmt == "html":
        return b"<" in head
    if fmt == "emf":
        return len(head) >= 44 and head[40:44] in (b" EMF", b"EMF+")
    return True


def convert_one(args):
    idx, f, target_format, target_version, dpi, page, tmp = args
    name = os.path.basename(f.get("name") or ("file_%d.cdr" % (idx + 1)))
    out_name = safe_out_name(name, target_format, target_version, idx)
    ext = re.sub(r"[^A-Za-z0-9.]", "", os.path.splitext(name)[1]).lower()[:10]
    src = os.path.join(tmp, "in_%d%s" % (idx, ext))
    dst = os.path.join(tmp, "out_%d.%s" % (idx, target_format))
    item = {"name": name, "outName": out_name, "ok": False,
            "data": "", "size": 0, "format": target_format, "error": ""}
    try:
        raw = base64.b64decode(f.get("data", ""), validate=True)
        if not raw:
            raise ValueError("文件内容为空")
        if len(raw) > MAX_FILE_BYTES:
            raise ValueError("单个文件超过 80 MB 限制")
        with open(src, "wb") as fp:
            fp.write(raw)

        env = os.environ.copy()
        if target_format == "cdr":
            env["TRACEDRAW_CDR_VERSION"] = str(target_version)
        if dpi:
            env["TRACEDRAW_DPI"] = str(dpi)
        if page and page > 1:
            env["TRACEDRAW_PAGE"] = str(page)
        proc = subprocess.run(
            [CLI, "convert", src, dst],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            timeout=CLI_TIMEOUT,
        )
        if proc.returncode != 0 or not os.path.isfile(dst) or os.path.getsize(dst) == 0:
            msg = clean_stderr(proc.stderr.decode("utf-8", "replace")) or \
                  proc.stdout.decode("utf-8", "replace").strip() or \
                  "tracedraw-cli 退出码 %d" % proc.returncode
            raise RuntimeError(msg)
        if not verify_output(dst, target_format, target_version):
            raise RuntimeError("输出文件不是有效的 %s 格式" % target_format.upper())
        with open(dst, "rb") as fp:
            item["data"] = base64.b64encode(fp.read()).decode("ascii")
        item["size"] = os.path.getsize(dst)
        item["ok"] = True
    except Exception as e:
        item["error"] = str(e)[:300]
    return item


def do_convert(files, target_format, target_version, dpi, page):
    if target_format not in FORMAT_MAP:
        raise ValueError("不支持的目标格式 %s" % target_format)
    if target_format == "cdr" and target_version not in VALID_VERSIONS:
        raise ValueError("不支持的 CDR 目标版本 v%s" % target_version)
    if not engine_ok():
        raise RuntimeError("找不到 tracedraw-cli.exe，请确认 tracedraw 目录与本程序在同一目录")
    tmp = tempfile.mkdtemp(prefix="imageforge_vec_")
    _used.clear()
    try:
        jobs = [(i, f, target_format, target_version, dpi, page, tmp)
                for i, f in enumerate(files)]
        with ThreadPoolExecutor(max_workers=2) as pool:
            return list(pool.map(convert_one, jobs))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("[cdr_bridge] " + (fmt % args) + "\n")

    def cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Max-Age", "86400")

    def send_json(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.cors()
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.cors()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        path = self.path.split("?")[0]
        if path in ("/status", "/api/status"):
            ok = engine_ok()
            self.send_json({
                "online": ok,
                "engine": ENGINE_NAME,
                "corelVersion": ENGINE_NAME if ok else "tracedraw-cli 未找到",
                "minVersion": MIN_VERSION,
                "maxVersion": MAX_VERSION,
                "versions": [{"v": v, "label": label} for v, label in VERSIONS],
                "outputFormats": [{"id": fid, "label": label, "mime": mime}
                                  for fid, label, mime in OUTPUT_FORMATS],
                "inputExts": INPUT_EXTS,
                "error": "" if ok else "找不到 tracedraw/tracedraw-cli.exe",
            })
            return
        if path in ("/", "/index.html"):
            here = os.path.dirname(os.path.abspath(__file__))
            page = os.path.join(here, "ImageForge.html")
            if os.path.exists(page):
                with open(page, "rb") as fp:
                    body = fp.read()
                self.send_response(200)
                self.cors()
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
        self.send_json({"error": "not found"}, 404)

    def do_POST(self):
        if self.path.split("?")[0] not in ("/convert", "/api/convert"):
            self.send_json({"error": "not found"}, 404)
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
            files = payload.get("files", [])
            fmt = str(payload.get("targetFormat", "cdr")).lower()
            ver = int(payload.get("targetVersion", 9))
            dpi = int(payload.get("dpi") or 0)
            page = int(payload.get("page") or 1)
            if not isinstance(files, list) or not files or len(files) > MAX_FILES:
                raise ValueError("文件数量需在 1~%d 之间" % MAX_FILES)
            if fmt not in FORMAT_MAP:
                raise ValueError("不支持的目标格式 %s" % fmt)
            if dpi and (dpi < 36 or dpi > 2400):
                raise ValueError("DPI 需在 36~2400 之间")
            if page < 1 or page > 999:
                raise ValueError("页码需在 1~999 之间")
            results = do_convert(files, fmt, ver, dpi, page)
            self.send_json({"ok": True, "results": results})
        except Exception as e:
            self.send_json({"ok": False, "error": str(e)}, 400)


def main():
    try:
        srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    except OSError as e:
        print("端口 %d 已被占用或无法监听：%s" % (PORT, e))
        return
    print("ImageForge 矢量转换引擎已启动 (TraceDraw): http://127.0.0.1:%d/" % PORT, flush=True)
    if not engine_ok():
        print("警告：未找到 tracedraw/tracedraw-cli.exe", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()


if __name__ == "__main__":
    main()
