# Antigravity adapter

Use the current manager conversation. Read [worker.md](../../skills/factory-mode/worker.md) and [factory-mode](../../skills/factory-mode/SKILL.md) first, then [CORE.md](../CORE.md) and the target project's instruction files before assigning work. Workers inherit that same worker file and the playbook their role names. This adapter binds the Google consumer CLI `agy` (version 1.5.14). It does not add the Gemini CLI.

For platform switches and chat resumes, follow [HANDOFF.md](../HANDOFF.md) before dispatching work. Read the deployed bundle and the current checkpoint. Keep old worker ids as evidence.

## Activate

1. Identify the target project root and the absolute `manager_root`: the directory containing `CORE.md`, `roles/`, and `templates/`. Its default deployed location is `<project-root>/.engineering-manager`; this source repository stores it at `manager/`. Preserve the project's existing instruction files.
2. The owner signs in to `agy` with a Google account outside the harness. That sign-in is the owner's OAuth flow. The harness never reads `agy` credentials or the OS keyring, and it never starts the sign-in.
3. Do not put an `agy` worker in the default `factory/config.json`. A project that wants the optional third swarm worker adds it only after `grok` and `claude`, with role strings that match a safe token (`[a-z][a-z0-9._-]{0,40}`). Those strings do not have to be `opus`, `sonnet`, and `haiku`. Example, not enabled here:

```json
"agy": {
  "roles": { "manager": "agy-plan", "implement": "agy-plan", "review": "agy-plan" }
}
```

4. Launch through [swarm](../../factory/bin/swarm) or an equivalent process whose working directory is the task worktree. `agy` has no `--cwd` flag. The process working directory is the worktree.

Do not edit user-wide configuration, enable elevated permissions, or launch a second manager from this adapter.

## Native bindings

Verified flags for `agy` 1.5.14, from `agy --help`. The launcher sets only the ones in the argv below. Live `agy` execution is not tested.

| Flag | Harness use |
| --- | --- |
| `--print`, `-p` | One non-interactive prompt. |
| `--output-format` | `text`, `json`, or `stream-json`. Swarm records `text`. |
| `--mode` | `plan` only. `accept-edits` and `auto` are edit modes. |
| `--model` | Optional on the CLI. Swarm does not set it. |
| `--effort` | `low` through `max`. Swarm does not set it. |
| `--add-dir`, `--project`, `--sandbox`, `--json-schema`, `--settings` | Present on the CLI. Swarm does not set them. |
| `--continue`, `--conversation` | Present on the CLI. Swarm does not set them. |
| `--dangerously-skip-permissions` | Forbidden. Never pass it. It is not an allowed mode. |

Swarm argv is `[agy, "--print", prompt, "--mode", "plan", "--output-format", "text"]`. The child process working directory is the worktree. There is no `--cwd` argument.

## Delegate and collect

Every assignment includes the absolute project and manager paths, task record, role, allowed files, prohibited and shared files, input revisions, resource reservation, acceptance checks, handoff format, and retry budget. `agy` in this harness is a read-only second opinion: explore, review, or research in `--mode plan`. It does not receive implementer write scope until the owner approves an edit mode outside this package.

The manager records the command, the worktree, and the log. A successful process start is not completion. Collect the text output and reconcile the canonical task record before reporting. A reviewer still has to be a different runtime identity from the implementer. Serial self-checking does not satisfy independent review.

Install bundled skills only through [SKILLS.md](../SKILLS.md) when the owner is onboarding a project. This adapter does not install a CLI and does not copy a custom-agent directory.

## Limits

- Harness workers may run `agy` only with `--mode plan`.
- `--mode accept-edits` and `--mode auto` are forbidden until the owner approves them. The swarm launcher rejects both, including `--mode=<mode>`.
- Any argument containing `--dangerously` is rejected, which covers `--dangerously-skip-permissions`. Do not document that flag as allowed and do not pass it.
- Sign-in stays a Google account action the owner performs outside the harness. The launcher does not accept a provider credential.
- The Gemini CLI is not a worker and has no adapter here.

## Telemetry

"Enable Telemetry" is saved with the Google account. The owner turns it off once, in an interactive `agy /config` session. The official settings page gives that toggle no `settings.json` key. This harness does not write an agy settings file. `--disable_telemetry` is not in `agy --help` here, and the launcher does not pass it.

Status: UNVERIFIED. That toggle is an owner action. `factory/config.json` does not list an agy worker. agy stays off by default until the owner confirms Enable Telemetry is off.

## Qualification

Before claiming this adapter operational in a target environment, the owner has to run `agy` in `--mode plan` against a harmless read and keep the log. This package does not do that. Record the result as `NOT_RUN` until that log exists. Package checks do not qualify a live client.

Usage notes for the CLI are at [the install docs](https://antigravity.google/docs/install/). Nothing from that page is copied here. Recheck `agy --help` when the client changes.
