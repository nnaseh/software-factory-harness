Always check CODE_MAP.md first to locate files and symbols before searching or reading full files.

## Nested instruction files
- (none)

## AGENTS.md
- # factory-harness
- ## Goal and scope
- ## Tools and stack
- ## Verify commands
- ## Folder map
- ## Entry points
- ## Context rules
- ## Operating rules

## CLAUDE.md

## GEMINI.md

## README.md
- # Factory harness
- ## How a job flows
- ## Quick start
- ## Commands
- ## Token workflow
- ## Guardrails
- ## Job states
- ## Skills
- ## Licence notices

## factory/GUARDRAILS.md
- # Guardrails
- ## Telemetry
- ## Ignore rules for Grok and Codex
- ## Untrusted instruction files and hooks

## factory/bin/portable.py
- doc: Small cross-platform helpers for the factory scripts.
- def lock_exclusive(f)
  doc: Block until this process holds an exclusive lock on open file `f`.
- def native_path(path, windows=None, cygpath=True)
  doc: `path` as a str this OS can open: on Windows, /c/foo and /cygdrive/c/foo become C:\foo.
- def _cygpath(flag, text)
  doc: `cygpath flag text`, stripped; "" when cygpath is missing or fails.
- def _long_path(path)
  doc: `path` with Windows 8.3 short names expanded; unchanged elsewhere or when it does not exist.
- def _posix_spellings(native)
  doc: Git Bash spellings of native Windows path `native`: `cygpath -u`, and /tmp/... under /tmp's folder.
- def same_path(a, b, windows=None)
  doc: True when `a` and `b` name the same path, whatever Windows or Git Bash spelling each uses.
- def path_spellings(path, windows=None)
  doc: Distinct spellings of `path`: as given, and on Windows also C:\x, C:/x, /c/x and Git Bash's /tmp/x.
- def path_regex(path, windows=None)
  doc: Regex source for `path` plus a trailing separator, in any separator spelling.
- def follow(path)
  doc: `path` with git's text-file link stand-ins followed.
- def symlinks_off(path)
  doc: True when the git checkout holding `path` has core.symlinks=false.
- def text_links(root)
  doc: [(link, real target)] for tracked links (mode 120000) checked out as plain files.
- def materialize(root)
  doc: Replace each text stand-in under `root` with a real copy of its target.
- def main(argv)

## factory/check-instruction-files.sh
- die()
- is_surface()
- sha256_of()
  doc: Hex sha256 of a file (or stdin when no arg), on macOS, Linux and Git Bash.
- hash_tree()
- list_diff()

