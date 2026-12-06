# Visual parity

Use this only when a baseline exists: `bash factory/check-proof.sh --root <worktree> --has-baseline` prints `baseline: yes`, meaning `proof/baseline/` holds at least one real file. Dotfiles such as `.gitkeep` or `.DS_Store` do not count. Otherwise there is nothing to match. Use [greenfield-ui-review.md](greenfield-ui-review.md) instead.

1. Name the screen and the baseline file it should match.
2. Walk the same path a person walks, including empty and error states.
3. A builder saves a proof file under `proof/` and cites the path. A reviewer writes only its review file: it saves its own screenshots outside the repo (a folder from `mktemp -d`), never under `proof/`, and cites the builder's proof paths from `build.md`.
4. A mismatch a person would notice is a failure. Do not paste the proof.
