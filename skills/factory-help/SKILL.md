---
name: factory-help
description: Guides users through factory-skills setup, /factory-mode, and picking the skill, playbook, or principle for a task. Type /factory-help with a question.
disable-model-invocation: true
---

Harness: do not merge, do not push, and do not pass auto-approve flags. Cursor subagents with per-role models, Custom Modes, Bugbot, Automations, /loop, and cloud agents are skipped outside Cursor. Claude Code delegates with `--agents`. Grok runs `~/.grok/bin/grok -p "<task>" --cwd <worktree>`.

# Factory help

Answer the user's question about factory-skills, hand them a prompt they can send, and link the file the answer came from. For a help question, don't start the work. The user asked how, and a factory-skills run spends real tokens, so let them send the prompt.

A message that asks for work, such as "use factory-skills to fix this bug", is not a help question. Read [`factory-mode`](../factory-mode/SKILL.md), do the work under it, and mention once that a Custom Mode (skipped outside Cursor) keeps it on.

This file maps questions to the skills in this repo. Those files own the details. Read the file you route to before you quote it, and trust it when it disagrees with this map.

## Find out what they need

Infer the need from the message and the conversation. A named situation, such as "which skill reviews a PR?", goes straight to its section. If the need is still unclear, ask one multiple-choice question with these options, then answer only the section they pick:

- Get set up
- Start a task with `/factory-mode`
- Pick a skill for a situation
- Fix a run that went wrong
- Make factory-skills my own

Check the state that changes the answer, and mention it only when it does:

- No `skipped outside Cursor (per-role model file)` means `/factory-setup` hasn't run for this user, so every role uses its default model.
- No `verify-*` skill or other app harness in the project means agents have no scripted way to drive the app. Mention `/create-verification-skill` when the question is about proving a change works.
- No formal verification skill in the project means no property is checked past what tests reach. Mention `/create-formal-verification-skill` when the question is about a race, an invariant, or another case tests rarely hit. When one exists and the code it covers changed after the commit it records as last in sync, mention `/maintain-formal-verification-skill` if the question touches that code.

When the model rule is missing and it matters, ask whether the user wants to pick a model for each role and a reasoning budget now. It matters when the user is new, the question is about setup or cost, or the answer depends on which models run. Ask at most once per chat. If the need is also unclear, ask both questions together. Offer two choices:

- Now: give them `/factory-setup` to type, and answer their question too.
- Later: answer their question, and add one line saying every role keeps its default model until they run `/factory-setup`.

## Get set up

1. Install with `install.sh`, by hand, one repo at a time. It copies the `skills/` tree into the target and keeps `.claude/skills` as links to that tree. It does not push.
2. Run [`/factory-setup`](../factory-setup/SKILL.md). Per-role model files are skipped outside Cursor. Claude Code delegates with `--agents`. Grok runs one worker in the worktree. Then it offers once each to generate a verification skill and a formal verification skill for the project, unless the project already has one.
3. Start a real task with `/factory-mode`, a goal, and a check that can pass or fail.

Installing changes nothing until the user invokes a skill. Only `/factory-setup` loads from the user's words. The [README](../../README.md) and guide page 1 have the details. Offer to word their first prompt with them, per [`references/prompting.md`](references/prompting.md).

If cost is the worry, say where the tokens go and how to spend fewer. factory-skills spends extra tokens on subagents and review panels. Rerun `/factory-setup` and pick a smaller budget or cheaper models. A role set to `auto` or `inherit-parent` runs on the chat's model, which saves tokens when the chat runs on Auto or a cheaper model. A shorter panel list runs fewer subagents, one for each entry. Save `/factory-mode` for work that needs rigor.

Claude Code reads these skills from `.claude/skills`. Grok reads the same files. A step that needs Bugbot, Automations, Custom Modes, /loop, or cloud agents is skipped outside Cursor.

Other tools can read the skills, because they use the Agent Skills format. But most workflow skills, including `/factory-mode`, `/how`, and `/teach`, spawn Cursor subagents, some with per-role models, and Custom Modes (skipped outside Cursor) and `/loop (skipped outside Cursor)` are Cursor features, so those parts may not work there.

## Start a task with `/factory-mode`

`/factory-mode` matches the task to a playbook, copies the playbook's steps into the todo list, and runs the other skills as the steps need them. A good prompt states the goal and how to tell it's done. It doesn't list skills, because a hand-written sequence tends to drop or reorder steps the playbook would keep. Read [`references/prompting.md`](references/prompting.md) before you help word one. Guide page 2 has examples.

Whether `/factory-mode` stays on depends on how the user starts it:

