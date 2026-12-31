# AGENTS.md — crastu

Read `docs/ARCHITECTURE.md` and `docs/DESIGN.md` before changing code. `docs/ROADMAP.md` has the current phase and `docs/DECISIONS.md` the decisions behind it.

**Crastu is moving to [Blood](https://github.com/anomalyco/blood).** The plan is [docs/BLOOD-PLAN.md](docs/BLOOD-PLAN.md) and the running lanes are in [docs/LANES.md](docs/LANES.md). New work is Blood only: `workspace.blood`, `pkg/`, `native/`, `apps/crastu/`. The Rust code (`Cargo.toml`, `crates/`, `xtask/`, the other `apps/`) is frozen: read it as the specification, do not change it.

## Blood: how we work

- **Tools.** `sh scripts/ci/install-blood.sh <dir>` installs the pinned compiler. Read `blood guide language`, `blood guide traps` and the topic you need before writing; `blood pkg search` before writing a helper.
- **Worktree, always.** `git worktree add ../crastu-wt/<slug> -b <type>/<slug> <base>`. Commit there, never in the main checkout.
- **Gate.** `sh scripts/ci/local-gates.sh` must end with `LOCAL GATES PASSED <sha8>`. It tests the committed `HEAD` in a clean worktree. CI runs the same script on Linux for pushes and pull requests, and on macOS only by hand or for a `mac-*` tag, once at the end.
- **Cora, agent as the reviewer, once per change.** `python3 -I scripts/cora-review.py prepare --base <base> --out <dir>`; a fresh agent that did not write the change judges the prompt against the real files; `finalize` gives the verdict. Fix major and critical, note the rest. Documentation-only changes skip it.
- **Contracts.** `pkg/ports` holds the services between the parts. Lanes build on it in parallel, so a change to it goes through the integrator.
- **Rules** (`scripts/ci/rules.sh`): files up to 500 lines; every package declares `caps`; features never depend on each other (the clipper may use the timeline); only `pkg/design` and apps depend on `ui`; colours come from `pkg/design`.
- **C and Objective-C** only in `native/`: flat functions, no product decisions, handles instead of globals, no Blood callback on an audio or event thread (queue it, let Blood poll).
- **Commits**: Conventional Commits, English, message standard in `scripts/hooks/message-patterns.sh`.
- **Not now** (paused, bring back when needed): iOS and Android builds, the Rust CI (`rust.yml`), Cora in CI, Dependabot for Cargo.

Everything below describes the frozen Rust version, except the product rules (commercial licences, no telemetry, English files, GitHub as the primary repository), which still apply.

## Session start (continuity ritual, optional for contributors)

This is an internal convention of the maintainers' own tooling. Outside contributors can skip it; the rules in the rest of this file apply to everyone.

- New session: if your setup has a project memory (a notes tool, an assistant memory), read it first, including anything kept for this project, before any work.
- Save every decision or important outcome back to that memory during or at the end of the session.
- Handing over mid-task: leave a [HANDOFF] entry (state, next step, blockers).

## Workflow summary

Issue → branch from `develop` → code + pre-commit checks → push → PR to `develop` (## What / ## Why / ## Testing, English) → CI green + review verdict → merge → cleanup → release (bump + CHANGELOG + tag). 1 issue = 1 branch = 1 PR.

## Layers

Every crate declares `[package.metadata.crastu] kind` (core, engine, integration, os, feature, app, ffi, ui, feature-ui, bin, tool). Feature crates also declare `group`, and composite modules list the groups they may use in `composite`. `cargo xtask deps-check` enforces:

- Feature modules never depend on each other, except through `composite`.
- Only `ui`, `feature-ui` and `bin` crates may depend on GPUI.
- UI crates render `crastu-app` state and hold no business state.
- Core, engine, integration, os, feature, app and ffi crates compile for iOS and Android.

## Before opening a pull request

Review your change with Cora first, with the agent as reviewer: `cora.review_prepare` on `git diff develop...HEAD`, an **independent** judge (a fresh sub-agent or session) writes the issues, `cora.review_finalize` with `min_severity=major`. Fix what is real, then run another round until nothing at major or critical is left. Docs and small changes are not exempt; when the full review is too heavy, use `cora.scan_prepare` / `cora.scan_finalize` (a directory instead of a diff). State the rounds and findings in the pull request's Testing section. CI's Cora check stays the gate, and a finding is checked against the real code, never dismissed without it. Steps, setup and options: [docs/REVIEW.md](docs/REVIEW.md).

## Before every commit

Run `sh scripts/setup-hooks.sh` once per clone: the pre-commit hook checks formatting and runs `cora review --staged --ci --severity major` (no `--no-verify` past a finding), and the commit-msg hook checks the message standard. Then the list:

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo xtask deps-check
cargo xtask size-check
cargo xtask ui-literals
cargo xtask build-matrix
cargo xtask mobile-check
cargo xtask licences --check
cargo xtask vendor-check
cargo deny check
```

## Rules

- Files stay under 500 lines and crates under 2,000 (`cargo xtask size-check`). `xtask/size-allow.toml` lists what is over today; an entry only goes down, and new entries are not added: split the file instead.
- Everything Crastu ships or downloads must allow commercial use. New model entries need a licence id and a commercial flag.
- No telemetry. Network calls only for model downloads, update checks and providers the user adds.
- UI crates read colours, fonts, sizes and durations from `crastu-ui`'s tokens module, never from a literal (`cargo xtask ui-literals`); `docs/design/tokens.json` is compared with the module by a test.
- `unsafe` is denied workspace-wide; FFI crates opt in explicitly and document why. Opted in today, each in one commented module: `crastu-os-perms` (macOS permission APIs), `crastu-crash` (the fatal-signal handler: `sigaction`, `sigaltstack` and raw `open`/`write` from inside it) and `crastu-procmem` (resident memory: `task_info` on macOS, `GetProcessMemoryInfo` on Windows).
- Git: the primary repository is https://github.com/ajianaz/crastu (Gitea is a read-only pull mirror; never push there).
- Branch from `develop` with `feat/`, `fix/`, `docs/`, `chore/`, `refactor/`, `perf/`, `test/`, `ci/`, `build/` or `release/` (CI rejects other names).
- Conventional Commits; squash merge into `develop` with the PR title and body as the message.
- A branch behind `develop`: rebase onto `develop` (no merge commits) and push with `--force-with-lease`.
- Pull requests follow `.github/pull_request_template.md` (What, Why, Testing).
- Repository files are in English.
