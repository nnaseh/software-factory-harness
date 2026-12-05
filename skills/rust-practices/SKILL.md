---
name: rust-practices
description: Use when editing Rust, including a .rs file, a Cargo.toml, or a crate.
---

# Rust practices

1. Borrow first. Take `&T` or `&str` in parameters. Clone only where the owner must keep a copy, and say why in a short comment. Add a lifetime only when the compiler asks for one.
2. Return `Result` from any step that can fail. A library crate defines a typed error enum (thiserror style). A binary or app edge uses a context-carrying error (anyhow style) and adds context at each call that crosses a boundary.
3. No `unwrap` in non-test code. Use `?`, match the case, or return a typed error. Use `expect` only where a panic is truly impossible, with that invariant stated as its message.
4. Gates: `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` must pass before the test run. Fix the lint. Do not allow it without a written reason.
5. Put unit tests in a `#[cfg(test)]` module beside the code. Put integration tests under `tests/`, calling only the public API. Show public examples as doc tests.
6. Write `unsafe` only with a `// SAFETY:` comment that states each invariant the caller and the block rely on. Keep the block as small as it can be.
7. Make feature flags additive: turning one on never removes an item. Keep the default set small. Test each combination you ship, not only the default.
8. In async code, never block the executor. Never hold a lock across an `.await`. Say whether each future is safe to cancel. Bound concurrency with a limit, not an unbounded spawn.
9. Keep the public API small. Items are private by default, then `pub(crate)`, then `pub`. Do not expose a dependency's type in a public signature.

Match the error and module style already in the crate. Do not add a dependency to save a few lines.
