# studio

What is behind the Voice page and Settings, Voice engines: the real `shell.Voices`. It joins `voice`, `apps/voiceover`, `jobs` and the page. It has no windows and does not depend on `ui`. What the page calls is in `pkg/shell/voice_data.blood`.

## For the app

| Provide | What it is |
|---|---|
| `Board.Live` | What the threads share. Once, outside of them |
| `PageVoices` | The page's service, for the interface's thread |
| `voiceover.VoiceJobs(place)`, over the app's `jobs.Worker` | Speaks and exports |

| The app fills | How |
|---|---|
| `Dialogs` | Choosing a text file and a folder, and showing a file. They may block: they have a thread of their own |
| `Listen` | The app's one player. `play` is false while the user dictates. `now` is without a take while the player has something else |
| `voiceover.Exports`, `provider.SpeechServers`, `ports.Secrets`, `jobs.Queue` | As everywhere |

Add `studio_schema()` and `voice.voice_schema()` to the tables of the app. Fork `work(place)`, `do_deeds(place)` and `ask_dialogs()` once each. To quit, call `shell.leave_voice`, then `Board.close()`, and wait for `Board.is_stored()`: then everything the user did is in the database. It stays false when `work` ended without having stored all. The other two threads may still wait for a server or the Keychain, and can be left behind.

## How it works

- **The interface never waits.** `order` puts the order in a line and returns. `work` is the one that opens the database for the page. It does everything that waits, and then publishes one whole snapshot. A script of 2000 paragraphs is taken over in `speed_tests.blood`.
- **Changes by others are seen**: the state of the tables is looked at five times a second, so a take that an agent made appears. Its job is not shown as progress.
- **A new take in the voice of now** takes the place of a picked one in another voice, because the user asked for it. Jobs of agents never do that.
- **A key** goes to the Keychain with the server's origin. `studio_keys` notes only that there is one, so nothing asks the Keychain to draw a page. A key is never sent to another server.
- **What was deleted** is cleaned out of the files of the database ten seconds after the last deletion, and not while something speaks or is exported. `studio_scrub` keeps what is owed over a restart.
- **The end**: jobs are stopped first, then the orders that wait are stored, then the keys. A test of an engine is given up.
- **Without a database**, or while another program locks it, what was typed waits in its order and is stored when the database works again. The page is told once, and shows its own text until then. Of one paragraph only the last text waits. Every other change is refused, and so are `Speak` and `Export`, which would use the old words, and the page says that nothing was changed. When the app ends, every change waits, for ten seconds at most.
- **Every order has one answer**, with the id of what it made or why it was refused. It is handed over with the snapshot that has the change.
- **A text that cannot be a paragraph** is in `studio_drafts` until it can, or until its paragraph or project is deleted. One over `shell.LONGEST_DRAFT` is not kept, and the page says so.

## Tests

`blood test apps/studio` has the real database, jobs and export, with a server that is made up. `apps/crastu/voice_page_tests.blood` goes the whole way over the page, also with the real model (`--tag model`).
