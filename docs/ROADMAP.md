# Crastu roadmap

Last updated 2027-01-01. This page holds the phases, their state and their exit criteria. [ARCHITECTURE.md](ARCHITECTURE.md) explains the packages it names, [DECISIONS.md](DECISIONS.md) records why, [BLOOD-PLAN.md](BLOOD-PLAN.md) is the plan of the move from Rust to Blood (decision 42), and [LANES.md](LANES.md) says who works on what.

Progress lives in the GitHub [milestones](https://github.com/ajianaz/crastu/milestones). Each phase below has one milestone.

## How to read the states

| State | Meaning |
|---|---|
| Built | The code is in the app and its automatic tests pass, on Linux and in the full macOS run of 2027-01-01 (commit `46c106e5`, 1864 tests) |
| Partly | Some of it is built. The row says what is missing |
| Parts only | Packages exist and are tested, but the app does not offer the feature |
| Not started | No Blood code |
| Paused, Cut | Left out on purpose, for now or for good |

**Nothing has been tried by hand on a Mac yet**, whatever its state. "Built" says that the tests pass, not that it works in daily use. The steps for a person are in [MAC-TEST.md](MAC-TEST.md). On Linux the auto-clipper was tried by hand in its real window, from a video to a finished clip, without sound and without finding faces. The Voice and Edit pages were tried the same way, from empty data to a WAV with subtitles and to a finished film, without sound and without the file dialogs, which Linux does not have.

## How the plan works

- **A phase ends when its exit criteria are met**, not on a date. Dates are deliberately absent: Crastu is personal-first and free, and the order matters more than the calendar.
- **Order changed on 2026-12-31** ([BLOOD-PLAN.md](BLOOD-PLAN.md), section 5): what existed in Rust was ported first, in parallel, and the hands-on test on a Mac comes at the end. So P0, P1 and P3 are built next to each other, and none of them is closed.
- **Design before code** (decision 13). Screens come from the design boards and are checked against [DESIGN.md](DESIGN.md).
- **Spikes before bets.** Anything with an unknown that could change the architecture gets a time-boxed spike with a written result in `docs/spikes/`.
- **Every module ships with its MCP tools** (decision 4). A feature is not done until an external agent can use it under the approval policy.
- **Licence gate on every model and dependency** (decision 2). Entries in the model catalogue carry a licence id and a commercial flag, and the native engines are pinned with theirs in `native/sherpa/pins.json`.
- **Releases start at P1.** P0 produces no release. Versions stay below 1.0 until the v1.0 criteria hold.

## Overview

| Phase | Outcome | Release | State | Still open |
|---|---|---|---|---|
| [P0 Foundation](#p0-foundation) | Workspace, core, agents, design system, shell | none | Built | Hands-on test on a Mac (#4, #7, #56) |
| [P1 Dictation](#p1-dictation-macos--v01) | Hold a key, talk, text lands in any app | v0.1 | Built | Hands-on test, latency on a Mac, signed release |
| [P2 Voice](#p2-voice--v02) | Script to voiceover with presets and user engines | v0.2 | Built | Hands-on test, judging the voices by ear |
| [P3 Auto-clipper](#p3-auto-clipper--v03) | Long video to short captioned clips | v0.3 | Built | Hands-on test, a 60-minute video on a Mac |
| [P4 Editor](#p4-editor--v04) | Timeline editing, render and export | v0.4 | Built | Hands-on test, smooth playback on an M1 |
| [P5 Windows](#p5-windows--v05) | Everything above on Windows | v0.5 | Not started, paused | Everything |
| [v1.0](#v10) | Stable formats and tools, audited, documented | v1.0 | Not started | |
| [Later](#later) | Dub, meetings, plugins, Linux, mobile, sync, cloning | | Ideas | |

Issues: #4, #7, #8 (the P0 epic) and #56 are open. #6, #22, #28, #29, #31, #32, #33, #35, #39 and #40 were closed on 2027-01-01.

## P0 Foundation

**Goal:** the skeleton every feature plugs into, proven on macOS, with the risky unknowns answered.

| Item | Packages or files | Issue | State |
|---|---|---|---|
| Workspace, pinned compiler, one local gate, repository rules | `workspace.blood`, `scripts/ci/` | | Built |
| CI: Linux on every push and pull request, macOS by hand or for a `mac-*` tag | `.github/workflows/ci.yml` | | Built |
| Contracts between the parts | `pkg/ports` | | Built |
| Ids and time, data folder, settings, history, job queue | `pkg/core`, `pkg/store`, `pkg/jobs` | | Built |
| Keys in the Keychain | `native/mac_shell` | | Built |
| Model catalogue with verified, resumable downloads, and its page in Settings | `pkg/models`, `pkg/models/cli`, `pkg/shell` | | Built |
| One loaded speech model for dictation and files | `native/sherpa/engines.blood` | | Built |
| Offline: one gate, the switch, the list of refusals | `pkg/core/net.blood`, `scripts/ci/network-rule.sh` | #22 | Built, closed |
| Agents: local socket, stdio MCP, pairing, approval policy, approval window, activity log | `pkg/agents`, `pkg/agents/cli`, `apps/crastu` | | Built |
| Log folder per run with redaction, crash note and diagnostics | `pkg/logs` | | Built |
| Design tokens, components, a gallery of every component, fonts | `pkg/design`, `pkg/views`, `pkg/views/demo` | #6 | Built, closed |
| Window, rail, sidebars, settings, onboarding, command palette, menu bar item | `pkg/shell`, `pkg/views`, `native/mac_shell`, `apps/crastu` | #7 | Built; the issue stays open until the hands-on test |
| Permission checks in onboarding | `native/mac_input`, `pkg/shell` | #56 | Built; open until tried with clean permissions |
| Hotkey and paste on macOS | `native/mac_input` | #4 | Built; open until tried by hand |
| Mixer: fades, ducking, limiter, loudness, one path for preview and export | `pkg/mix`, output in `native/mac_audio` | #33 | Built, closed |
| The same colours in preview, encoder and file | `pkg/render`, `apps/film` | #39 | Built, closed |
| iOS and Android compile check | | | Paused (decision 42) |

The spikes of this phase are in `docs/spikes/`: ONNX Runtime, video in the UI, media backends, mixer, renderer, Pocket TTS. They were done for the Rust version.

**Exit criteria**

1. The app opens on macOS with rail, left sidebar, content and inspector; theme (Graphite, Paper, Signal), font pairing and density switch live. [Built; not seen by a person on a Mac.]
2. Onboarding runs end to end with real macOS permission checks. [Built; hands-on test open, #56.]
3. `claude mcp add --transport stdio crastu -- crastu mcp` lists Crastu's tools in Claude Code, and a Change-tier call respects Ask, Auto and Deny. [Covered by tests of the Blood version, where Deny exists for Delete only (`pkg/agents/policy.blood`); Claude Code itself was tried with the Rust version only.]
4. All spikes have a written result and, where they change the plan, a decision in `DECISIONS.md`. [Done, except hotkey and paste, #4.]
5. CI is green on Linux and macOS. [Met. The iOS and Android compile check that belonged to this is paused.]

## P1 Dictation (macOS) — v0.1

**Goal:** the first useful release. Hold a key, talk, and clean text lands in the focused app, fully on device unless the user adds a provider.

| Area | Scope | Packages | State |
|---|---|---|---|
| Audio | Microphone at 16 kHz mono, level meter, a lost microphone is noticed | `native/mac_audio`, `pkg/dictation` | Built, with a microphone that is ready before the key (off by default, because macOS then shows its microphone sign all the time). Silero voice detection was dropped from the catalogue |
| Speech to text | Whisper Small and Large v3 Turbo through sherpa-onnx | `native/sherpa` | Built. Live partial text: cut (Whisper is not a streaming model). Cloud speech: not started |
| Input | Hold or tap a key, paste with clipboard restore, typing as the fallback | `native/mac_input` | Built |
| Permissions | Microphone, Accessibility, Input Monitoring: state and guides | `native/mac_input`, `pkg/shell` | Built |
| Cleanup | Rules without a key; Anthropic or an OpenAI-compatible server with one; a style for the app in front; vocabulary | `pkg/cleanup`, `pkg/provider` | Built, with a style per app that the user can set |
| Dictation UI | Pill, history with search, transcribe again, undo offer | `apps/crastu`, `pkg/shell`, `pkg/views` | Built. Each dictation shows how long it took from the key to the start of the paste |
| Memory | Full-text search over the history | `pkg/store` | Built. Embedded memory: cut |
| MCP | `dictation_history_search`, `transcribe_file` | `pkg/tools` | Built. `moments_search`: not started |
| Packaging | App bundle, update check | `scripts/bundle-mac.sh`, `scripts/release-mac.sh`, `pkg/update` | Built: the check tells about a new version and never installs one. A signed and notarised `.dmg` needs the owner's Apple certificate |

**Exit criteria** (1 to 4 need a Mac. Of 5 the quick start, the known issues and the release notes exist)

1. Works in VS Code, Chrome, Slack, Terminal, Notes and Mail without losing the clipboard.
2. Target latency: under 1 s from key-up to text for a 10-second utterance with Whisper Small on an M1 (measured and recorded; a miss is a decision, not a silent slip).
3. Works offline after the first model download; no network call without a provider configured.
4. A fresh install goes from download to first dictation in under 5 minutes, guided by onboarding.
5. Release notes, a README quick start and a known-issues list ship with v0.1.

## P2 Voice — v0.2

**Goal:** turn a script into a voiceover with built-in presets or an engine the user brings.

**State:** built on 2027-01-01. On Linux an Indonesian script was typed, spoken by the real model, played and exported, and Whisper heard the exported words as they were written. Nobody has listened to the voices on a Mac yet.

**Licence of the Supertonic weights**, read on 2027-01-01: OpenRAIL-M. Commercial use and redistribution are allowed (section 4) when its use restrictions are passed on, a copy of the licence comes along, and notices stay. Crastu downloads the files at a pinned revision, and shows the licence and its restrictions before the download. One restriction matters to users: generated speech must be disclosed as machine generated.

| Area | Scope | Packages | State |
|---|---|---|---|
| Contract | A synthesizer service with its languages, voices and speeds | `pkg/ports` | Built. No streaming, no cloning |
| Built-in | Supertonic 3, 10 presets, through sherpa-onnx; labelled Conditional (OpenRAIL-M) | `native/sherpa`, `pkg/models` | Built, with the official weights (401 MB) |
| User engines | A server with the OpenAI speech interface, or a program; the user declares the licence and the UI shows it (decision 7) | `pkg/voice`, `pkg/provider` | Built. The Crastu engine protocol: cut, a program does the same |
| Voice studio | Script editor, voice and speed per paragraph, takes with compare and pick, regenerate one line | `pkg/shell`, `pkg/views`, `apps/studio` | Built. 2000 paragraphs and 30 minutes of sound per project |
| Reading aloud | Numbers, money, dates and units in words, Indonesian and English | `pkg/utterance` | Built; its limits are in the package's README |
| Export | WAV, M4A and MP3 at −14 LUFS, SRT from the script timing | `apps/voiceover` | Built. MP3 needs an installed FFmpeg |
| Memory | Voice and settings per project | `pkg/voice` | Built |
| MCP | `tts_generate`, `voice_list`, `voice_take_pick` | `pkg/voice` | Built. Engines of the user are closed to agents until the user opens them |

**Exit criteria**

1. A 5-minute script renders with a preset, and a user-added local engine works through the same screen.
2. Every voice shows its licence; non-commercial engines are never offered for download by Crastu.
3. An agent can generate and pick a take through MCP under the approval policy.

## P3 Auto-clipper — v0.3

**Goal:** from a long video, suggest the best moments and export them as reframed, captioned short clips.

| Area | Scope | Packages | Issue | State |
|---|---|---|---|---|
| Media | Read, write and copy: Apple first on macOS, an installed FFmpeg for the rest | `native/mac_media`, `pkg/media`, `pkg/media_base` | | Built. Crastu ships no FFmpeg of its own |
| Reading a video | Cuts, words with times, sounds, faces, text in the picture | `pkg/ingest`, `native/mac_vision`, `native/sherpa` | #28 | Built, closed. Faces, text and named sounds need macOS |
| Proxies | Smaller copies for the preview | `pkg/proxy` | #32 | Built, closed |
| Scoring | The user's language model, or rules without one; earlier decisions count | `pkg/clipper` | #31 | Built, closed |
| Framing | One or two faces, or the whole picture | `apps/film` | | Built: the crop follows a face smoothly, and cuts to the other person where panning would be too fast. Films read before this need "Look for faces again" for the best result |
| Captions | Three styles, word by word, clear of what apps cover | `pkg/render` | #35 | Built, closed. No coloured emoji, and no shaping for Arabic, Hindi or Thai |
| Preview | Plays the clip as it will be exported, 30 frames a second or more | `apps/film` | #40 | Built, closed. Speed on a Mac is not measured ([PREVIEW.md](PREVIEW.md)) |
| Export | 9:16, 1:1 and 16:9, loudness at −14 LUFS, a check of every frame and sample | `apps/film`, `pkg/check` | #29 | Built, closed |
| Clip page | Suggestions with reasons, preview, accept or reject, cut by words, batch export | `apps/clips`, `pkg/shell`, `pkg/views` | | Built |
| Timeline projects | Each clip saved as an editable project | `pkg/timeline`, `apps/film`, `apps/editor` | | Built: "Edit as project" on the Clip page |
| MCP | `asset_import`, `asset_facts`, `clip_suggest`, `clip_list`, `clip_accept`, `clip_reject`, `clip_move`, `export_check`, `clip_export` | `pkg/ingest`, `pkg/clipper`, `pkg/check`, `apps/clips` | | Built |

**Exit criteria** (1 and 2 are covered by tests and the run on Linux, but not yet with a 60-minute video on a Mac; 3 is covered by tests)

1. A 60-minute talking-head video yields ranked candidates; a 1-minute clip exports with reframing and captions.
2. Without any provider, heuristics still produce usable suggestions.
3. Exported clips reopen as timeline projects (ready for P4).

## P4 Editor — v0.4

**Goal:** a timeline editor for clips, voice, music and captions, also drivable by agents.

| Area | Scope | Packages | State |
|---|---|---|---|
| Timeline | Tracks for video, voice, music and captions; trim, split, move, ripple, snapping; undo and redo; autosave | `pkg/timeline`, `apps/editor` | Built. Undo is in memory only: it goes back to when Crastu was started |
| Render | A composition and a time in, a picture out; frame cache; the same function for preview and export | `pkg/render`, `apps/film` | Built, for clips and for projects. No images, no titles, no rotation |
| Sound | Clips, fades, music ducking under voice, limiter, loudness | `pkg/mix`, `apps/film` | Built, for clips and for projects |
| Export | Presets per platform, in the background, with progress and cancel | `apps/editor`, `apps/film`, `pkg/jobs` | Built: shape, size and frame rate, with the check before the file is written |
| Integration | Voiceovers from P2 and clips from P3 drop straight onto the timeline | `apps/editor`, `apps/crastu` | Built: a clip becomes a project with one button, a voiceover is imported as a file |
| Editor UI | Timeline, viewer, media bin, inspector for the selected item | `pkg/shell`, `pkg/views` | Built; the hands-on test on a Mac is open. No suggestions for cuts |
| MCP | `timeline_get`, `timeline_apply_edits` (batch with dry-run diff), `export_render` | `apps/editor` | Built |

**Exit criteria**

1. A 10-minute project with four tracks plays back smoothly in preview on an M1 and exports correctly.
2. An agent's edit batch shows a diff, needs approval when policy says Ask, and is undoable in one step.
3. Project files reopen after an app upgrade (migrations tested).

## P5 Windows — v0.5

**Goal:** everything from P1 to P4 on Windows 11.

**State:** not started, and paused. Blood lists Windows as experimental, so its state is checked again before planning.

| Area | Scope |
|---|---|
| Input | Low-level keyboard hook, `SendInput` paste and typing, focus capture |
| Permissions | Microphone privacy settings, guidance where Windows needs it |
| Audio | WASAPI capture and loopback |
| Video | Reading and writing with FFmpeg or Media Foundation |
| Secrets | Windows Credential Manager |
| Packaging | Signed installer, update check |
| CI | Windows runner added to the required checks |

**Exit criteria:** the P1 to P4 exit criteria pass on Windows 11, and CI runs the full test suite on Windows.

## v1.0

Crastu reaches 1.0 when all of these hold:

1. Project and settings formats are stable, versioned and migrated automatically.
2. The MCP tool set is versioned; breaking changes go through a deprecation period.
3. A licence audit covers every shipped dependency and model, published in the repository.
4. An accessibility pass is done: keyboard-only use, screen reader labels, contrast in all three themes.
5. User documentation covers every feature, including setting up agents.
6. No known data-loss bugs; crash logs stay local and are shared only by the user.

## Later

Not scheduled. Each idea gets a design and a decision before it moves into a phase.

| Idea | Note |
|---|---|
| Dub and translation | Transcript, translate with the user's model, re-voice with P2 engines, lip timing |
| Meeting capture | System audio per app (ScreenCaptureKit on macOS), notes into memory |
| On-device voice cloning | Only with a model whose weights allow commercial use; Pocket TTS qualifies as an opt-in download with a consent dialog (decision 38, spike #27) |
| Plugins | WebAssembly components for light plugins; command engines for heavy ones |
| Linux | After Windows; Wayland input and paste need their own spike. Today it builds for tests |
| Mobile | Paused with decision 42 until it is scheduled |
| Memory | uteke is written in Rust, so it would be reached over MCP as a separate program ([BLOOD-PLAN.md](BLOOD-PLAN.md)) |
| Optional sync | To a hosted memory service, off by default |
| MCP over HTTP | Local Streamable HTTP on 127.0.0.1 with bearer token and Origin check, next to stdio |
| Web | Last of all platforms (decision 26). Dictation stays desktop-only |

## Work that runs through every phase

| Track | In every phase |
|---|---|
| Design | Screens for the phase from the design boards first; components go into `pkg/design`, never styled ad hoc |
| MCP | Each new module registers its tools, with risk tiers and tests |
| Memory | Each module decides what it remembers and how agents can query it |
| Licences | Model catalogue entries and native pins with licence and commercial flag |
| Quality | Tests in each package, the local gate green before merge, the macOS run before a hands-on test |
| Docs | [ARCHITECTURE.md](ARCHITECTURE.md), this page and [DECISIONS.md](DECISIONS.md) change with the code |

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Problems that only show on a Mac are found late | Rework across many parts | The macOS job tests every shim; [MAC-TEST.md](MAC-TEST.md) is the next step |
| Blood is pre-alpha and changes between versions | Breaking upgrades, compiler bugs | Exact version pinned; upgrades in a change of their own, between phases |
| macOS permissions confuse users, and macOS 27.3 split the one for pasting | Dictation looks broken | Onboarding checks each permission live; the 27.3 steps are in [MAC-TEST.md](MAC-TEST.md) |
| The app is not signed with an Apple certificate | macOS blocks the first start and asks for permissions again after each build | A signing identity before v0.1 |
| No FFmpeg is shipped | Some formats cannot be read on a Mac without it | Apple's frameworks first, a clear message otherwise; shipping an LGPL build is open (decision 37) |
| Supertonic upstream archived | No updates | The licence allows passing it on, the files are pinned by hash, and a synthesizer contract allows a replacement |
| No commercially clean cloning model in the installer | Feature gap against other apps | Keep cloning user-installed with licence badges (decision 7) |
