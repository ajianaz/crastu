# Lanes

How the Blood rewrite runs in parallel. One integrator owns `pkg/ports`, the gate, CI and the merges; every lane is one agent in one worktree with its own folders, so lanes do not touch the same files.

## Wave 1: B1, the dictation spike (merged)

| Lane | Branch and worktree | Owns | Delivers |
|---|---|---|---|
| Input | `feat/mac-input`, `../crastu-wt/mac-input` | `native/mac_input` | Hold-to-talk event tap, focused app, paste with clipboard restore, typing fallback, permissions |
| Audio | `feat/mac-audio`, `../crastu-wt/mac-audio` | `native/mac_audio` | Microphone to 16 kHz mono in a ring buffer |
| Speech | `feat/speech`, `../crastu-wt/speech` | `native/sherpa`, `scripts/fetch-native.sh` | Whisper through sherpa-onnx, loaded once; pinned binaries for Linux and macOS |
| App | `feat/app`, `../crastu-wt/app` | `pkg/dictation`, `pkg/design`, `apps/crastu`, `scripts/bundle-mac.sh` | The dictation state machine with fakes, tokens, the pill, the composition root, the app bundle |

The lanes meet only in `pkg/ports`. The app lane works against fakes until the integrator wires the real layers.

## Wave 2: the ports, at the same time (merged)

One cloud session per lane, on its own machine. A push runs CI on Linux only. The Rust crates in the last column are the specification.

| Lane | Branch | Owns | Ports |
|---|---|---|---|
| Data | `claude/blood-data` | `pkg/core`, `pkg/store`, `pkg/jobs` | core, store, settings, jobs, module |
| Models | `claude/blood-models` | `pkg/models` | models, models-http |
| Agents | `claude/blood-agents` | `pkg/agents` | host, ipc, mcp, the agent commands of the CLI |
| Logs | `claude/blood-logs` | `pkg/logs` | redact, logfiles, recorder, diagnostics, host-perf, procmem, crash |
| Mix | `claude/blood-mix` | `pkg/mix` | mix, loudness |
| Render | `claude/blood-render` | `pkg/render` | motion, render |
| Shell | `claude/blood-shell` | `pkg/shell` | app, shell-model, agents-model, models-model, controls (state only; views follow) |
| Text | `claude/blood-text` | `pkg/cleanup` | New: cleanup rules and bring-your-own-key providers |

## Flow

1. A lane commits in its worktree and runs the gate.
2. A fresh agent reviews the lane's diff with Cora; the lane fixes major and critical.
3. The integrator merges the lane into the integration branch, runs the gate on the result and pushes. At the end, a `mac-*` tag or a manual run starts the macOS job, which compiles and tests the shims.
4. The worktree is removed and the next slice starts from the integration branch.

Lanes on the integrator's machine are limited to four, so they do not slow each other down; cloud sessions have their own machine.

## Next waves

| Wave | Lanes | Starts when |
|---|---|---|
| 3 | Merged: views, wiring, menu bar item, reopen, Keychain, model choice, cleanup provider, agent host switch, approval window, fonts | Waves 1 and 2 are merged |
| 4 | Removal of the Rust code. ARCHITECTURE.md and ROADMAP.md describe the Blood version since 2027-01-01 | The ports are merged and the owner agrees |
| 5 | Next: the hands-on test on the owner's Mac, [MAC-TEST.md](MAC-TEST.md) | The app is assembled |

## Wave 6: the engines behind the clipper and the editor

Seven open issues, at the same time. They meet in `pkg/ports/media.blood` (files), `pkg/ports/facts.blood` (what is known about a source) and `agents.Toolbox` (tools). No lane waits for another: each tests against its own small fake of the services.

