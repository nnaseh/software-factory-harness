---
name: structured-extract
description: "Ground class-and-span extracts in a local text file, with character offsets. Use when a note, log, or spec needs exact substrings. Skip for an ordinary summary."
disable-model-invocation: true
---

# Structured extract

`extract.py` reads a text file and a JSON spec, asks a local model for spans, and keeps a span only when `extraction_text` is an exact substring of the source. Each kept span has `extraction_class`, `extraction_text`, `start`, and `end` (Python character offsets). Spans that are not in the source are dropped from `extractions` and listed under `ungrounded`.

The spec is one object:

```json
{
  "prompt_description": "People named in the note",
  "examples": [
    {
      "text": "Ada met Bob.",
      "extractions": [
        { "extraction_class": "person", "extraction_text": "Ada" }
      ]
    }
  ]
}
```

Default command, from the repo root:

```bash
python3 skills/structured-extract/extract.py \
  --text note.txt \
  --spec spec.json \
  --model llama3.2
```

The model name comes from `--model` or from `HARNESS_EXTRACT_MODEL`. The default transport is `http://localhost:11434/api/chat` (Ollama `/api/chat`, `stream` false, `format` json). `--transport` may be another URL only when the host is `localhost`, `127.0.0.1`, or `::1`. Any other host is refused before a request is sent. The script does not read API keys or credential files.

`--backend fake --response reply.json` skips the network and grounds the JSON in that file. Tests inject a `post` function into `ollama_items` the same way.

`--backend langextract` imports `langextract` and calls it. The harness does not install that package, and this path is not tested here. When the import fails, the script tells the owner to run this outside the harness:

```bash
python3 -m pip install langextract
```

That backend can call a hosted model. Do not pass it unless you mean to. The shape follows Google langextract (extraction class, exact text, grounded offsets). See [CREDITS.md](../CREDITS.md). Live Ollama and live langextract are not part of `factory/checks.sh`.
