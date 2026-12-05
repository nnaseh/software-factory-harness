#!/usr/bin/env python3
"""Ground structured extracts in a local text file. Stdlib by default.

Default model transport is Ollama on localhost. A non-localhost URL is refused.
--backend langextract is used only when that flag is passed and the import works.
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

DEFAULT_URL = "http://localhost:11434/api/chat"
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}
# Names that select a hosted langextract provider. This backend refuses them.
CLOUD_MODEL = re.compile(r"gemini|gpt-|openai|vertex|claude|palm|anthropic", re.IGNORECASE)
LANGEXTRACT_INSTALL = (
    "extract: langextract is not installed. The owner can install it outside the harness "
    "with: python3 -m pip install langextract. The harness does not install it."
)


def die(msg, code=1):
    print(f"extract: {msg}", file=sys.stderr)
    raise SystemExit(code)


def refuse_nonlocal(url):
    parsed = urlparse(url)
    if parsed.scheme not in {"http", "https"}:
        die(f"refusing URL scheme {parsed.scheme!r}")
    if parsed.username or parsed.password:
        die("refusing URL with userinfo")
    host = (parsed.hostname or "").lower()
    if host not in LOCAL_HOSTS:
        die(f"refusing non-localhost host {host!r}")
    return url


def parse_model_json(content):
    if not isinstance(content, str):
        data = content
    else:
        text = content.strip()
        if text.startswith("```"):
            lines = text.splitlines()
            if lines and lines[0].startswith("```"):
                lines = lines[1:]
            if lines and lines[-1].startswith("```"):
                lines = lines[:-1]
            text = "\n".join(lines).strip()
        try:
            data = json.loads(text)
        except json.JSONDecodeError as exc:
            die(f"model JSON is invalid: {exc}")
    if isinstance(data, list):
        return data
    if isinstance(data, dict) and isinstance(data.get("extractions"), list):
        return data["extractions"]
    die("model JSON has no extractions array")


def ground(source, items):
    """Return (extractions, ungrounded). Offsets are Python character indexes."""
    extractions = []
    ungrounded = []
    cursor = 0
    if not isinstance(items, list):
        die("extractions must be an array")
    for item in items:
        if not isinstance(item, dict):
            ungrounded.append({"grounded": False, "reason": "item is not an object"})
            continue
        kind = item.get("extraction_class")
        text = item.get("extraction_text")
        if not isinstance(kind, str) or not kind.strip() or not isinstance(text, str) or not text:
            ungrounded.append({
                "extraction_class": kind if isinstance(kind, str) else "",
                "extraction_text": text if isinstance(text, str) else "",
                "grounded": False,
                "reason": "missing extraction_class or extraction_text",
            })
            continue
        start = source.find(text, cursor)
        if start < 0:
            start = source.find(text)
        if start < 0:
            ungrounded.append({
                "extraction_class": kind,
                "extraction_text": text,
                "grounded": False,
                "reason": "text not in source",
            })
            continue
        extractions.append({
            "extraction_class": kind,
            "extraction_text": text,
            "start": start,
            "end": start + len(text),
            "grounded": True,
        })
        cursor = start + len(text)
    return extractions, ungrounded


def prompt_for(spec, source):
    examples = spec.get("examples") or []
    return (
        "Extract spans that appear verbatim in the source. "
        "Reply with one JSON object and an extractions array. "
        "Each item has extraction_class and extraction_text. "
        "extraction_text must be an exact substring of the source.\n\n"
        f"Description:\n{spec.get('prompt_description') or ''}\n\n"
        f"Examples:\n{json.dumps(examples, ensure_ascii=False)}\n\n"
        f"Source:\n{source}\n"
    )


def post_json(url, body):
    refuse_nonlocal(url)
    raw = json.dumps(body).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=raw,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            payload = response.read().decode("utf-8")
    except urllib.error.URLError as exc:
        die(f"local model request failed: {exc.reason}")
    try:
        return json.loads(payload)
    except json.JSONDecodeError as exc:
        die(f"local model response is not JSON: {exc}")


def ollama_items(source, spec, model, url, post=post_json):
    refuse_nonlocal(url)
    body = {
        "model": model,
        "messages": [{"role": "user", "content": prompt_for(spec, source)}],
        "stream": False,
        "format": "json",
    }
    payload = post(url, body)
    if not isinstance(payload, dict):
        die("local model response must be an object")
    message = payload.get("message")
    if not isinstance(message, dict) or "content" not in message:
        die("local model response has no message.content")
    return parse_model_json(message["content"])


def ollama_origin(url):
    """Server origin for a localhost Ollama URL. The path is not forwarded."""
    refused = refuse_nonlocal(url)
    parsed = urlparse(refused)
    host = parsed.hostname or ""
    if ":" in host:
        host = f"[{host}]"
    port = f":{parsed.port}" if parsed.port else ""
    return f"{parsed.scheme}://{host}{port}"


def langextract_items(source, spec, model, url):
    if not isinstance(model, str) or not model.strip() or CLOUD_MODEL.search(model):
        die("langextract backend is local Ollama only")
    origin = ollama_origin(url)
    try:
        import langextract as lx
    except ImportError:
        die(LANGEXTRACT_INSTALL)
    examples = []
    for example in spec.get("examples") or []:
        extracted = []
        for item in example.get("extractions") or []:
            extracted.append(lx.data.Extraction(
                extraction_class=item.get("extraction_class") or "",
                extraction_text=item.get("extraction_text") or "",
            ))
        examples.append(lx.data.ExampleData(text=example.get("text") or "", extractions=extracted))
    try:
        result = lx.extract(
            text_or_documents=source,
            prompt_description=spec.get("prompt_description") or "",
            examples=examples,
            config=lx.factory.ModelConfig(
                model_id=model,
                provider="OllamaLanguageModel",
                provider_kwargs={"model_url": origin},
            ),
        )
    except Exception as exc:
        die(f"langextract failed: {exc}")
    docs = result if isinstance(result, list) else [result]
    items = []
    for doc in docs:
        found = getattr(doc, "extractions", None)
        if found is None and isinstance(doc, dict):
            found = doc.get("extractions")
        for item in found or []:
            if isinstance(item, dict):
                items.append(item)
            else:
                items.append({
                    "extraction_class": getattr(item, "extraction_class", ""),
                    "extraction_text": getattr(item, "extraction_text", ""),
                })
    return items


def fake_items(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        die(f"fake response: {exc}")
    if isinstance(data, dict) and isinstance(data.get("message"), dict):
        return parse_model_json(data["message"].get("content"))
    return parse_model_json(data if isinstance(data, str) else json.dumps(data))


def extract(source, spec, backend, model, url, post=post_json, fake_path=None):
    if not isinstance(spec, dict):
        die("spec must be an object")
    if backend == "fake":
        if not fake_path:
            die("fake backend needs --response")
        items = fake_items(fake_path)
    elif backend == "langextract":
        if not model:
            die("set --model or HARNESS_EXTRACT_MODEL")
        items = langextract_items(source, spec, model, url)
    elif backend == "ollama":
        if not model:
            die("set --model or HARNESS_EXTRACT_MODEL")
        items = ollama_items(source, spec, model, url, post=post)
    else:
        die(f"unknown backend {backend}")
    extractions, ungrounded = ground(source, items)
    return {"extractions": extractions, "ungrounded": ungrounded}


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--text", required=True, type=Path)
    parser.add_argument("--spec", required=True, type=Path)
    parser.add_argument("--backend", choices=("ollama", "fake", "langextract"), default="ollama")
    parser.add_argument("--model", default=os.environ.get("HARNESS_EXTRACT_MODEL"))
    parser.add_argument("--transport", default=DEFAULT_URL)
    parser.add_argument("--response", type=Path, help="JSON payload for --backend fake")
    args = parser.parse_args(argv)
    try:
        source = args.text.read_text(encoding="utf-8")
        spec = json.loads(args.spec.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        die(str(exc))
    if args.backend in {"ollama", "langextract"}:
        refuse_nonlocal(args.transport)
    result = extract(
        source,
        spec,
        args.backend,
        args.model,
        args.transport,
        fake_path=args.response,
    )
    json.dump(result, sys.stdout, indent=2)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