- Enter on `/factory-mode` attaches the skill to one message. It fades as the chat moves on.
- Option+Enter on Mac or Alt+Enter on Windows, or Use as Mode from the skill entry, makes it a Custom Mode (skipped outside Cursor). It stays in context every turn until the user exits the mode, and it stays out of casual turns.
- Cursor's docs list Custom Modes (skipped outside Cursor) in the Agents Window and the CLI. Elsewhere, start each new task with `/factory-mode`.

Link Cursor's skills docs when this comes up. Mid-chat, "new task" makes the mode match a fresh playbook. `/factory-mode` already uses `factory-agent` for the subagents its playbook steps spawn. To get the same style from a subagent of your own, spawn it with `subagent_type: "factory-agent"`.

## Pick a skill

The default answer is `/factory-mode`, which runs most of the others when its steps need them. Name a skill directly when the user wants more or less of something than the playbook gives. Read the skill before you recommend it, and give one example prompt.

| The user wants to | Skill |
|---|---|
| Do any non-trivial task with rigor | [`/factory-mode`](../factory-mode/SKILL.md) |
| Check that the agent understood their goal and the problem before it starts | [`/in-your-own-words`](../in-your-own-words/SKILL.md) |
| Get a prompt rewritten deeper, not bigger, before sending it: what a top professional would add, their raw material and methods, and an outside check. It returns the prompt and doesn't do the task | [`/sharpen`](../sharpen/SKILL.md) |
| Know how code works now, or where new code should live | [`/how`](../how/SKILL.md) |
| Know why code is shaped this way, or where a number came from | [`/why`](../why/SKILL.md) |
| Understand a change or subsystem, explained plainly | [`/teach`](../teach/SKILL.md) |
| Catch up on their own recent work on a topic | [`/recall`](../recall/SKILL.md) |
| Catch up on what changed in this chat since their last message, in plain words and small visuals, with every item waiting on them listed and decidable from the reply alone | [`/ketchup`](../ketchup/SKILL.md) |
| Catch up like `/ketchup`, in a short subtitled video of slides, with the waiting calls as text under it | [`/ketchup-video`](../ketchup-video/SKILL.md) |
| Know what a small diff could break outside itself | [`/blast-radius`](../blast-radius/SKILL.md) |
| Settle types and module shape before code that crosses a function boundary | [`/architect`](../architect/SKILL.md) |
| Get several attempts at one brief, merged into the best one | [`/arena`](../arena/SKILL.md) |
| Run parallel checks over slices, or race workers, as cloud agents (skipped outside Cursor) | [`/swarm`](../swarm/SKILL.md) |
| Have different models review a diff and try to break it | [`/interrogate`](../interrogate/SKILL.md) |
| Fix a bug test-first when a cheap local test exists | [`/tdd`](../tdd/SKILL.md) |
| Apply TypeScript rules to `.ts` or `.tsx` work | [`/typescript-best-practices`](../typescript-best-practices/SKILL.md) |
| Strip comments before review, using a reviewer that didn't write them | [`/no-comments`](../no-comments/SKILL.md) |
| Clean AI tells out of prose | [`/unslop`](../unslop/SKILL.md) |
| Write docs, an RFC, a README, a PR description, or a commit message to a standard | [`/technical-writing`](../technical-writing/SKILL.md) |
| Hear the last reply again in plain words | [`/bro`](../bro/SKILL.md) |
| Give agents a scripted way to drive the app and prove behavior | [`/create-verification-skill`](../create-verification-skill/SKILL.md) |
| Bring a verification skill and its feature map back in line with the app | [`/maintain-verification-skill`](../maintain-verification-skill/SKILL.md) |
| Formally verify a race, invariant, or other property that tests rarely reach | [`/create-formal-verification-skill`](../create-formal-verification-skill/SKILL.md) |
| Bring a formal verification back in line after the code it covers changed, and learn whether a failure is drift or a bug | [`/maintain-formal-verification-skill`](../maintain-formal-verification-skill/SKILL.md) |
| Show a PM or designer what the user sees as a chart checked by a TLA+ model, with the shortest path to each state that breaks a rule | [`/statechart`](../statechart/SKILL.md) |
| Vet a performance number before reporting or acting on it | [`/benchmark-checklist`](../benchmark-checklist/SKILL.md) |
| Run a large or cross-cutting change, or one to review after stepping away | [`/figure-it-out`](../figure-it-out/SKILL.md) |
| Keep a decision log during a run, and review it afterward | [`/show-me-your-work`](../show-me-your-work/SKILL.md) |
| Pick a model for each role and a reasoning budget | [`/factory-setup`](../factory-setup/SKILL.md) |
| Turn their own working habits into a personal mode skill | [`/automate-me`](../automate-me/SKILL.md) |
| Turn what a finished task taught into skill edits | [`/reflect`](../reflect/SKILL.md) |
| Stop agents from repeating the same mistakes in this repo | [`/correct`](../correct/SKILL.md) |
| Build a page whose buttons wake a Grok Bot over a webhook | [`/make-bot-ui`](../make-bot-ui/SKILL.md) |
| Find their way around factory-skills | `/factory-help` |

