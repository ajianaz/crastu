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

## Wave 2: the ports, at the same time (merged, review fixes follow)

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
| 3 | Views and wiring are merged: the app is one program. Running: menu bar item, reopen and Keychain (`feat/mac-shell`, `native/mac_shell`); model choice, cleanup provider, agent host switch, approval dialog and fonts (`claude/blood-shell`) | Waves 1 and 2 are merged |
| 4 | Removal of the Rust code, ARCHITECTURE.md for Blood | The ports are merged and the owner agrees |
| 5 | Hands-on test on the owner's Mac: permissions, hotkey, paste, microphone, speed | The app is assembled |

## Paused until something needs it

Windows, mobile, and the features of B3 to B6 that did not exist in Rust.
