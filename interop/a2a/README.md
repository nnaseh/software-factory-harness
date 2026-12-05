# Local A2A cards

These files describe manager roles and workers in the shape of an A2A v1.0 AgentCard. They are ordinary JSON in this repository.

Nothing here is served, bound to a port, or published. There is no agent endpoint. If a later change serves a card, the well-known path would be `/.well-known/agent-card.json`. That path is not served now.

`url` on every card is a `file:` or `stdio:` value. Cards do not contain an `http:` or `https:` URL. Provider links point at files in this repo.

| Card | File |
| --- | --- |
| Explorer | [cards/explorer.json](cards/explorer.json) |
| Implementer | [cards/implementer.json](cards/implementer.json) |
| Reviewer | [cards/reviewer.json](cards/reviewer.json) |
| Verifier | [cards/verifier.json](cards/verifier.json) |
| grok | [cards/grok.json](cards/grok.json) |
| claude | [cards/claude.json](cards/claude.json) |
| codex | [cards/codex.json](cards/codex.json) |
| agy | [cards/agy.json](cards/agy.json) |

The schema is [agent-card.schema.json](agent-card.schema.json) (JSON Schema draft 2020-12). Field mapping onto the manager records is in [MAPPING.md](MAPPING.md). `x-harness` is local: `role`, `adapter`, and `permissions`.

`agy` is plan-only. The Gemini CLI has no card.
