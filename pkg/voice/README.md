# voice

Voice projects: a script of paragraphs, takes of each, one picked take per paragraph, and the whole with its captions. Also the voices that the user adds, and the voice tools for agents. Speaking itself is `ports.Synthesizer`; `apps/voiceover` joins it with this package.

## Parts

| File | What |
|---|---|
| `book.blood` | Projects and paragraphs, with what the picked take is to each (`Paragraph.heard`). `store.migrate(voice_schema())` once. `last_choice()` is the voice that a new project begins with |
| `engines.blood` | Servers and programs of the user, with the licence they declared. Keys are never in here, only the name of the entry (`OwnEngine.secret_name`) |
| `takes.blood` | `render`, `takes`, `pick`, and deleting |
| `sounds.blood` | The files in `<data folder>/voices`, mono WAV at 48 kHz in 24 bits |
| `reading.blood` | `reading(project)`: the picked takes in their places. `cues`, `srt`, `vtt` |
| `command.blood` | `CommandVoice`: a program of the user as a `ports.Synthesizer` |
| `tools.blood` | `voice_list`, `tts_generate`, `voice_take_pick` over the service `VoiceDesk` |

## Takes

A sound file is named after everything that decides how it sounds: engine and its version, voice, language, speed, quality, number of the reading, and text. So the same paragraph is spoken once, and two paragraphs with the same words share one file. `render(.., again: true)` makes another reading.

The first take of a paragraph's words is picked by itself. After that only `pick` changes it. An agent cannot change what the user picked, until the user changes the paragraph: then that pick says nothing any more. A take of old words stays, but `reading` does not use it. When the old words come back, so does the take that the user had picked for them, or else their last one.

Deleting a take, a paragraph or a project removes the rows, then each file that no other take uses. Call `store.scrub` afterwards, and `sweep_sounds` once when the app starts, before anything is spoken.

## A program of the user

The user gives the whole path and a fixed list of arguments. `{voice}`, `{language}`, `{speed}` and `{out}` are put in inside one argument; no shell reads any of it. The text goes to standard input. A WAV comes back on standard output, or in the file `{out}`. What it started ends with it. Both are ended when the time is over, when it sends more than 120 MB, or when `ports.SpeechPace` says no. It runs with the rights of the user: Crastu does not confine it, and the page has to say so.

## Agents

`voice_list` gives voices and licences, never what the user wrote. `tts_generate` adds paragraphs or takes and replaces nothing. An engine of the user is not offered to agents before the user allows it (`let_agents_use`), because it can cost money or run a program.
