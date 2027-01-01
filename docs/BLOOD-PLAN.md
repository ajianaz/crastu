# Crastu in Blood: execution plan

Status: **accepted** (2026-12-31). The owner decided that Crastu is rewritten entirely in [Blood](https://github.com/anomalyco/blood), and that a solo project does not need a strict pull request process. [ARCHITECTURE.md](ARCHITECTURE.md) and [ROADMAP.md](ROADMAP.md) describe what is built; the layout in section 4 below is the plan from before the work and differs from it in places.

The product does not change: scope, licence rules, no telemetry, bring-your-own-key and the approval policy are the same. What changes is the language, the order of work and the gate.

## 1. What "everything in Blood" means

All product code is Blood: UI, state, storage, jobs, MCP, audio processing, features, tests. Two things cannot be Blood and are kept as thin as possible:

| Not Blood | Why | Rule |
|---|---|---|
| Apple framework shims (Objective-C) | Blood ships no microphone, event tap, paste or video decode code | One package, `native.mac`. Flat C functions, no product logic, no policy |
| Prebuilt engines: sherpa-onnx with ONNX Runtime; FFmpeg only if Apple's codecs are not enough | Nobody has written these in Blood | Pinned version and SHA-256, licence recorded, called through a C shim |

No Rust remains in the shipped app.

## 2. What has been checked

| Check | Where | Result |
|---|---|---|
| Whisper tiny through sherpa-onnx 2.0.1, called from Blood 0.0.28 with a 29-line C shim; Blood decodes the WAV | Linux x64 | Correct text for two clips. 6.6 s of audio took 1.3 s and 16.7 s took 2.3 s, model load included, 2 threads |
| Loudness: Blood's `audio` package against `crastu-loudness` | Linux x64 | Same LUFS at three levels |
| Two git worktrees running `blood check` and `blood test` at the same time with the shared cache | Linux x64, a one-test package | Both pass |
| Non-activating panel, global hotkey, external video textures, Keychain, app bundling script | Read in Blood's source | Present, **not run on a Mac** |
| Hotkey release, event tap, paste, microphone, video decode | Searched in Blood's source | Absent: these are the shims |
| Hold-to-talk and paste behaviour on macOS | Measured by the Rust spike, PR #37 | 13 insertions in 7 apps, the clipboard restored identically in 12; Chrome, Slack and Mail not tried yet. The findings carry over, the code is ported |

Not checked: anything of Blood on macOS, Whisper Small speed on the target Mac, memory use on 8 GB, and an app of this size in Blood. Phase B1 exists to answer these before the rest is built.

## 3. Workflow

### Today, compared with Meldframe

| | Crastu today | Meldframe (since 2026-12-15) | Proposed for Crastu |
|---|---|---|---|
| Repository | Public, GitHub | Private | Public, GitHub |
| Merge gate | CI on GitHub | Local gate script, pull request CI paused | Local gate script in a worktree, plus one short CI job |
| Required checks | `check` and `Cora Review`, branch must be up to date, admins included | None | `check` only, up-to-date rule off |
| Cora | Independent review in rounds, then again in CI | One local agent review, one verdict line | One local agent review, one verdict line; the CI job runs only by hand |
| Unit of work | 1 issue = 1 branch = 1 pull request | One logical change | One logical change; an issue only when the work outlives the session |
| Local checks | A list of 11 commands to run by hand | One script | One script |
| Worktree | Not mentioned | One per parallel task | Always |

So Crastu is **stricter** than Meldframe, not the same. The CodeCora standard (`gitea-private-repo-ci-merge-standard`) allows Meldframe's model for private repositories only and keeps CI and a Cora verdict in CI mandatory for public ones. The proposal keeps CI for the public repository and asks for **one exception: Cora runs locally instead of in CI**.

### The loop

```sh
git fetch origin
git worktree add ../crastu-wt/<slug> -b feat/<slug> origin/develop
# work and commit in the worktree
sh scripts/ci/local-gates.sh        # must end with: LOCAL GATES PASSED <sha8>
# one Cora agent review of `git diff origin/develop...HEAD`; fix major and critical
# push, open the pull request, merge (squash) when `check` is green, no waiting for approval
git worktree remove ../crastu-wt/<slug>
```

The pull request body stays short: What, Why, Testing. Testing holds two lines, the gate's last line and `Cora (agent, local): <verdict>, head <sha8>`. Documentation-only changes skip Cora. Release tags still need the owner's approval each time.

### `scripts/ci/local-gates.sh`

It refuses a dirty tree, checks out `HEAD` into a temporary detached worktree and runs everything there, so a file that was never committed fails the gate instead of passing by accident. Independent steps run in parallel.

1. `blood check --frozen`, `blood lint`, `blood test`.
2. `blood build` of the app and the CLI. On a Mac also the shims, the app bundle and its `--smoke` run.
3. Repository rules (section 4): layers, file size, UI literals, native pins and licences.
4. Branch name and commit message standard, reusing `scripts/hooks/message-patterns.sh`.
5. The last line: `LOCAL GATES PASSED <sha8>`, with the steps that this machine could not run listed above it. On Linux the macOS steps are listed as not run.

CI's `check` job calls the same script on Linux, so there is one definition of the gate. A macOS job runs on pushes to `develop` and by hand, not on every pull request.

## 4. Repository and code layout

Same repository, new workspace. The Rust code is frozen now, tagged `archive/rust-p0` at the start of B0, and deleted from `develop` in one pull request when the ports are in and the owner agrees. The tag keeps it.

```
workspace.blood          toolchain: "0.0.28", members
apps/crastu/             the app: composition root, windows, `crastu mcp`
apps/crastu-cli/         headless commands
pkg/core/                ids, time, settings, store, jobs, offline gate, logs, redaction
pkg/models/              catalogue, resumable download, SHA-256, licences
pkg/agents/              MCP tools, pairing, approval policy, activity log
pkg/speech/              Transcriber and Synthesizer services, sherpa-onnx layer
pkg/provider/            TextModel service and its layers over HTTP
pkg/cleanup/             cleanup rules, optional edit by a model
pkg/dictation/  pkg/voice/  pkg/clipper/  pkg/timeline/
pkg/media/  pkg/render/
pkg/design/              tokens generated from docs/design/tokens.json, shared components
native/mac/              Objective-C shims and their Blood services
native/sherpa/           C shim and pinned binaries
tools/gates/             the repository rules, written in Blood
```

About 17 packages replace more than 50 crates: a package is added when a second user needs it, not in advance.

| Rust version | Blood version |
|---|---|
| A trait with adapters | A `service` with one `layer` per adapter, and a fake layer for tests |
| `cargo xtask deps-check` | `tools/gates` reads the manifests. Features never depend on each other except the clipper on the timeline; only `apps`, `pkg/design` and `*/ui` depend on `ui`; every member declares `caps` |
| `size-check` | The same 500 lines per file; no limit per package |
| `ui-literals` | Same rule: colours, sizes and durations only from `pkg/design` |
| `licences`, `cargo deny` | `native/sherpa/pins.json` with version, URL, SHA-256 and licence; `scripts/fetch-native.sh` refuses a file with another checksum. No rule checks licences yet |
| `mobile-check`, `build-matrix`, `vendor-check` | Dropped. Mobile comes back when it is scheduled |

### Module map

| Area | Rust status | In Blood | Work |
|---|---|---|---|
| Loudness, mixing, WAV, resampling, voice detection | Built | `audio` | Mostly replaced; port the ducking rules and compare on the same input |
| Store, settings, jobs, logs, redaction | Built | `sql.sqlite`, std, `log` | Port; keep the schemas |
| Secrets | Built | Own Keychain shim, `native/mac_shell/keychain.blood` | Done |
| Model catalogue and download | Built | `http` with `tls.awslc` | Port; the catalogue JSON is reused |
| MCP, pairing, approval policy | Built | `mcp`, `mcp.stdio`, local socket | Port the rules and their tests |
| Shell, controls, gallery, onboarding | Built on GPUI | `ui`, `ui.app`, `ui.kit` | Rebuild from the design boards; no code carries over |
| Motion and captions rendering | Partly built | `motion`, `text.font`, `gpu` | Port the maths and the golden values |
| Speech to text, text to speech | Empty | sherpa-onnx through C | New; the text side is proven on Linux |
| Dictation, voice, clipper, editor | Empty | none | New |
| Microphone, hotkey, paste, permissions | Partly built, spike | Obj-C shim | Port the behaviour measured in PR #37 |
| Video decode and encode | Spike | VideoToolbox and AVFoundation shim | New, phase B4 |
| Memory | Empty | SQLite full-text search first | Uteke is Rust, so it is reached over MCP as a separate program, not embedded |

## 5. Phases

**Order changed by the owner on 2026-12-31:** port everything that exists in Rust first, with as many parallel lanes as possible, and test on the Mac at the end. So the ports of B2 run next to B1, and the go or no-go of B1 is decided when the app is assembled instead of before the ports. The risk is known: a problem that only shows on a Mac is found late. The macOS job in CI, which compiles and tests every shim, is what limits it.

One phase at a time, and dictation first, because it is the first useful release and it uses every risky part except video. Each numbered slice is one pull request.

### B0. Workspace and light workflow

1. Workflow: `local-gates.sh`, the short CI job, the new rules in `AGENTS.md` and `CONTRIBUTING.md`; Cora CI by hand only.
2. Blood workspace with the pinned compiler, `pkg/core` ids and errors, `tools/gates`, the Rust tag.
3. App skeleton on the Mac: one window, bundle, a stable signing identity (ad-hoc signing loses macOS permissions on every rebuild, measured in PR #37).

**Done when** the same gate passes on Linux and on the Mac, and the signed app opens on the Mac.

### B1. Dictation spike, go or no-go

Built as the real thing in its smallest form, not as throwaway code.

1. `native/mac` input: event tap for hold-to-talk (Right Option first, Fn if the keyboard sends it), focused app, permission status.
2. `native/mac` insertion: clipboard snapshot, promised paste, restore, typing fallback.
3. `native/mac` microphone: 16 kHz mono into a ring buffer owned by the shim. Blood polls it, so no Blood code runs on the audio thread.
4. `native/sherpa` and `pkg/speech`: the recogniser stays loaded; Whisper Small and Large v3 Turbo compared on Indonesian and English.
5. The pill: a non-activating panel with a level meter, then the whole path from key to text.

**Go when all hold on the owner's Mac:**

| Criterion | Target |
|---|---|
| Text lands and the clipboard is restored | VS Code, Chrome, Slack, Terminal, Notes, Mail |
| Key-up to text, 10-second utterance, Whisper Small | Under 1 s, measured |
| Daily use | 7 days without a crash or a lost dictation |
| Focus | The pill never takes it |
| Memory with the model loaded | Measured, and the 8 GB Mac does not swap |

A crash inside Blood's compiler or runtime is counted and written down even if there is a workaround. **No-go** means the tag comes back; the shims are plain C and work from Rust too.

### B2. v0.1 Dictation

1. Delete the Rust workspace; rewrite `ARCHITECTURE.md`, `ROADMAP.md` and `DECISIONS.md` for Blood.
2. Store and settings, with migrations and Keychain secrets.
3. Model catalogue with resumable, verified downloads and the offline gate.
4. `pkg/design`: tokens and the components that dictation needs.
5. Shell: navigation, settings, onboarding with live permission checks.
6. Dictation: history with search, vocabulary, per-app styles.
7. Cleanup: rules without a key; Anthropic and OpenAI-compatible providers with one.
8. MCP: pairing, approval policy, `dictation_history_search`, `transcribe_file`.
9. Release: notarised `.dmg`, update check, local crash log, known issues.

**Done when** the P1 exit criteria in ROADMAP.md hold. Two cuts from the old P1: live partial text (Whisper is not a streaming model) and embedded memory (full-text search covers history).

### B3. v0.2 Voice

Synthesizer service with Supertonic 3, script editor, takes, WAV export with loudness, user engines, MCP tools. Before it starts: the licence question on the Supertonic weights (old open question 3).

### B4. v0.3 Auto-clipper

Starts with a spike: VideoToolbox decode into a Blood UI texture at 60 fps, with BT.709 colour (the questions of #39 and #40). Then ingest (#28), word timestamps, scoring (#31), face tracking, captions, export with a quality check (#29).

### B5. v0.4 Editor

Timeline with undo, preview, proxies (#32), one mixer for preview and export (#33), renderer (#35), agent edits with a diff.

### B6. v0.5 Windows

Last on purpose: Blood lists Windows as experimental. Re-check its state before planning.

## 6. Risks

| Risk | What we do |
|---|---|
| Blood is pre-alpha and breaks between versions | Pin the exact version. Upgrade in its own pull request, between phases, with `blood rewrite` |
| A compiler bug blocks us, and the project does not take outside pull requests | Keep a minimal reproduction and a workaround list in `docs/blood-issues.md`; three blockers without a workaround in one phase means a new go or no-go |
| Known gaps in the ownership checker | Shims own their memory and hand out handles; address sanitiser run on the shims |
| Blood's own TLS and crypto are not audited | Only `tls.awslc` and `crypto.awslc`; one exception for token hashes, decision 43 |
| sherpa-onnx ships `.tar.bz2`, and Blood's archive fetcher takes `.tar.gz` or `.zip` | A pinned fetch script now; our own repacked archive for releases |
| Coding agents know little Blood | The `blood` skill, `blood guide`, and small slices with tests |
| Only the owner's Mac can test macOS behaviour | The agent builds and tests on Linux; every macOS slice ends with a short hands-on list |

## 7. Open pull requests and issues

Nothing is closed until the owner agrees.

| Item | Proposal |
|---|---|
| #103, #109 (Cargo updates) | Close: the Rust code is frozen |
| #105 (GitHub Actions update) | Close; B0 rewrites the workflows |
| #37 (hotkey and paste spike) | Keep open until B1 has ported its findings, then close |
| #6, #7, #56 | Close as replaced when B1 is a go |
| #22, #28, #29, #31, #32, #33, #35 | Keep: product requirements that do not depend on the language |
| #39, #40 | Keep, reworded for the B4 spike |

## 8. Decisions

1. **Cora runs locally only**, with an agent as the reviewer; `Cora Review` is no longer a required check (owner, 2026-12-31). An exception to the CodeCora standard for public repositories.
2. **iOS and Android builds are dropped** until mobile is scheduled (owner, 2026-12-31).
3. **Speed first, in parallel**: only what the current phase needs is built, the rest is paused (owner, 2026-12-31). [LANES.md](LANES.md) has the lanes.