| Lane | Branch | Owns | Issue |
|---|---|---|---|
| Media | `feat/media` | `native/mac_media` (Apple), `pkg/media` (an FFmpeg program) | The `Media` service, for #28, #32 and export |
| Senses | `feat/senses` | `native/mac_vision`, word times in `native/sherpa` | `WordFinder`, `PictureSense`, `SoundSense`, for #28 |
| Ingest | `claude/blood-data` | `pkg/ingest` | #28 |
| Proxies | `claude/blood-models` | `pkg/proxy` | #32 |
| Check | `claude/blood-logs` | `pkg/check` | #29 |
| Scoring | `claude/blood-text` | `pkg/clipper` | #31 |
| Mix | `claude/blood-mix` | `pkg/mix`, `native/mac_audio` output | #33 |
| Render | `claude/blood-render` | `pkg/render` | #35 |
| Offline and tools | `claude/blood-agents` | `pkg/agents`, `pkg/tools` | #22, and the P1 tools `dictation_history_search` and `transcribe_file` |
| Pages | `claude/blood-shell` | `pkg/shell`, `pkg/views` | Clipper page, Settings Clipper and Storage |

An issue counts as done when each line of its "Do" and "Done when" is met by code and a test, or is listed by name as something only a Mac or the owner can show.

Merged on 2026-12-31, each after an independent review and a green gate: every lane in the table, and the gallery of every component (#6).

Two lanes joined the parts, both merged:

| Lane | Branch | Owns |
|---|---|---|
| Film | `claude/blood-render` | `apps/film`: from a clip to a composition, the player, and the finished file. Also #39 (preview and export show the same colours) and #40 (the frame rate of the preview, measured and stated) |
| Clips | `claude/blood-shell` | `apps/clips`: the real services behind the Clipper page and Settings, Storage |

`apps/crastu` provides both. The full run on macOS passed on 2027-01-01 (commit `46c106e5`: 1864 tests, none failed). What is left is the hands-on test in [MAC-TEST.md](MAC-TEST.md).

## Wave 7: what needs no Mac (merged)

| Lane | Branch | Delivers |
|---|---|---|
| Small gaps | `fix/small-gaps` | A message when Play waits for a dictation; the app ends when the log hangs |
| Timeline | `feat/timeline` | `pkg/timeline`: the model, edits, undo and project file of the editor, without an interface yet |
| Export | `perf/export` | `pkg/render/line.blood`: decode, draw and encode side by side, with the same pictures as before |
| Agent tools | `feat/agent-export` | `asset_import` and `clip_export`, which ask the user first |

## Finishing P1 to P4

The owner asked on 2027-01-01 to finish P1 to P4, tested without a Mac as far as that goes. So the voice studio is no longer paused.

Wave 8, at the same time (merged):

| Lane | Branch | Owns | Delivers |
|---|---|---|---|
| Dictation | `feat/dictation-v01` | `pkg/dictation`, `native/mac_audio`, the dictation settings, `pkg/update` | A style per app, a microphone that is ready before the key, the update check, a quick start and known issues |
| Voice engine | `feat/voice-engine` | `pkg/ports/voice.blood`, `native/sherpa`, `pkg/voice`, the catalogue entry | Supertonic 3 with its ten voices, engines of the user, a script with takes, WAV and SRT |
| Crop | `feat/follow-crop` | `apps/film` (framing) | A crop that follows a face |
| Editor session | `feat/editor-session` | `pkg/timeline`, `apps/editor`, `apps/film/project.blood` | A clip saved as a project, autosave, export, and the tools `timeline_get`, `timeline_apply_edits`, `export_render` |

Wave 9, on top of it (merged):

| Lane | Branch | Owns | Delivers |
|---|---|---|---|
| Voice page | `feat/voice-page` | `apps/studio`, the Voice parts of `pkg/shell` and `pkg/views` | Projects, script, takes, engines of the user, export, and the voice tools in the app |
| Edit page | `feat/editor-page` | The Edit parts of `pkg/shell` and `pkg/views`, `apps/crastu/edit_*.blood` | Timeline, viewer, media, captions, export, one player for three pages |

Each lane had an independent review and a second one of its fixes. Afterwards the whole was tried in its real window on Linux.

**What stays for the owner:** the hands-on test on a Mac, the Apple certificate with the signed and notarised release, and the judgement of voices by ear. A phase is only closed when its exit criteria in [ROADMAP.md](ROADMAP.md) are met, those included.

## Paused until something needs it

Windows and mobile.
