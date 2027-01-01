# voiceover

What is behind the Voice page: jobs that speak the paragraphs of a voice project and export the whole. `pkg/voice` has the projects and takes, and this package joins them with the engines, the mixer and the queue. The app does not use it yet.

## What an app provides

1. `store.migrate(voice.voice_schema())` in `crastu.database`, and `voice.sweep_sounds(data)` once at the start, before the jobs run.
2. Once, outside its threads: `sherpa.Tts`, `sherpa.VoiceModel.Loaded(config)` with the folder of `supertonic-3`, and `provider.SpeechServers.Live` over an `http.Client` that looks up addresses.
3. `VoiceJobs(place)` over its other workers. Each job opens the database for itself.
4. For agents, on the connection of the host: `AgentVoice(place)` and `voice.VoiceTools`.

## What a page calls

| For | Call |
|---|---|
| The voices, with licences and what is missing | `offers(place, .User)` |
| Generate, for all or one paragraph | `speak(paragraphs, own, .User, again)`. The result is a `SpeakResult` |
| Export | `export(order, place)`. The result is an `ExportResult` with the files and every licence |
| A server of the user | `voice.add_engine`, then `save_key`. `remove_engine` deletes the key too |
| Everything else | `pkg/voice` |

Results are JSON in `jobs.Status.Done`. A paragraph that has its take keeps it unless `again` is set. The voice model takes some 450 MB, so free it with `sherpa.VoiceModel.free()` when nobody has spoken for a while: no timer here does.

Keys are saved with the server that they are for, and never go to another one. `save_key` and the jobs may make macOS ask for the Keychain, so neither belongs on the thread of the interface.

An export is 48 kHz WAV in 24 bits at -14 LUFS unless the order says otherwise. MP3 needs FFmpeg; M4A is written by `afconvert` of macOS or by FFmpeg. A project can be half an hour long, because its takes are mixed in memory.
