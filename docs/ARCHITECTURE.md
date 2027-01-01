# Crastu architecture

How the Blood version is built today, read in the code on 2027-01-01. What comes next is in [ROADMAP.md](ROADMAP.md), why things are as they are in [DECISIONS.md](DECISIONS.md), how it looks in [DESIGN.md](DESIGN.md). The frozen Rust version is described in [archive/ARCHITECTURE-rust.md](archive/ARCHITECTURE-rust.md).

## What Crastu is

A desktop app for macOS, written in [Blood](https://github.com/anomalyco/blood) at the version pinned in `workspace.blood`. It does three things:

- **Dictation**: hold or tap a key, talk, and the cleaned text lands in the app in front.
- **Auto-clipper**: find good moments in a long video and export them as short clips with captions.
- **Agents**: an MCP server, so that an AI agent can use parts of Crastu within limits the user sets.

It also builds and runs on Linux x64, mainly for tests. There the macOS shims are stubs that answer "unsupported". Of the timeline editor everything but the page exists (`pkg/timeline`, `apps/film/project.blood`, `apps/editor`, `shell.Editor`); the app does not use it yet.

A Blood `service` is an interface, a `layer` is one implementation, and `provide { Layer } { .. }` makes it available to the code inside. Parts ask for services with `needs`. Tests provide fakes.

## Layers

```
apps/crastu            composition root: windows, threads, settings, database, agents
apps/clips             joins ingest, clipper, proxy, jobs and apps/film
apps/studio            the Voice page's worker: joins voice, apps/voiceover and jobs
apps/voiceover         joins voice, the speech engines, mix, media and jobs
apps/editor            projects: undo, autosave, media, exports, tools for agents
apps/film              joins render, mix and check: preview and finished file
pkg/views  pkg/design  what is drawn          pkg/shell  state of the pages, no ui
pkg/<feature>          dictation, ingest, proxy, clipper, mix, render, check, ...
native/<shim>          layers over macOS and sherpa-onnx
pkg/core               ids, time, the offline gate
pkg/ports              contracts
```

| Part | What it holds |
|---|---|
| `pkg/ports` | The contracts: `NetGate`, `Hotkey`, `Mic`, `Inserter`, `Permissions`, `Transcriber` (`ports.blood`), `Media` (`media.blood`), `WordFinder`, `PictureSense`, `SoundSense` and the `Facts` about a source (`facts.blood`), `MenuBar`, `Secrets`, `Synthesizer` and `SpeechPace` (`voice.blood`) |
| `pkg/core` | Ids, media time, asset kinds, and the offline gate (`net.blood`) |
| `pkg/store`, `pkg/jobs`, `pkg/logs` | Data folder, settings, schema and history; the job queue; the log folder of each run |
| `pkg/dictation`, `pkg/cleanup`, `pkg/provider` | The dictation state machine; cleanup rules; the user's own language model and voice server over HTTP |
| `pkg/utterance`, `pkg/voice` | Sentences, numbers in words and joining of speech; voice projects, takes, captions, voice programs of the user, tools |
| `pkg/models` | The model catalogue and the verified download |
| `pkg/update` | Asks GitHub which release is the newest |
| `pkg/ingest`, `pkg/proxy`, `pkg/clipper` | Facts about a video; smaller copies for the preview; suggestions and decisions |
| `pkg/media`, `pkg/media_base` | `ports.Media` over an FFmpeg program, and a WAV as MP3 or M4A; rules shared with `native/mac_media` |
| `pkg/render`, `pkg/mix`, `pkg/check` | Picture, sound, and the check of a clip |
| `pkg/timeline` | The core of the editor: project, edits, undo, project file |
| `pkg/agents`, `pkg/tools` | MCP, pairing, policy, activity log; two of the tools |
| `native/mac_input` | Hotkey, insertion, permissions |
| `native/mac_audio` | Microphone (`ports.Mic`) and sound output (`mix.Speaker`) |
| `native/mac_media`, `native/mac_vision` | AVFoundation; Vision and SoundAnalysis |
| `native/mac_shell` | Menu bar item, reopening the app, Keychain |
| `native/sherpa` | Speech to text (Whisper) and text to speech (Supertonic 3): C shims over sherpa-onnx |

C and Objective-C live in `native/` only. `apps/crastu/main.blood` provides the layers that call them.

### Rules the gate enforces

`scripts/ci/rules.sh`, run by `scripts/ci/local-gates.sh` and CI, fails when:

- a `.blood`, `.c`, `.h` or `.m` file under `pkg`, `native` or `apps` has more than 500 lines;
- a manifest in `pkg` or `native` does not declare `caps`, or depends on `ui` outside `pkg/design`, `pkg/views` and `pkg/views/demo`;
- one of the features `dictation`, `voice`, `clipper`, `timeline`, `ingest`, `proxy`, `mix` depends on another. The one exception is `clipper` on `timeline`;
- a colour literal is in `apps` or `pkg/views`, or a font face or size is in `apps/crastu` or `pkg/views`, outside tests;
- GPUI is named in the Blood code;
- code outside `pkg/models`, `pkg/models/cli`, `pkg/provider`, `pkg/update` and `apps/crastu` can reach the network, a file there that does so never names `NetGate`, or C or Objective-C connects at all (`scripts/ci/network-rule.sh`).

These are text checks. They do not look at `caps` or dependencies of the apps, at features outside that list (`check`, `render`, `tools`, ...), at licences, or at whether C stays in `native/`. Review covers those.

## Threads

The interface's thread runs `apps/crastu/app.blood`. Each round polls the hotkey, the microphone and the menu (at least every 30 ms), draws, and inserts text. It does not wait for the other threads. Two things do hold it up: an insertion, which can take seconds, and the system's file dialog.

`apps/crastu/compose.blood` starts the others:

| Thread | Work | Code |
|---|---|---|
| speech | Loads the model, transcribes and cleans dictations | `speech.blood` |
| desk | The app's database connection for history, agents and saved jobs | `desk_work.blood` |
| cutting | Orders from the Clip page; a second task waits for the file dialog | `clip_desk.blood`, `apps/clips/work.blood` |
| editing | The projects of the Edit page; a second task writes them, a third waits for the file dialog | `edit_desk.blood`, `apps/editor/work.blood` |
| voices | Orders from the Voice page; one task for dialogs, one for the Keychain and tests of engines. The voice model itself has a thread of its own in the shim | `voice_desk.blood`, `apps/studio/work.blood` |
| engines | Job slots (3 CPU, 1 GPU, 1 for copies), 2 readers of films with a connection each, 1 for speech in files | `engines.blood` |
| addresses | Looks up the cleanup server's address when a recording starts | `text_model.blood` |
| keys, trials | The Keychain; the "test" button of the cleanup model | `keys.blood`, `trials.blood` |
| updates | The check for a newer version, when asked or once a day | `updates.blood` |
| host | Answers agents, one task per connection | `host_switch.blood`, `agent_host.blood` |
| player | Two tasks: sound, whose clock leads, and picture | `apps/film/playing.blood` |
| journal | Writes the log folder (started in `main.blood`) | `journal.blood` |

The shims own the system's threads and never call Blood from them. The hotkey's event tap queues key events (`native/mac_input/c/hotkey_mac.c`), and the audio thread fills a ring buffer (`native/mac_audio/ring.c`). Blood polls both.

**Dictation goes first.** While the user dictates, reading films, making proxies and transcribing files wait between steps (`quiet.blood`): at most 120 s for one stage of a dictation, and after a minute of waiting they run for a second. Exports do not wait but run at low priority. There is one player for clips, takes and projects. Opening the microphone pauses it, whatever it plays, and nothing starts it meanwhile (`HushingMic` in `clip_outside.blood`, `QuietPlayer` in `edit_desk.blood`). `Asked` knows whose turn it is: on the Edit page only the editor gets the player, elsewhere only clips and takes.

**Quitting** (`app.finish`, then the end of `run_parts` in `compose.blood`):

1. The hotkey and the microphone stop. Finished recordings get up to 10 s to become text. That text goes to the history and is not inserted.
2. The speech line closes. Then, before anything that may end the process, the editor stores the last edit and its thread is waited for, up to 10 s. The Voice page gets 5 s to store its scripts. The Clip page and the player close. The clip thread stores what the user did last.
3. Jobs are cancelled. Open approval questions are answered with no. The desk closes last.
4. The desk gets 5 s to write, every other thread 1.5 s. If one is stuck, the log is closed and the process exits. Otherwise all are joined.

Only one app runs per data folder (`single.blood`, `app.lock`). A second start asks the first to open its window.

## Data flows

### A dictation

1. Key down: `Inserter.focused` notes the app in front and the microphone opens. Without an installed model it refuses (`GuardedMic`, `speech.blood`). With "Keep the microphone ready" on (off by default) it is open already, and the recording begins with the 400 ms before the key and everything since, which are kept in memory only (`pkg/dictation/warm.blood`).
2. `pkg/dictation/driver.blood` collects samples, mono at 16 kHz. `machine.blood` holds the rules, without I/O.
3. Key up: the recording goes to the speech thread and through Whisper (`native/sherpa`). There is no partial text.
4. `Cleaner` applies the rules of `pkg/cleanup`, with a style for the app in front (the user's choice, else `Style.for_app`) and the user's dictionary (`dictation.vocabulary`). If the user has set up a language model and allows it in this app, it is asked with a limit of 2 s. On any failure the rules' text is used.
5. The text goes to the history first and is then inserted: paste with the clipboard restored, or typing (`native/mac_input`). The time from the key up until then is kept with the entry (`pkg/dictation/wait.blood`), shown in History and written to the log as `wait_ms`.

A text that could not be inserted is kept for another try. A recording that gave no text stays in memory for a limited time, so that it can be transcribed again.

### From a video to a clip

1. `ingest.import` identifies the content by a fingerprint. The stages Probe, Cuts, Words, Sounds, Faces and Texts are jobs, and each result is stored when its stage ends (`pkg/ingest/work.blood`).
2. `pkg/proxy` makes smaller copies of large videos. Only the preview uses them. An export always reads the original.
3. A search (`apps/clips/finding.blood`) needs the words. Fixed rules suggest clips, or the user's language model scores them. Without an answer from the model, the rules decide.
4. The user accepts, rejects, cuts by words, and picks layout, format and captions. `apps/film` turns that into one composition for both preview and file.
5. An export (`apps/film/make.blood`) renders into a work folder, and `pkg/check` sees every frame and sample. A finding of level P0 gives no file unless the user says "anyway". Then the H.264 MP4 moves to a free name in the clips folder.

Exports run one after the other. After a restart nothing goes on by itself.

### A project

1. The Edit page sends orders (`shell.Editor`) to the one worker of `apps/editor`, which changes projects with the rules of `pkg/timeline` and leaves a new snapshot. A drag is many orders and one step of undo.
2. Each change is on the disk a moment later, in a folder per project. The page shows that it is stored, or why not.
3. The player is the one of the Clip page. Entering the Edit page loads the project again, and leaving any page pauses it. The size of its pictures goes with the page (`EditPage` in `edit_desk.blood`).
4. An export is a job of the kind `editor.EXPORT` and goes through the same renderer and check as a clip.

### An agent's call

1. The agent's program starts `crastu mcp`, which speaks MCP over stdio and passes calls to a host over a Unix socket (mode 0600, same user only; `pkg/agents/ipc.blood`). It refuses while "Let agents connect to this app" is off, which is the default.
2. The host is the running app. Without it, `crastu mcp` starts `crastu host`, which has no window. The app ends that one when it starts (`apps/crastu/agent_host.blood`).
3. **Pairing** gives an agent a random token, shown once. Only its SHA-256 is stored (`pairing.blood`). An agent without one is a label, not an identity, and cannot start jobs.
4. `Host.call_as` (`pkg/agents/host.blood`) decides by the tool's risk: Read is always allowed; Change and Delete ask by default. The user can also let them through, or deny Delete, for all agents or for one. Tools marked `asks` ask every time, whatever the policy says. A call with `dry_run` of a tool that has one counts as Read.
5. **Approval**: the call waits on a board and the app opens a window (`approvals.blood`). Closing it means no, and so does having no app. After a yes the token is checked again.
6. The call runs and the activity log gets a line with tool and decision.

| Tool | Risk | Asks every time | In |
|---|---|---|---|
| `project_list`, `job_status` | Read | no | `pkg/agents/tools.blood` |
| `job_cancel` | Change | no | `pkg/agents/tools.blood` |
| `dictation_history_search`, `transcribe_file` | Read | yes | `pkg/tools` |
| `asset_facts` | Read | yes | `pkg/ingest/tools.blood` |
| `asset_import` | Change | yes | `pkg/ingest/import_tool.blood` |
| `clip_list` | Read | yes | `pkg/clipper/tools.blood` |
| `clip_suggest` | Change | yes | `pkg/clipper/tools.blood` |
| `clip_accept`, `clip_reject`, `clip_move` | Change | no | `pkg/clipper/tools.blood` |
| `clip_export` | Change | yes | `pkg/clipper/export_tool.blood` |
| `timeline_get` | Read | yes | `apps/editor/tools.blood` |
| `timeline_apply_edits` | Change | no | `apps/editor/tools.blood` |
| `export_render` | Change | yes | `apps/editor/tools.blood` |
| `export_check` | Read | no | `pkg/check/tool.blood` |

`voice_list` (Read), `tts_generate` and `voice_take_pick` (Change) are in `pkg/voice/tools.blood`, with what they need in `apps/voiceover/agents.blood`. They follow the same rules for asking as the other tools, and an engine of the user's only speaks for agents when the user allowed that.

An agent sees only the jobs it started. What `transcribe_file` heard stays in memory and is never stored.

An import and an export are orders to the worker of the Clip page (`apps/clips/errands.blood`), not jobs of their own beside it: same line, same check, shown on the page. Each gets an id of its own for `job_status` and `job_cancel`, because a film is read in several jobs and an export that waits has none yet.

`transcribe_file` and `asset_import` take a path (`pkg/agents/files.blood`). Links are resolved before the question, and the identity of the file goes with it, so another file at that path is refused after the yes. An export or a check for an agent is tied to the file whose content was read (`apps/clips/own_file.blood`); one that was only touched or copied back is read as a whole to compare. `ingest.OnlyThese` looks at the file around every opening, and only a swap there and back between two looks stays unnoticed. What is missing or cannot be used is asked about too, and has one answer. So neither an unpaired agent nor one that is refused learns what is on the disk.

## Where data is

| What | Where on macOS | Code |
|---|---|---|
| Settings, database, models, proxies | `~/Library/Application Support/Crastu`: `settings.json`, `crastu.db`, `models/`, `proxies/`. `CRASTU_DATA` moves it | `pkg/store/paths.blood` |
| Projects of the editor | `projects/` in that folder, one folder each | `apps/editor/folder.blood` |
| The agents' socket | `crastu.sock` in that folder. Only `CRASTU_SOCKET` moves it, not `CRASTU_DATA` | `pkg/agents/ipc.blood` |
| The language model's key | Keychain, with the server it belongs to. It is not sent to another one | `apps/crastu/keys.blood` |
| Takes of voiceovers | `voices` in the data folder, private, until the take is deleted | `pkg/voice` |
| Keys of voice servers | Keychain, one per engine, with the server it belongs to | `apps/voiceover/engines.blood`, `apps/studio/deeds.blood` |
| Logs, one folder per run | `~/Library/Logs/Crastu`, or `CRASTU_LOG_DIR`. Home folder and secrets are masked | `pkg/logs` |
| Finished clips and projects | `~/Movies/Crastu` | `apps/clips/work.blood` |

Crastu creates the database for the user only (0600). The recorded sound of a dictation is not written to disk.

## Network and Offline

There is no telemetry. The app opens connections for four things:

- **Model downloads**, when the user asks (`pkg/models`): https only, also after redirects.
- **The user's language model**, if one is set up (`pkg/provider`, `apps/crastu/text_model.blood`): for cleanup, for scoring clips and for the test in Settings. This includes looking up its address. Plain http is allowed only to this computer.
- **Voice servers** that the user added (`pkg/provider/speech.blood`): the text of each paragraph that is spoken with one, and the test in Settings.
- **The check for updates** (`pkg/update`, `apps/crastu/updates.blood`): one request to GitHub's releases when the user presses the button, or once a day when they turned that on (off by default). It carries nothing about the user, the version or the computer. The answer is a version number; nothing is downloaded, and the button opens a fixed page.

Each request first asks `ports.NetGate`. With Offline on, the gate (`pkg/core/net.blood`) refuses, naming the purpose and the host only. Offline comes from `CRASTU_OFFLINE`, which locks the switch, else from the settings. Settings that cannot be read count as Offline. Turning it on cancels running downloads. A cleanup already on its way may finish.

Offline does not cover the agent itself: what it is allowed to read goes wherever it runs.

## macOS first, FFmpeg as the fallback

On macOS `mac_media.MacMedia` reads, writes and copies media. `media.WithFfmpeg` lies over it and asks FFmpeg only when the system answers `Unsupported`. Any other failure stands (`pkg/media/fallback.blood`). On Linux there is only FFmpeg.

Crastu ships no FFmpeg. It uses `ffmpeg` and `ffprobe` from four fixed folders of package managers (`apps/crastu/media_programs.blood`), never from the `PATH`. Without them, files the system cannot read fail with a message.

Faces, text in pictures and named sounds come from macOS only. Elsewhere sounds are told apart by level (`sherpa.Levels`).

## Models and licences

- The catalogue (`pkg/models/builtin.blood`) has three models. Whisper Small (376 MB, the default) and Whisper Large v3 Turbo (about 1 GB) are int8 builds under MIT. Supertonic 3 (about 400 MB) is under OpenRAIL-M, so it is Conditional: its restrictions are shown before the download, and the licence text comes with the files. Every file is pinned by size and SHA-256.
- An entry must name its licence and whether it allows commercial use. A catalogue with a `Denied` entry does not load (`catalogue.blood`).
- Downloads resume, and a file gets its final name only after its checksum matched (`download.blood`).
- The speech model is loaded once and shared by dictation and files (`native/sherpa/engines.blood`). The voice model is another one, with two threads of a low priority, and is freed when nobody has spoken for two minutes (`sherpa.VoiceModel`).
- A take keeps the licence of the engine that made it, and an export lists them (`apps/voiceover/exporting.blood`).
- `native/sherpa/pins.json` pins sherpa-onnx 2.0.1 (Apache-2.0) and ONNX Runtime 1.28.2 (MIT) with SHA-256. `scripts/bundle-mac.sh` puts the libraries, the fonts (OFL) and the licence texts into the app.

## Known limits

- **Nobody has used it on a Mac yet.** Every automatic test passes on macOS 15; [MAC-TEST.md](MAC-TEST.md) lists what a person must check. Latency and preview speed are not measured there yet; History shows the latency of each dictation.
- The app is signed ad hoc and not notarised. macOS blocks the first start and may ask for permissions again after each build.
- Apple Silicon and macOS 15 or later only.
- Dictation stands still while the file dialog is open.
- The picture follows a person who walks only as well as the faces are found, which was tried with drawn films and not yet with real ones. Nobody knows who talks: the one who is seen longest and largest counts.
- How loud a source is over its length is not measured, so `Source.levels` is empty (`apps/clips/README.md`).
- HDR above 30 frames a second is previewed at 30 without a proxy ([PREVIEW.md](PREVIEW.md)). Exports have every frame.
- A windowless host (`crastu host`) refuses everything that needs a yes.
- Blood is pre-alpha, so the compiler is pinned and upgrades are done on purpose.
