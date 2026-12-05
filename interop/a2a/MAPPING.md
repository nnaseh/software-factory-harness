# A2A records to manager records

A2A names a Task, a Message, an Artifact, and a context id. This harness stores the same facts in JSON templates under [manager/templates](../../manager/templates/) and describes a platform switch in [HANDOFF.md](../../manager/HANDOFF.md). The field rules are in [CONTRACTS.md](../../manager/CONTRACTS.md).

Nothing in `interop/a2a/` is served or published. A context id here is a file id. It is not a hosted session. If a card were ever served, its well-known path would be `/.well-known/agent-card.json`. That path is not served.

## Task

An A2A Task has `id`, `contextId`, `status` (`state` plus an optional `message`), `history`, and `artifacts`.

| A2A | Manager file | Field |
| --- | --- | --- |
| Task.id | [task.json](../../manager/templates/task.json) | `id` |
| Task.contextId | [checkpoint.json](../../manager/templates/checkpoint.json) | `project_id` groups tasks. `active_tasks` lists the open task ids. |
| status.state | task.json | `status`. The enums differ. A2A uses submitted, working, completed, canceled, failed, and similar. The harness uses `planned`, `ready`, `running`, `blocked`, `in_review`, `accepted`, `accepted_with_gaps`, `failed`, and `cancelled`. Do not copy one enum into the other field. |
| status.message | task.json and [handoff.json](../../manager/templates/handoff.json) | The latest worker return is a handoff. `task.next_action` is the recovery line, not a chat transcript. |
| history | task.json | `attempts[]` (`number`, `episode_id`, `started_at`, `ended_at`, `outcome`, `evidence`). [HANDOFF.md](../../manager/HANDOFF.md) says a platform switch does not transfer chat history. |
| artifacts | task.json | `evidence` is an array of paths. Each path points at an evidence record. |
| metadata.role | task.json | `role` (`explorer`, `implementer`, `reviewer`, `verifier`) |
| metadata.owner | task.json | `owner` |
| parts that name files the worker may write | task.json | `owned_paths`. Empty means read-only. |
| parts that name inputs | task.json | `inputs[]` with `path`, `revision`, and `sha256` |

`task.review` is the harness review block (`reviewer_id`, `independent`, `verdict`, `evidence`). It is not an A2A status.

## Message

An A2A Message has `messageId`, `role` (`user` or `agent`), `parts`, `taskId`, and `contextId`.

The user message is the assignment. Its facts live on the task: `goal`, `inputs`, `owned_paths`, `acceptance_criteria`, and `resource_limits`.

The agent message is [handoff.json](../../manager/templates/handoff.json), the worker's return.

| A2A Message | handoff.json |
| --- | --- |
| messageId | `id` |
| taskId | `task_id` |
| contextId | the checkpoint `project_id` for the project the task belongs to |
| role `agent` | `worker.platform`, `worker.id`, `worker.invocation_ref` |
| parts text | `next_action`, `assumptions`, `blockers` |
| parts data | `status`, `checks`, `shared_requests` |
| parts file | `outputs[]` revision entries (`path`, `revision`, `sha256`) |

A passing handoff (`status` `PASS`) is still a worker claim. [CONTRACTS.md](../../manager/CONTRACTS.md) says the manager inspects it before the task can become `accepted`.

[HANDOFF.md](../../manager/HANDOFF.md) is the procedure for moving that context to another platform. It is not the Message schema. The outgoing chat updates the checkpoint and stops assigning work. The receiving chat reads the checkpoint, the adapter, and the linked records. Native worker sessions are not transferred.

## Artifact

An A2A Artifact has `artifactId`, `name`, `description`, and `parts`.

| A2A Artifact | [evidence.json](../../manager/templates/evidence.json) |
| --- | --- |
| artifactId | `id` |
| task link | `task_id` |
| name | `gate` (`tool_qualification`, `product_validation`, or `acceptance`) |
| description | `method` |
| parts data | `checks[]`, `metrics[]`, `kind_categories` |
| parts file | `outputs[]`, `input_revisions[]`, and `proofs` paths. Cite a proof by path. Do not embed the proof. |
| metadata status | `status` (`PASS`, `PARTIAL`, `FAIL`, `BLOCKED`, `NOT_RUN`) |
| metadata limits | `limitations` |
| metadata time | `created_at` |

## Context

A2A groups tasks with `contextId`. The harness group is the checkpoint.

| A2A context | [checkpoint.json](../../manager/templates/checkpoint.json) |
| --- | --- |
| context record id | `id` |
| contextId for the project | `project_id` |
| tasks in the context | `active_tasks` |
| decisions inside the context | `decisions` |
| blocked work | `blockers` |
| what to do next | `next_actions` |
| failed tries | `failure_episodes[]` (`id`, `task_id`, `attempt_count`, `status`, `evidence`) |
| when it was written | `updated_at` |
| where the authoritative files are | `authority` |

Resume from the checkpoint and the current files, as [HANDOFF.md](../../manager/HANDOFF.md) requires. A checkpoint does not prove that writers are idle. Confirm that before editing.

## What is not mapped

A2A push notifications, streaming subscriptions, and authenticated extended cards have no harness record. Card `capabilities` for those are false. Security schemes are omitted because these cards are not served.
