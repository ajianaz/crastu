# Lanes

How the Blood rewrite runs in parallel. One integrator owns `pkg/ports`, the gate, CI and the merges; every lane is one agent in one worktree with its own folders, so lanes do not touch the same files.

## Wave 1: B1, the dictation spike

| Lane | Branch and worktree | Owns | Delivers |
|---|---|---|---|
| Input | `feat/mac-input`, `../crastu-wt/mac-input` | `native/mac_input` | Hold-to-talk event tap, focused app, paste with clipboard restore, typing fallback, permissions |
| Audio | `feat/mac-audio`, `../crastu-wt/mac-audio` | `native/mac_audio` | Microphone to 16 kHz mono in a ring buffer |
| Speech | `feat/speech`, `../crastu-wt/speech` | `native/sherpa`, `scripts/fetch-native.sh` | Whisper through sherpa-onnx, loaded once; pinned binaries for Linux and macOS |
| App | `feat/app`, `../crastu-wt/app` | `pkg/dictation`, `pkg/design`, `apps/crastu`, `scripts/bundle-mac.sh` | The dictation state machine with fakes, tokens, the pill, the composition root, the app bundle |

The lanes meet only in `pkg/ports`. The app lane works against fakes until the integrator wires the real layers.

## Flow

1. A lane commits in its worktree and runs the gate.
2. A fresh agent reviews the lane's diff with Cora; the lane fixes major and critical.
3. The integrator merges the lane into the integration branch, runs the gate on the result and pushes. The macOS job then compiles and tests the shims.
4. The worktree is removed and the next slice starts from the integration branch.

At most four lanes at once: that is what one integrator can review, and what a 4-core machine builds without slowing every lane.

## Next waves

| Wave | Lanes | Starts when |
|---|---|---|
| 2, still B1 | Wiring in the app; Whisper Small and Turbo comparison; the owner's hands-on test on the Mac | Wave 1 is merged and the macOS job is green |
| 3, B2 | Store and settings; models and download; shell and onboarding; cleanup providers; MCP | B1 is a go |

## Paused until something needs it

Pairing and approval policy, flight recorder, diagnostics, crash handler, Windows, mobile, everything in B3 to B6.
