# Codex telemetry overrides

Codex has no environment-variable opt-out. `factory/bin/swarm` does not launch Codex, so these flags are not on a worker argv.

Documented CLI form. Not live-tested:

```text
-c analytics.enabled=false -c otel.exporter="none" -c otel.trace_exporter="none" -c otel.metrics_exporter="none"
```

Project-level `.codex/config.toml` cannot set `otel` (documented). A user-level config or these `-c` flags are required. This package does not write user-level config.

Status: documented, not live-tested. Named sources: learn.chatgpt.com config-advanced/config-sample, and codex-rs types.rs.
