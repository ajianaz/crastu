# voiceover

What is behind the Voice page: jobs that speak the paragraphs of a voice project and export the whole. `pkg/voice` has the projects and takes, and this package joins them with the engines, the mixer and the queue. `apps/studio` joins it with the page, and `apps/crastu/voice_desk.blood` with the app.

## What an app provides

1. `store.migrate(voice.voice_schema())` in `crastu.database`, and `voice.sweep_sounds(data)` once at the start, before the jobs run.
2. Once, outside its threads: `Exports.Live`, `sherpa.Tts`, `sherpa.VoiceModel.Loaded(config)` with the folder of `supertonic-3`, and `provider.SpeechServers.Live` over an `http.Client` that looks up addresses.
3. `VoiceJobs(place)` over its other workers, and under it `Turns`, which says whether a piece may be spoken now: `Wait` while the user dictates, `End` when the app ends. It answers at once and knows nothing of jobs: several speak at a time, and each asks for itself whether it was cancelled. Each job opens the database for itself.
4. For agents, on the connection of the host: `AgentVoice(place)` and `voice.VoiceTools`.

## What a page calls

| For | Call |
|---|---|
| The voices, with licences and what is missing | `offers(place, .User)` |
| Generate, for all or one paragraph | `speak(paragraphs, own, .User, again)`. The result is a `SpeakResult`, as JSON in `jobs.Status.Done`: the takes, and every paragraph that failed with the reason. Paragraphs that say "Not tried" belong to an engine that had no key, could not be reached, or failed three times in a row. The job fails only when no paragraph has a take |
| Export | `export(order, place)`, and when that job is done `exported(job)`: the files and every licence |
| Which paragraphs are out of date | `Paragraph.heard`: `Current`, `OtherVoice` (another voice, speed, language or engine is chosen now; it is exported as it is), `OldWords` (it is not exported) or `Nothing` |
| A server of the user | `voice.add_engine`, then `save_key`. `remove_engine` deletes the key too |
| Everything else | `pkg/voice` |

A paragraph that has its take keeps it unless `again` is set. The queue keeps its jobs in the database longer than a project lives, so a job has only ids and tickets. What an export made is kept in memory for the last 50, and not when Crastu starts again.

The voice model takes some 450 MB and is freed two minutes after the last sentence (`VoiceConfig.idle_ms`). It works on threads with a low priority, and `Turns` is asked between two sentences.

Keys are saved with the server that they are for, and never go to another one. `save_key` and the jobs may make macOS ask for the Keychain, so neither belongs on the thread of the interface.

An export is 48 kHz WAV in 24 bits at -14 LUFS unless the order says otherwise. MP3 needs FFmpeg; M4A is written by `afconvert` of macOS or by FFmpeg. A project can be half an hour long, because its takes are mixed in memory.