## factory/check-patterns.sh
- matches_glob()
- has_text()
- is_allowed()
- marker_state()
  doc: Inline exception: a comment `harness-allow: <reason>` on the matching line or the line before. marker_state TEXT REGEX echoes "ok" when TEXT holds a valid marker for REGEX, nothing when it has no marker, else why the marker is void: notcomment, noreason or codereason. A marker counts only as a comment: its leader (#, //, /*, <!-- or --) starts the line or follows a space, and the code before it has balanced quotes, so a marker inside a string, identifier or URL is not one. The reason ends at the comment's closer and must not be the banned code.
- pattern_hits()

## factory/check-proof.sh

## factory/check-walk.sh

## factory/checks.sh
- run()
- need_python()
- need_pytest()
- is_pytest_file()
  doc: A pytest-style file imports pytest (whatever its runner: pytest.main() exits 0 unless its result is passed to sys.exit), or defines test functions with no runner: as a plain script it would exit 0.

## factory/evals/README.md
- # Local eval cases

## factory/evals/goal_ok.py
- doc: Eval helper: AGENTS.md still has its goal heading and stays within 50 lines.

## factory/evals/run-evals.sh

## factory/evals/run_evals.py
- doc: Run local eval cases. Stdlib only. No network and no shell.
- def die(msg, code=1)
- def unquoted_operator(command)
- def path_inside(root, token)
- def command_error(root, command)
- def load_case(path)
- def run_case(root, case)
- def main(argv)

## factory/list-pattern-debt.sh

## factory/metrics.sh

## factory/promote-lessons.sh
- END()

## factory/replay.sh

## factory/swarm-health.sh
- return()

## factory/templates/map_repo.py
- doc: Write CODE_MAP.md from source files. Stdlib only. No timestamps.
- def one_line(text)
- def load_patterns(root)
  doc: Built-in defaults always apply. .harness/ignore-paths.txt adds more.
- def ignored(rel, patterns)
- def fnmatch_path(text, pat)
- def git_links(root)
  doc: Paths git records as symlinks (mode 120000), whatever is on disk.
- def source_path(root, rel, links)
  doc: The file to read for rel, or None; a git symlink reads its target.
- def iter_files(root, patterns)
  doc: Sorted (rel, path) pairs; rel always uses / so order and output match on every OS.
- def emit(symbols, kind, sig, doc)
- class Pending
- def __init__(self)
- def add_doc(self, text, inner=False)
- def take(self)
- def clear(self)
- def strip_body(line)
- def parse_python(text)
- def format_fn(node)
- def doc_prefix(line)
- def parse_lines(text, lang)
- def match_symbol(raw, lang)
- def first_heading(text)
- def nested_agents(root, patterns)
- def render_file(rel, symbols)
- def parse_file(rel, path)
- def render(root, patterns)
- def main(argv)

## guards/push-guard.sh
- say()
- block()

## install.sh
- gitpath()
- record()
  doc: record REL: before the install first changes REL (a path in the target), note in $work/manifest whether it existed, and keep a copy of it, so a rollback undoes this install and nothing else.
- standin()
  doc: standin PATH: symlink target, or the text of a core.symlinks=false stand-in file. CR and a trailing newline do not count; backslashes are slashes. Empty if PATH is neither.
- same()
  doc: same A B: two links to the same place (a stand-in file counts as its target), or two files with the same exec bit and the same bytes. CRLF and LF are the same text, so a core.autocrlf checkout is not a change.
- copy_tree()
  doc: copy_tree SRC REL: like cp -R SRC TARGET/REL, but files already identical are left alone (dates kept) and every change is recorded first. A link is copied as a link (cp -R does not follow it).
- append_lines()
  doc: append_lines FILE LINE...: add lines at the end of FILE (created if missing). An unterminated last line is ended first, so nothing is merged into it; a CRLF file gets CRLF lines; existing bytes stay.
- rollback()
  doc: On any failure from here on, undo exactly what this install changed, from its manifest, so a re-run works. No hard reset and no git clean: files the install did not touch (dirty, untracked, ignored) are left alone.
- keep_moved()
  doc: After a successful install: files from the old skill trees that the backup lacks (git ignores them) are kept under the git dir, never committed, instead of being deleted with $work.
- on_exit()
- link_or_copy()
- rel_in()
  doc: rel_in PATH DIR: print PATH relative to DIR and succeed when PATH is DIR or inside it. Compares folders, not spellings (/tmp and /private/tmp, C:/ and /c/, case); links are resolved first.
- has_line()
  doc: has_line FILE LINE: true when LINE is a whole line of FILE. CR is stripped first, because a core.autocrlf checkout is CRLF and a CR in grep's pattern is dropped on Git Bash.

## interop/a2a/MAPPING.md
- # A2A records to manager records
- ## Task
- ## Message
- ## Artifact
- ## Context
- ## What is not mapped

## interop/a2a/README.md
- # Local A2A cards

## manager/CONTRACTS.md
- # Manager record contracts
- ## Shared conventions
- ## Project
- ## Task
- ## Handoff
- ## Evidence
- ## Feature map
- ## Checkpoint
- ## Validation

## manager/CORE.md
- # Reusable engineering manager
- ## Factory pipeline
- ## Where a rule goes
- ## Responsibilities and boundaries
- ## Source and project separation
- ## Execution stages
- ## Build order
- ## Assignment contract
- ## Ownership, concurrency, and budgets
- ## Retention and cleanup
- ## Evidence and acceptance
- ## Failure, handoff, and recovery
- ## Release and later changes
- ## Communication

## manager/HANDOFF.md
- # Switching platforms and resuming chats
- ## Recommend a fresh chat
- ## Prepare in the outgoing chat
- ## Receive on Codex or Claude Code
- ## Resume in a new or existing chat

## manager/HARNESS.md
- # Harness policy
- ## Dangerous actions
- ## Work policy
- ## Background tasks
- ## Scratch files
- ## Communication
- ## Formatting
- ## Browser verification
- ## File edit conflicts

## manager/SKILLS.md
- # Reusable skills
- ## Install or adopt in an active project
- ## Bindings and verification

## manager/adapters/antigravity.md
- # Antigravity adapter
- ## Activate
- ## Native bindings
- ## Delegate and collect
- ## Limits
- ## Telemetry
- ## Qualification

## manager/adapters/claude-agents/em-explorer.md

## manager/adapters/claude-agents/em-implementer.md

## manager/adapters/claude-agents/em-reviewer.md

## manager/adapters/claude-code.md
- # Claude Code adapter
- ## Activate
- ## Native bindings
- ## Delegate and collect
- ## Preflight
- ## Qualification

## manager/adapters/codex.md
- # Codex adapter
- ## Activate
- ## Native bindings
- ## Delegate and collect
- ## Telemetry
- ## Qualification

## manager/profiles/re-creation.md
- # Re-creation profile
- ## Boundary first
- ## Running the reference
- ## Extract the reference
- ## Parity

## manager/roles/explorer.md
- # Explorer

## manager/roles/implementer.md
- # Implementer

## manager/roles/reviewer.md
- # Reviewer

## manager/roles/verifier.md
- # Verifier
- ## Inputs
- ## Output

## manager/templates/codex-telemetry.md
- # Codex telemetry overrides

## manager/templates/signoff.md
- # Human sign-off

## prompts/KICKOFF.md
- # Reusable project kickoff prompt

## prompts/project-agents.md
- # Project instructions
- ## Where a rule goes
- ## Issue loop
- ## Manager
- ## Guardrails

## scripts/map_repo.py
- doc: Write CODE_MAP.md from source files. Stdlib only. No timestamps.
- def one_line(text)
- def load_patterns(root)
  doc: Built-in defaults always apply. .harness/ignore-paths.txt adds more.
- def ignored(rel, patterns)
- def fnmatch_path(text, pat)
- def git_links(root)
  doc: Paths git records as symlinks (mode 120000), whatever is on disk.
- def source_path(root, rel, links)
  doc: The file to read for rel, or None; a git symlink reads its target.
- def iter_files(root, patterns)
  doc: Sorted (rel, path) pairs; rel always uses / so order and output match on every OS.
- def emit(symbols, kind, sig, doc)
- class Pending
- def __init__(self)
- def add_doc(self, text, inner=False)
- def take(self)
- def clear(self)
- def strip_body(line)
- def parse_python(text)
- def format_fn(node)
- def doc_prefix(line)
- def parse_lines(text, lang)
- def match_symbol(raw, lang)
- def first_heading(text)
- def nested_agents(root, patterns)
- def render_file(rel, symbols)
- def parse_file(rel, path)
- def render(root, patterns)
- def main(argv)

## tests/lib.sh
- copy_gate()
  doc: copy_gate DEST_BIN_DIR: the gate and the portable.py it imports, gate executable. Source dir: $GATE_SRC_DIR, else $HARNESS/factory/bin, else this file's ../factory/bin.

## tests/test_a2a.py
- doc: Local A2A cards match the schema subset and name no public URL.
- def type_ok(value, expected)
- def validate(instance, schema, path='$')
- def walk_strings(value, path, hits)

## tests/test_agents_skills.sh
- fail()
- pass()

## tests/test_bash32.sh
- fail()
- pass()
- matcher()
  doc: list ROOT: tracked shell scripts, one relative path per line. scan ROOT FILE...: one "file:line: feature: text" per bash 4+ use; exit 1 on any.
- echo()

## tests/test_checks.sh
- fail()
- pass()
- plant()

## tests/test_checks_detect.sh
- fail()
- pass()
- fixture()
  doc: fixture: a fresh tree with stubbed pattern/proof gates; sets $fx.
- run_checks()
  doc: run_checks [PATH]: runs the fixture's checks.sh from inside the fixture; sets $out and $code.
- log()
- signal()
  doc: Real pytest signals, each with a passing pytest-style test.

## tests/test_checks_worktree.sh
- fail()
- pass()
- make_main()
  doc: make_main NAME EXIT: a main checkout with the check scripts, the gate, and tests/ok.sh exiting EXIT.
- add_worktree()
  doc: add_worktree NAME EXIT: a linked worktree on branch job whose tests/ok.sh exits EXIT; sets wt.
- run_in()
  doc: run_in DIR MAIN: run MAIN's checks.sh with DIR as the working directory; sets out and code.
- gate()

## tests/test_deny.sh
- fail()
- pass()
- run_hook()
- expect_deny()
- expect_allow()

## tests/test_evals.sh
- fail()
- pass()

## tests/test_factory_swarm.sh
- fail()
- pass()
- flow()

## tests/test_gate_hook.sh
- fail()
- pass()
- setup()
- run_hook()

## tests/test_gate_portable_missing.sh
- fail()
- pass()
- setup()
  doc: setup ROOT: a git repo whose gate passes (checks.sh exits 0, no replay) with a hook transcript.
- run()
  doc: run NAME ROOT ARGS...: run a factory/bin script; sets out (stdout+stderr), err (stderr), code.
- names_path()
  doc: True when TEXT names WANT. Git Bash pwd and Windows Python spell one file as /tmp/..., C:\Users\...\Temp\..., or C:/Users/.../Temp/...
- check()
  doc: check WHAT: missing-portable failure in $code/$err/$out.

## tests/test_gitattributes.sh
- fail()
- pass()

## tests/test_guards.sh
- fail()
- pass()

## tests/test_install.sh
- fail()
- pass()
- mkrepo()
- commit_all()
- clean()

## tests/test_install_idempotent.sh
- fail()
- pass()
- mkrepo()
- commit_all()
- clean()
- snap()
- answers()

## tests/test_install_rollback.sh
- fail()
- pass()
- mkrepo()
- commit_all()
- is()
- fakedate()
  doc: fakedate DIR REPO: a `date` that makes the user's edits in REPO mid-install, then prints a fixed stamp.
- user_state()

## tests/test_instruction_files.sh
- fail()
- pass()

## tests/test_job_cost.sh
- fail()
- pass()

## tests/test_map_repo.py
- doc: CODE_MAP.md covers every mapped language, ignores, determinism, and --check.
- def write(path, text)
- def run_map(root, *args)
- class MapRepoTests
- def setUp(self)
- def tearDown(self)
- def add_fixtures(self)
- def render(self)
- def test_languages_ignores_and_rule(self)
- def test_determinism_and_check(self)
- def test_builtin_ignore_without_file(self)
- def test_nested_agents_section(self)
- def load_map()
- def git(*args)
- class CrossOsTests
  doc: The map must be byte-identical on macOS, Linux and Windows.
- def setUp(self)
- def tearDown(self)
- def tree(self, name, newline='\n')
- def map_bytes(self, root)
- def test_section_order_with_windows_separators(self)
- def test_crlf_sources_match_lf(self)
- def test_output_is_lf_and_check_accepts_crlf_checkout(self)
- def test_symlink_text_pointer_matches_real_link(self)
- def test_materialized_link_is_read_as_itself(self)

## tests/test_metrics.sh
- fail()
- pass()

## tests/test_pattern_allow.sh
- fail()
- pass()
- make_repo()
  doc: make_repo NAME PATH CONTENT: base commit, then a job branch that adds PATH.
- run_check()
  doc: run_check REPO [ALLOWFILE]: sets out and code.
- run_debt()
  doc: run_debt REPO [ALLOWFILE]: sets dout (matches counted in dcount).

## tests/test_patterns.sh
- fail()
- pass()
- git_id()
- write_bad()

## tests/test_portable.sh
- fail()
- pass()
- bare()

## tests/test_portable_win.py
- doc: Windows portability checks that run on every OS: token-setup batch mode, git text links, path spellings.
- def load_bin(name)
  doc: factory/bin/<name> as a fresh module.
- class FakeTTY
  doc: stdin that claims to be a terminal, as Git Bash reports for </dev/null.
- def isatty(self)
- def run_ask(ts, feed, batch=False)
- def token_setup_batch()
- def git(repo, *args, data=None)
- def text_link(repo, rel, target)
  doc: Track `rel` as a link (mode 120000) and check it out the way core.symlinks=false does.
- def new_repo(tmp, name)
- def quiet_main(argv)
- def materializer()
- def win_paths()
  doc: Git Bash spellings, checked in Windows mode on any OS. Drive spellings never reach cygpath.
- def job_folder()
  doc: The `Job folder:` match in factory/bin/job, for any spelling of the folder.
- def token_setup_posix_paths()
- def job_cost_lookup()
  doc: job's transcript lookup: slug from one spelling of the repo, Job folder line in another.
- def win_tmp_alias()
  doc: Git Bash's /tmp maps to a Windows Temp folder; a Job folder logged as /tmp/... still matches.
- def win_short_temp()
  doc: TEMP given as an 8.3 short name (SOMEUS~1) still yields the /tmp alias for the long path, and back.
- def gate_native_paths()
  doc: gate uses job.json's worktree and the hook's transcript path natively, though Git Bash wrote /c/...
- def job_flow_repo()
  doc: job flow init --repo /c/... records repo and worktree natively, not as \c\... on the current drive.

## tests/test_promote.sh
- fail()
- pass()

## tests/test_push_guard_spellings.sh
- fail()
- pass()
- run_hook()
  doc: run_hook ENV_VALUE CMD: ENV_VALUE "-" runs the hook with HARNESS_ALLOW_PUSH unset.
- expect()

## tests/test_references.sh
- fail()
- pass()
- scan()
- fixture()
  doc: fixture LABEL REL CONTENT: a temp repo with one staged file.
- expect_caught()

## tests/test_rtk_wrap.sh
- fail()
- pass()
- win()

## tests/test_signoff.py
- doc: signoff.json parses, and decided_by stays empty until a person fills it.

## tests/test_skills.py
- doc: Every bundled skill has frontmatter, and skill links resolve.
- def frontmatter(text)
- def link_ok(link, target, canon)

## tests/test_stop_verify.sh
- fail()
- pass()
- run_hook()

## tests/test_structured_extract.py
- doc: Grounded extraction against a local stub. No real Ollama and no package install.
- def check(condition, message)
- class LocalServer
- def server_bind(self)
- class Handler
- def do_POST(self)
- def log_message(self, fmt, *args)
- class ProxyHandler
- def _any(self)
- def log_message(self, fmt, *args)
- def run_cli(tmp, extra, env=None)
- def inject(url, body)

## tests/test_swarm.sh
- fail()
- pass()
- fp()
- hyp()
- make_gate()
  doc: Replication gate. A clean checkout must not see an untracked dirty marker.

## tests/test_telemetry_env.sh
- fail()
- pass()

## tests/test_token_picker.sh
- fail()
- pass()
- pick_text()
- expect_skill()

## tests/test_token_setup.sh
- fail()
- pass()

## tests/test_ui_review_route.sh
- fail()
- pass()
- new_job()
- route()
- return()
- pick()
  doc: --- reviewer steps get their review skill ----------------------------------
- has_baseline()

## tests/test_verifier.sh
- fail()
- pass()
- job()
- bundle()

## tests/test_verify_harness.py
- doc: tools/verify_harness.py: a copied skill dir must match in every file, and the

## tests/test_walk.sh
- fail()
- pass()

## tools/test_verify_manager.py
- doc: Focused contract and package regressions; no provider calls, and writes only under temporary folders.
- def record(kind)
- class ContractTests
- def test_template_cannot_be_submitted_as_evidence(self)
- def test_empty_pass_is_rejected(self)
- def test_observed_pass_structure_is_valid(self)
- def test_failed_check_cannot_support_pass(self)
- def test_self_review_cannot_accept_task(self)
- def test_running_task_needs_criteria_and_owner(self)
- def test_proportional_review_requires_explicit_policy(self)
- def test_accepted_with_gaps_needs_named_gaps_and_user_decision(self)
- def test_partial_review_cannot_mark_task_accepted(self)
- def test_task_phase_must_be_known(self)
- def test_commit_policy_is_optional_and_local_needs_a_decision(self)
- def test_shared_requests_need_path_and_change(self)
- def test_attempt_ledger_rejects_missing_history(self)
- def test_checkpoint_requires_usable_time(self)
- def test_malformed_hash_and_metric_are_rejected(self)
- def test_malformed_required_type_is_reported(self)
- def test_nonstring_status_and_kind_are_reported(self)
- def test_reference_arrays_reject_null_objects_and_blank_strings(self)
- class FeatureMapTests
- def feature_map(self, *rows)
- def test_rows_need_receipts_reasons_and_unique_ids(self)
- def test_scaffold_gate_needs_evidence_and_every_row(self)
- def test_gates_are_checked_when_present(self)
- def test_render_groups_rows_by_family_and_escapes_cells(self)
- def test_render_command_rejects_templates_and_other_kinds(self)
- class RenderCommandTests
- def run_main(self, *args)
- def write_map(self, folder)
- def test_out_writes_utf8_lf_and_protects_other_files(self)
- def test_standard_output_gets_utf8_lf_bytes(self)
- def test_modes_cannot_be_combined(self)
- class CitationTests
- def cited(self, *targets, root=None)
- def test_folder_is_cited_by_a_file_inside_it(self)
- def test_similar_names_are_not_citations(self)
- def test_command_text_and_paths_inside_a_cited_folder_are_cited(self)
- def test_absolute_paths_need_the_project_root(self)
- class SkillPackageTests
- def changed_text_errors(self, relative, change)
- def test_missing_skill_cannot_pass_as_complete_package(self)
- def test_missing_profile_cannot_pass_as_complete_package(self)
- def test_modified_source_skill_is_detected(self)
- def test_claude_preload_must_resolve_to_bundled_skill(self)
- def test_codex_requires_read_instruction_without_invented_field(self)
- def test_text_link_and_materialized_checkouts_pass(self)

## tools/verify_harness.py
- doc: Check this harness template: hook syntax, in-repo redaction, and the shared gate.
- def check_toml(text)
  doc: Tiny TOML check: comments, [tables], and key = value where value is JSON-shaped.
- def same_tree(a, b)
- def link_ok(link, target, canon)

## tools/verify_manager.py
- doc: Validate the portable manager package or one populated record, list record citations of paths, or render a feature map (Python 3.11+).
- def nonempty(value)
- def oneof(value, choices)
- def timestamp(value)
- def validate_record(data, allow_template=False)
  doc: Return structural errors. This does not authenticate evidence or run tools.
- def verify_package(root)
- def _prefix(root)
- def _normal(text, prefix)
- def _target(target, prefix)
- def _cites(text, target)
  doc: True when text names target, a path under it, or a folder that contains it.
- def find_citations(records, targets, root=None)
  doc: Return (target, record, field) for every record string that cites a target path.
- def check_cited(records_dir, paths, root)
  doc: Print the record citations of paths; fail when any path is cited.
- def _cell(value)
  doc: Return one Markdown table cell that shows the value as written: whitespace collapsed, Markdown escaped.
- def _display_path(path)
  doc: Return path relative to the current directory when it is inside it, otherwise its file name.
- def render_feature_map(data, source_name)
  doc: Return the Markdown view of a feature-map record that passed validate_record.
- def render_command(record_path, out)
  doc: Validate one feature-map record, then write its Markdown view to out or to standard output as UTF-8 with LF.
- def main()
