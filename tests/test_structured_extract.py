"""Grounded extraction against a local stub. No real Ollama and no package install."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import socketserver
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "skills" / "structured-extract" / "extract.py"
spec = importlib.util.spec_from_file_location("structured_extract", SCRIPT)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

SOURCE = "The red fox sat."
SPEC = {
    "prompt_description": "Animals",
    "examples": [
        {
            "text": "A cat sat.",
            "extractions": [{"extraction_class": "animal", "extraction_text": "cat"}],
        }
    ],
}
errors = []


def check(condition, message):
    if not condition:
        errors.append(message)


class LocalServer(ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer.server_bind calls getfqdn, which waits on DNS. Skip that.
        socketserver.TCPServer.server_bind(self)
        self.server_name = "127.0.0.1"
        self.server_port = self.server_address[1]


class Handler(BaseHTTPRequestHandler):
    seen = None

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length)
        Handler.seen = raw
        content = json.dumps({
            "extractions": [
                {"extraction_class": "animal", "extraction_text": "red fox"},
                {"extraction_class": "animal", "extraction_text": "blue whale"},
            ]
        })
        payload = json.dumps({"message": {"role": "assistant", "content": content}}).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, fmt, *args):
        return


class ProxyHandler(BaseHTTPRequestHandler):
    hits = []

    def _any(self):
        ProxyHandler.hits.append(self.path)
        self.send_response(502)
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_GET = do_POST = do_CONNECT = _any

    def log_message(self, fmt, *args):
        return


def run_cli(tmp, extra, env=None):
    text = tmp / "source.txt"
    spec_path = tmp / "spec.json"
    text.write_text(SOURCE, encoding="utf-8")
    spec_path.write_text(json.dumps(SPEC), encoding="utf-8")
    return subprocess.run(
        [sys.executable, str(SCRIPT), "--text", str(text), "--spec", str(spec_path), *extra],
        capture_output=True,
        text=True,
        env=env,
    )


server = LocalServer(("127.0.0.1", 0), Handler)
port = server.server_address[1]
threading.Thread(target=server.serve_forever, daemon=True).start()
tmp = Path(tempfile.mkdtemp(prefix="factory-harness-extract."))
try:
    proc = run_cli(tmp, ["--model", "fixture", "--transport", f"http://127.0.0.1:{port}/api/chat"])
    check(proc.returncode == 0, f"stub call failed: {proc.stderr}")
    if proc.returncode == 0:
        body = json.loads(proc.stdout)
        check(body["extractions"] == [{
            "extraction_class": "animal",
            "extraction_text": "red fox",
            "start": 4,
            "end": 11,
            "grounded": True,
        }], f"grounded span: {body}")
        check(len(body["ungrounded"]) == 1, f"ungrounded: {body}")
        check(body["ungrounded"][0]["extraction_text"] == "blue whale", f"flag: {body}")
        check("red fox" not in json.dumps(body["ungrounded"]), "grounded span was also flagged")
    seen = json.loads(Handler.seen or b"{}")
    check(seen.get("stream") is False, f"stream flag: {seen}")
    check(seen.get("format") == "json", f"format flag: {seen}")
    check(seen.get("model") == "fixture", f"model: {seen}")

    # A proxy in the environment must not receive the localhost request.
    proxy = LocalServer(("127.0.0.1", 0), ProxyHandler)
    threading.Thread(target=proxy.serve_forever, daemon=True).start()
    try:
        proxy_url = f"http://127.0.0.1:{proxy.server_address[1]}"
        env = {k: v for k, v in os.environ.items() if k.lower() != "no_proxy"}
        for name in ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy"):
            env[name] = proxy_url
        Handler.seen = None
        proc = run_cli(tmp, ["--model", "fixture", "--transport", f"http://127.0.0.1:{port}/api/chat"], env=env)
        check(proc.returncode == 0, f"proxied call failed: {proc.stderr}")
        check(Handler.seen is not None, "endpoint was not reached with a proxy set")
        check(ProxyHandler.hits == [], f"proxy received the request: {ProxyHandler.hits}")
    finally:
        proxy.server_close()
finally:
    server.server_close()

kept, dropped = mod.ground(SOURCE, [
    {"extraction_class": "animal", "extraction_text": "red fox", "start": 0, "end": 1},
    {"extraction_class": "animal", "extraction_text": "blue whale"},
])
check(kept[0]["start"] == 4 and kept[0]["end"] == 11, f"recomputed offsets: {kept}")
check(dropped[0]["grounded"] is False, f"ungrounded flag: {dropped}")

posted = {}


def inject(url, body):
    posted["url"] = url
    posted["body"] = body
    return {"message": {"content": json.dumps({"extractions": [
        {"extraction_class": "animal", "extraction_text": "fox"},
    ]})}}


result = mod.extract(SOURCE, SPEC, "ollama", "fixture", "http://127.0.0.1:9/api/chat", post=inject)
check(result["extractions"][0]["extraction_text"] == "fox", f"inject: {result}")
check(posted["body"]["stream"] is False, "inject did not send stream false")
check("9" in posted["url"], "inject did not see the transport")

refused = run_cli(tmp, ["--model", "fixture", "--transport", "http://example.com/api/chat"])
check(refused.returncode != 0, "non-localhost URL was accepted")
check("non-localhost" in refused.stderr, f"refusal message: {refused.stderr}")
check(Handler.seen is not None, "stub was never contacted")

try:
    mod.refuse_nonlocal("http://example.com/api/chat")
    check(False, "refuse_nonlocal returned")
except SystemExit as exc:
    check(exc.code == 1, f"refuse code: {exc.code}")

shutil.rmtree(tmp, ignore_errors=True)

if errors:
    raise SystemExit("FAIL:\n" + "\n".join(errors))
print("PASS: grounded extract, local stub, proxy bypass, non-localhost refusal")
