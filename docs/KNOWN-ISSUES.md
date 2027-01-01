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
- Names and terms of your own have no page yet. They are a list in `settings.json`, in `~/Library/Application Support/Crastu`: `"dictation.vocabulary": ["Crastu", "Uteke"]`. Quit Crastu before you edit it.
- The time shown for a text ends when Crastu starts to paste it. An app that is slow to draw it adds its own time. A text that you paste again, bring back or transcribe again has no time.

## Language model

- With a language model on, the text waits for its answer. A slow server makes every dictation slow.
- With the model turned off for an app, no text is sent from there. Crastu may still look up the name of the server, as it does for any dictation while the model is on.

## Updates

- Crastu tells you about a newer version and opens its page. It does not download or install it.
- Versions that are marked as a pre-release on GitHub are not found.

## Clips

- The crop of a shot stands still. It does not follow a moving face.
- HDR videos above 30 frames a second play at 30 in the preview until their smaller copy is made. Exports have every frame.

## Agents

- `crastu host`, without the app's window, refuses everything that needs your yes.

## Computers

- Apple Silicon and macOS 15 or later only. Windows is planned.

Something else? Open an [issue](https://github.com/ajianaz/crastu/issues). Settings, About, Copy diagnostics gives a text without your dictations to add to it. Security problems go the way [SECURITY.md](../SECURITY.md) describes.
