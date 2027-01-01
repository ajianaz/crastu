# Known issues

What does not work yet, or works differently than you may expect. [ARCHITECTURE.md](ARCHITECTURE.md#known-limits) has the limits for developers.

## Before the first release

- **Nobody has used Crastu on a Mac in daily work yet.** The automatic tests pass there; [MAC-TEST.md](MAC-TEST.md) lists what a person still has to check.
- There is no signed release. An app without an Apple certificate is blocked at its first start, and macOS may ask for the permissions and the Keychain again after every new build. If a permission is on and does not work, remove Crastu from that list and add it again.
- How fast a dictation appears is not measured on a Mac. The goal is under one second for ten seconds of speech on an M1. The History page shows the time for each text.

## Dictation

- The text comes after you let go of the key. Crastu does not show words while you speak.
- One recording is at most five minutes long. It then ends by itself and becomes text.
- You choose one language, or Detect, which looks at each recording on its own. Crastu cannot be told to choose between two.
- The start of the first word can be missing when a microphone starts slowly, above all with Bluetooth. "Keep the microphone ready" in Settings, Dictation is meant for that.
- With "Keep the microphone ready" on, macOS shows its microphone indicator all the time, Bluetooth headphones play with lower quality, and the Mac may not go to sleep by itself. It was tested with a microphone made of code only, not with a real one.
- Nothing is inserted while a password field is active. The pill says so, and ⌃⌥V pastes the text later.
- Dictation stands still while the dialog to choose a file is open.
- When the sound system of macOS is stuck, opening the microphone can hold Crastu's window for about five seconds. With "Keep the microphone ready" on, this can happen once without a key press; Crastu then waits ten minutes before it tries again by itself. The dictation key still tries at once.
- The dictionary changes how a word is written, not what the speech model hears. A word that comes out as something quite different stays wrong, and a repeated mistake cannot be given a correction of its own.
- The time shown for a text ends when Crastu starts to paste it. An app that is slow to draw it adds its own time. A text that you paste again, bring back or transcribe again has no time.

## Language model

- With a language model on, the text waits for its answer. A slow server makes every dictation slow.
- The words of your dictionary go to that server with each dictation.
- With the model turned off for an app, no text is sent from there. Crastu may still look up the name of the server, as it does for any dictation while the model is on.

## Updates

- Crastu tells you about a newer version and opens its page. It does not download or install it.
- Versions that are marked as a pre-release on GitHub are not found.

## Clips

- A video that an earlier version read has its faces only coarsely, so the crop does not follow somebody who walks. "Look for faces again" on the Clip page reads them anew. Crastu cannot tell which videos need it.
- HDR videos above 30 frames a second play at 30 in the preview until their smaller copy is made. Exports have every frame.

## Voice

- The time until a take is there depends on the computer and is not measured on a Mac yet.
- A sentence that is being spoken is finished before a stop or a dictation takes effect on the voice model.
- Offline also stops a voice server on your own computer.
- MP3 needs FFmpeg. M4A needs macOS or FFmpeg.
- A paragraph has at most 5,000 bytes and a project at most 2,000 paragraphs.
- One export has at most half an hour of sound. The page says so when a script gets longer. A project cannot be divided with one click: duplicate it, and delete one half in each.
- Import reads plain text only, in UTF-8.

## Edit

- Images, titles and turning the picture are not there yet.
- The timeline shows names, no small pictures and no sound levels.
- Faster or slower sound changes its pitch.
- The preview plays at the level of the tracks. The exported file is brought to the level of social media.
- Captions keep the length the project had when they were added.
- Undo goes back to when Crastu was started, not further.
- Sound that was imported for a project is listed on the Clip page too, where nothing can be done with it.
- A dictation, or the file dialog, pauses the preview. It does not go on by itself.

## Agents

- `crastu host`, without the app's window, refuses everything that needs your yes.

## Computers

- Apple Silicon and macOS 15 or later only. Windows is planned.

Something else? Open an [issue](https://github.com/ajianaz/crastu/issues). Settings, About, Copy diagnostics gives a text without your dictations to add to it. Security problems go the way [SECURITY.md](../SECURITY.md) describes.
