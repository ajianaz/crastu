# Quick start

From nothing to your first dictation. You need a Mac with Apple Silicon and macOS 15 or later, and about 400 MB for the speech model.

There is no release yet. Until there is one, build the app yourself ([PACKAGING.md](PACKAGING.md)) or take the one from [MAC-TEST.md](MAC-TEST.md), and read [KNOWN-ISSUES.md](KNOWN-ISSUES.md).

## Install

1. Open the `.dmg` of the [newest release](https://github.com/ajianaz/crastu/releases/latest) and drag Crastu to Applications. An app you built yourself goes there too.
2. Open it. An app without an Apple certificate is blocked the first time: choose Open Anyway in System Settings, Privacy & Security.

## Set up

Crastu asks for these once. The setup opens the right page of System Settings for each.

| Permission | What for |
|---|---|
| Microphone | To hear you while dictating |
| Accessibility | To paste text into the app you are using. On newer versions of macOS it may be named "System & App Protection Override" |
| Input Monitoring | To notice the dictation key in any app |

Then the speech model is downloaded: Whisper Small, 376 MB. Whisper Large v3 Turbo makes fewer mistakes, takes about 1 GB and is slower; it is in Settings, Models and licences.

## Your first dictation

1. Click into a text field, in Notes for example.
2. Hold Right Option (⌥), speak, and let go. The pill at the edge of the screen shows that Crastu listens.
3. The text appears at the cursor. What was on the clipboard is still there.

Good to know:

- Settings, Shortcuts has other keys, and a mode where you tap once to start and once to stop.
- Settings, Dictation: choose your language. Detect can mistake a short sentence for another language.
- If a text did not land, ⌃⌥V pastes it again and ⌃⌥C copies it.
- If you pressed another key while talking, the recording stops. ⌃⌥Z brings it back while the pill offers it.
- History, on the Dictate page, has every text until you delete it. Choose one to see what was heard before the cleanup, and how long the text took to appear.
- A name comes out with the wrong spelling? Choose the text in History and press Add to dictionary, or open Dictionary at the end of Settings, Dictation. It counts from your next dictation on.
- For each app you dictated into, Settings, Dictation has a style (prose, chat, terminal, or automatic) and whether the language model may edit there.
- If the start of your first word is missing, try "Keep the microphone ready" there. It keeps the microphone open all the time, and the page says what that costs.

## Your first voiceover

1. Choose Voice at the left. The first time, press Download: the built-in voices are 402 MB, and the page shows their conditions.
2. Press New project and type a paragraph, or press Import script for a plain text file. An empty line begins a new paragraph.
3. Choose a voice, the language and the speed at the right, for the whole project or for one paragraph.
4. Press Generate all. Listen to a take with its play button. Generate take makes another reading, and the one you pick is used.
5. Press Export, and choose WAV, MP3 or M4A, and captions if you want them.

Speech from the built-in voices may be used commercially, under conditions. One of them is that you say that it was made by a machine. The page and the export show the conditions.

Settings, Voice engines adds a server with OpenAI's speech API, or a program on your computer. **The text goes to that server.** A program runs with all of your rights, so add only what you trust.

## Offline

After the model is downloaded, dictation needs no network. Crastu connects to the internet only for:

- model downloads that you start,
- the language model, if you set one up,
- a voice server, if you added one,
- the check for a newer version, when you press the button in Settings, About, or once a day if you turn that on.

Settings, Privacy has a switch Offline that stops all of them, and a list of what it refused.

## A language model for cleaner text (optional)

The cleanup on this computer removes filler words and writes spoken punctuation. A language model can also fix sentences. **The text of your dictations and the words of your dictionary then go to that server**, never the sound.

1. Settings, Dictation, Language model: choose the kind of server. OpenAI-compatible fits OpenAI, OpenRouter, Groq, Ollama, LM Studio and others.
2. Type the address and the model's name, and press Save server.
3. Paste your key and press Save key. It is kept in the macOS Keychain. A server on your own computer often needs none.
4. Press Test, then turn on "Also edit with a language model".

If the server does not answer, the text is pasted as the rules on this computer made it.

## Edit a film

1. Edit in the bar on the left, New project: give it a name and a shape.
2. Import videos and sound. The files stay where they are. The plus next to a file puts it on a track.
3. Drag an item to move it, and its edges to shorten it. S splits at the playhead, Delete removes, and with Shift the gap closes. ⌘Z takes a step back. The right side has speed, volume, fades and the crop.
4. Captions, Add captions: what is said appears on the picture. Click a word there to correct it.
5. Export writes an MP4 to Movies, Crastu, after the same check as for a clip.

A voiceover that you exported on the Voice page is a file like any other: Import it, add a voice track, click its name and press the plus next to the file.

On the Clip page, Edit as project opens a clip here. Everything works without a mouse too: click the timeline once or go there with Tab, then the arrow keys choose, with ⌘ they move the item, and [ and ] set its start and end to the playhead. Each change is stored at once.

## AI agents (optional)

1. Settings, Agents: turn on "Let agents connect to this app".
2. The last page of the setup shows a command for Claude Code, with the path of your app. For an app in Applications it is:

   ```sh
   claude mcp add --transport stdio crastu -- /Applications/Crastu.app/Contents/MacOS/crastu mcp
   ```

3. Some tools need a paired agent. Pair it on the same page, and put its token in the `env` block of the agent's MCP configuration as `CRASTU_AGENT_TOKEN`.

Crastu shows a window and asks each time an agent wants something private, such as your dictations. [What an agent can see](../README.md#what-an-agent-can-see) has the details.

## Remove Crastu

Delete the app, and then `~/Library/Application Support/Crastu` (settings, dictations, models) and `~/Library/Logs/Crastu`. Remove the key of a language model in Settings first, so that it leaves the Keychain.