If a skill directory next to this one is missing from the table, read its frontmatter and route by its description. The `principle-*` directories are covered under principles below.

Close calls:

- `/how` explains what the code does. `/why` explains the reasons. `/teach` runs one or both and explains the result plainly.
- `/arena` gives every worker the same brief and merges the best parts. `/swarm` splits work into slices or a race and returns one report.
- `/interrogate` reviews the diff. `/blast-radius` looks for breakage outside the diff and proves the one fact that makes the change safe.
- `/recall` rebuilds context across recent chats. `/ketchup` covers only this chat since the user's last message. Resuming one specific chat or branch is the Session pickup playbook.
- `/figure-it-out` designs one rigorous run. The Autonomous run playbook drives one task to a finish condition.

Not in factory-skills:

- `the unslop skill`, `control-cli`, and `control-ui` ship in the `skipped outside Cursor` plugin.
- `/loop (skipped outside Cursor)` and `/create-skill` are Cursor built-ins.
- factory-skills has no `/orchestrate` skill. If the slash menu shows `/orchestrate`, another plugin provides it.

## Playbooks and principles

Playbooks are step lists inside `/factory-mode`, not skills, so they have no slash command. Inside `/factory-mode`, describing the task picks one, and these phrases name one directly:

- "babysit this pr" or "check on pr 123" runs Babysit. It drives the PR to merge-ready and stops there. It does not merge. The owner merges.
- "land the stack" runs Shipping.
- "take over this branch" runs Session pickup.
- "pause safely" runs Pause safely.
- "full autopilot on this queue" runs Autopilot-full. "autopilot, don't merge" runs Autopilot-stack.
- "run the eval playbook" runs Eval.

Without `/factory-mode`, a phrase such as "babysit this pr" can start Cursor's own skill for the same job instead. The Playbooks section of [`factory-mode`](../factory-mode/SKILL.md) lists every playbook. Guide page 6 covers opening, babysitting, and landing a PR.

factory-skills has no planning skill. Cursor's Plan Mode works alongside it. For work that spans phases or stacked PRs, asking `/factory-mode` for a plan runs the [Multi-phase plan playbook](../factory-mode/playbooks/multi-phase-plan.md), which writes the plan and doesn't implement it. For a design question, the Prototype playbook or `/architect` settles it in code first.

Principles are one-rule skills that `/factory-mode` reads and cites in its replies. The user rarely invokes one. They steer with the names instead, as in "apply prove it works. show me the real output." Typing `/principle-<name>` still loads one on demand. Guide page 8 lists them.

## Fix a run that went wrong

| Symptom | Fix |
|---|---|
| The mode stopped applying after a few turns | It was started with Enter. Start it as a Custom Mode (skipped outside Cursor), or start each task with `/factory-mode`. |
| A question got treated as the next step of the last task | Say "new task", or say the turn doesn't need the mode. |
| A new model choice had no effect | The rule from `/factory-setup` applies to new chats. Start one. |
| Runs cost more than expected | See the cost paragraph under Get set up. |
| A skill didn't load on its own | Only `/factory-setup` loads from the user's words. The others load when the user types them or when `/factory-mode` runs them, and it doesn't run every skill. |
| Parallel agents overwrote each other | Give each agent its own worktree, or run them as cloud agents (skipped outside Cursor), which each get their own machine. |
| An overnight run moved but finished nothing | `/loop (skipped outside Cursor)` needs a check that can pass or fail, not a duration. See guide page 7. |
| The reply claims success from a green build | Ask for the real command, flow, stored value, or profile. That's the prove-it-works principle. |

For a run that drifts, [`references/prompting.md`](references/prompting.md) has one-line steers. Guide page 10 has more pitfalls and the recipes worth copying.

## Make factory-skills my own

- [`/automate-me`](../automate-me/SKILL.md) drafts a personal mode skill from the user's own history, to use alongside `/factory-mode`.
- [`/reflect`](../reflect/SKILL.md) after a session turns its lessons into skill edits the user approves.
- `/factory-mode write a skill for <workflow>` runs the authoring playbook. The eval playbook tests a skill change blind.
- Fix a misbehaving skill in its own PR, not inside the feature work where it went wrong.

Guide page 9 covers each of these.

## Reply

Lead with the answer. Give at most one example prompt in a code block, adapted from [`references/recipes.md`](references/recipes.md) when one fits, then the link to that file. Keep it short unless the user asked for the whole map.
