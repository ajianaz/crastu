# Crastu

[![ci](https://github.com/ajianaz/crastu/actions/workflows/ci.yml/badge.svg?branch=develop)](https://github.com/ajianaz/crastu/actions/workflows/ci.yml)
[![licence](https://img.shields.io/badge/licence-Apache--2.0-blue)](LICENSE)

A personal voice and video studio for macOS, then Windows.

- **Dictation**: hold a key, talk, and clean text lands in any app.
- **Voice**: turn a script into a voiceover with preset voices or engines you add.
- **Auto-clipper**: find the best moments in a long video and reframe them into short clips with captions.
- **Editor**: a timeline for clips, voice, music and captions.
- **Memory and agents**: a local memory (uteke) and a built-in MCP server, so AI agents can work with your projects under the limits you set.

Built in [Blood](https://github.com/anomalyco/blood). Runs locally, sends no telemetry, and language models are bring-your-own-key.

[Quick start](docs/QUICK-START.md): install, permissions, first dictation. [Known issues](docs/KNOWN-ISSUES.md): what does not work yet.

## Status

Not released. Crastu moved from Rust and GPUI to Blood, a young language that is still pre-alpha, so the compiler version is pinned. The app is assembled with dictation and the auto-clipper. On Linux it was tried by hand in its real window, from a video to a finished clip, without sound and without finding faces, which need a Mac. On a Mac with macOS 15 every automatic test passes, but nobody has used it there yet; that test is described in [docs/MAC-TEST.md](docs/MAC-TEST.md). The plan is in [docs/BLOOD-PLAN.md](docs/BLOOD-PLAN.md) and what is being worked on is in [docs/LANES.md](docs/LANES.md).

| Part | State in Blood |
|---|---|
| Workspace, contracts between modules, one local gate, CI on Linux and macOS | Done |
| Dictation: hotkey, microphone, Whisper, cleanup, paste, history, pill | Built, not tried by hand |
| Main window, menu bar item, settings, model downloads | Built, not tried by hand |
| Agents: MCP server, permissions, approval window | Built, not tried by hand |
| Auto-clipper: reading a video, suggestions, preview, captions, export, check | Built, tried by hand on Linux only |
| Editor | Only its core: projects, edits, undo and the project file (`pkg/timeline`). No pages yet |
| Voice | Not started |

Finding faces, reading text in pictures and naming sounds use what macOS has built in (Vision and SoundAnalysis). There are no portable models for them, because the app is for the Mac.

Two parts stay outside Blood because nothing else exists: thin Objective-C shims for macOS, and prebuilt engines such as sherpa-onnx with ONNX Runtime. The Rust code (`crates/`, `xtask/`, `apps/crastu-*`) is frozen and stays only as the reference for the ports.

| Document | Content |
|---|---|
| [docs/QUICK-START.md](docs/QUICK-START.md) | Install, permissions, first dictation, offline, language model, agents |
| [docs/KNOWN-ISSUES.md](docs/KNOWN-ISSUES.md) | What does not work yet |
| [docs/RELEASING.md](docs/RELEASING.md) | How a release is signed, notarised and published |
| [docs/DESIGN.md](docs/DESIGN.md) | Design system v1: principles, tokens, components, screens |
| [docs/design/](docs/design/README.md) | Design boards as HTML and screenshots, tokens as JSON |
| [docs/BLOOD-PLAN.md](docs/BLOOD-PLAN.md) | The move to Blood: layout, module map, phases, risks |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Architecture: layers and rules, threads, data flows, storage and network, known limits |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Phases with goals, state and exit criteria |
| [docs/archive/ARCHITECTURE-rust.md](docs/archive/ARCHITECTURE-rust.md) | Architecture of the frozen Rust version, as a reference |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Decision log |
| [docs/research/](docs/research/) | Research notes by topic (auto-clipper, MCP, media pipeline, speech, Rust ecosystem), each with a prior-art table and sources |

## What an agent can see

An AI agent reaches Crastu only while "Let agents connect to this app" is on. `project_list`, `job_status` and `export_check` only read and answer without asking. The tools below give away private text, read a file or write one, so Crastu shows a window and asks every single time; no setting turns that off, and without the app running they are refused:

- `dictation_history_search`: the full text of the dictations that match, with the app they went to, the language and the time. At most 50 entries per call, and never a deleted one.
- `transcribe_file`: the full text of one sound or video file. The window shows the path the file really has, after links. The agent also learns whether the file is there and usable, once you have said yes. The file itself is not handed over. Only a paired agent can use it, and only the agent that started a job can ask for its text with `job_status`. The text and the path are never written to disk: they are in memory for an hour after the job ends, or until Crastu quits.
- `asset_facts`: what Crastu found in a video or sound file you imported: every word with its time, texts and faces in the picture, cuts and sounds. Without a file it lists the names of the imported files.
- `clip_list` and `clip_suggest`: the clips found in such a file, with what is said in them. `clip_suggest` starts a new search, and only a paired agent can use it. The window names the file.
- `asset_import`: imports a video file, as if you had chosen it on the Clip page. The window shows the path the file really has, after links, and another file put in its place is refused (but see the gap below). Files that are not named like a video, folders and everything in Crastu's own data folder are refused, and whether a file is there is only said after your yes. The agent gets the id of the film and can ask how far the reading is, not what is in it: for that it asks again.
- `clip_export`: writes an accepted clip into your clips folder, as the Clip page does. The window names the clip and its film. If another file lies where the film was, nothing is exported, and `export_check` refuses it too. The agent can choose the format and the captions, never the folder or the name. A serious problem that the check finds stops it, and only you can export anyway. The agent gets the name of the file and what the check found.
- `timeline_get`: one project of the editor, or the list of them: tracks, items and the names of its files, never their paths.
- `timeline_apply_edits`: changes a project in one step that you can undo. The window lists the changes, what is removed first. If the project was changed since the agent read it, nothing happens.
- `export_render`: writes a project into your clips folder. As with `clip_export`, only you can export in spite of a serious problem.

Only a paired agent can use these two, and only the agent that started an import or an export can follow or cancel it. You can stop both on the Clip page.

A search for clips asks the language model you set up for the text cleanup, so what is said in the video goes to that server. Without one, with "Clean up dictations" off, or with Offline on, rules on this computer choose the clips.

What you allow goes to the agent, and from there to the service the agent runs on. Crastu cannot take it back, and Offline does not cover it: it stops Crastu's own requests, not the agent's.

One gap is left, for `transcribe_file`, `asset_import`, `export_check` and `clip_export`: Crastu checks before and after it opens the file that it is still the one you agreed to, but a program on this computer that swaps the file and puts it back within that moment would not be noticed.

## Offline

With Offline on (Settings, Privacy, or `CRASTU_OFFLINE=1`, which counts before the setting), the app, the agent host and the model tool open no connection. A cleanup that is already with your language model when you turn it on may still finish, within seconds; running downloads stop. Dictation goes on with what is on disk. Each request that would have gone out is refused by name, such as "Offline: text cleanup from api.example refused".

## Development

You need Clang, git and Linux x64 or a Mac with Apple Silicon and macOS 15 or later.

```sh
sh scripts/ci/install-blood.sh "$HOME/blood" && export PATH="$HOME/blood:$PATH"
blood check && blood test
sh scripts/ci/local-gates.sh   # the merge gate: tests the committed HEAD in a clean worktree
```

See [AGENTS.md](AGENTS.md) for the workflow and the rules. Report security issues as described in [SECURITY.md](SECURITY.md).

## Licence

Apache-2.0. Every model Crastu ships or downloads allows commercial use; models with extra terms are labelled "Conditional" in the app.
