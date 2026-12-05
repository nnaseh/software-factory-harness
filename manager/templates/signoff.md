# Human sign-off

Copy [signoff.json](signoff.json) next to the task record and set `template` to `false`. A worker may fill the request. Only a person fills `decided_by`.

| Field | Who writes it |
| --- | --- |
| request_id | Worker. Stable id for this request. |
| requested_by | Worker. Which role asked. |
| summary | Worker. What the person is deciding. |
| risk | Worker. What goes wrong if the decision is wrong. |
| evidence | Worker. Paths to records already on disk. |
| options | Worker. The choices, including doing nothing. |
| decision | Person. The option they picked. Empty until then. |
| decided_by | Person only. Empty in the template. The harness never sets it. |
| decided_at | Person. ISO 8601 time with a timezone. |
| notes | Person. Short reason. |

Leave `decided_by` empty until that person has decided. An empty `decided_by` means there is no decision.
