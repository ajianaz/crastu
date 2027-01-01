# shell

The state of the app window, without drawing. An app keeps one `shell.State`, draws the values below and passes every message to `shell.update`.

```blood
let s = shell.start()
r.next(mut s,
    { st, mut sh =>
        sh.window(.Main, "Crastu", 1280.0, 800.0)
        if st.tick_ms() is .Some(ms) { sh.every("tick", std.time.millis(ms.to_i64()), .Tick(ms)) }
    },
    { _w, st, mut v => draw(st, mut v) },
    { mut st, move msg, mut cmds =>
        if shell.update(mut st, move msg) is .Some(focus) { cmds.focus(key_of(focus)) }
    })
```

- **Views decide nothing.** Every `Button`, `Switch`, `Choices` and `NavItem` has its label, its state and the message it sends. Text fields send the whole new text.
- **Services** are in `services.blood`, plus `ports.Permissions`. The app provides them over the real packages; `shell.Fake` provides them in memory, with `shell.FakeControl` to set the scene.
- **`update` returns the focus** when it has to move: the palette field, a dialog, the token box, or the control that opened what just closed. For the last one a control names itself with `Msg.By`.
- **`Desktop.about()` tells the window about the app**: `executable`, the full path for the command that adds Crastu to an agent, and `has_fonts`, true once every file of `design.font_files()` is registered. Until then no font choice is shown.
- **A recording without a text**: pass its length to `State.show_spare` every turn. `Desktop.perform(.TranscribeAgain)` tries again, and `HistoryState.is_deleting_all` says when to forget the sound.
- **`AboutInfo.posting`** is what this macOS calls the permission to insert text; the setup shows it.
- **A finished dictation** is announced with `.History(.Refresh)`.
- **Never log `State` text**: it holds dictations. The types that hold one have no `Show` for that reason, and `Secret` shows a placeholder.

## Services that answer later

`update` calls only the services of `services.blood`. The key store, the test of the language model, the agent host, the requests of agents and the deletion of the whole history are in `outside.blood`, and one function talks to them:

```blood
// Once per turn of the loop, also while the main window is closed.
if shell.exchange(mut s, elapsed_ms) { /* draw the windows again */ }
```

Until the first `exchange`, the pages do not show the parts that need it, so an app without it promises nothing. None of these calls may block: they start work on another thread or return what is known.

| Call | When | The app |
|---|---|---|
| `Cleanup.key_status()` | every `exchange` | Returns what the key thread last knew: `.Busy`, `.Absent`, `.Saved`, the `origin` of a saved key, and a `problem` without the key |
| `Cleanup.save_key(key, origin)` | Save key | Stores both in one secret, so that they can never disagree. Is `.Busy` at once, then writes the system's key store on another thread: a keychain can wait for the user |
| `Cleanup.remove_key()` | Remove, and a new server | The same. Finish it before a later `save_key` |
| `Cleanup.test_cleanup(run, text)` | Test | One request with the stored settings on another thread, also while the model is off, with a time limit, after the same origin check as for a dictation. `.Failed` when the answer is not an edited text |
| `Cleanup.take_test()` | every `exchange` | Each outcome once, with its `run` |
| `AgentHost.host_status()` | every `exchange` | The real state: `.Running` only once the socket listens |
| `AgentHost.set_host(on)` | the switch, Try again | Starts or stops the host on another thread. At start the app itself starts it when `agents.host` is `true` |
| `Approvals.waiting()` | every `exchange` | The ids that still wait, oldest first. Leave one out as soon as its call was cancelled or the host stopped |
| `Approvals.details(id)` | once per id | The request. `about` is the tool's own description, never text from the caller |
| `Approvals.answer(id, allow)` | once per id | Wakes the thread that waits. Ignored for an id that is gone |
| `Wipe.kept_count()` | every `exchange` | The number of all kept dictations as last read; the question names it |
| `Wipe.delete_all()` | Delete all, confirmed | Is `.Running` at once, then deletes every entry on the desk's thread, also texts that wait in a file |
| `Wipe.scrub_words()` | Try now | Is `.Running` at once, then only tries to clear the files again; no entry is deleted |
| `Wipe.wipe_status()` | every `exchange` | `.Failed` when nothing was deleted; `.WordsLeft` while the files still have to be cleared, also after one deleted entry and after a restart; then `.Idle` |
| `Updates.check_updates()` | Check for updates | Starts one request on another thread, with a time limit |
| `Updates.consider_updates(daily)` | every `exchange` | With `daily`, starts one by itself when the last answer is a day old and Offline is off |
| `Updates.take_update()` | every `exchange` | Each outcome once. `asked` is false for a check that the app made by itself: its failure is not shown |

Send `.History(.Refresh)` after a deletion too: a text may have come in meanwhile.

### The Voice page and Settings, Voice engines

`voice_data.blood` has the service `Voices`, with a function of its own, `shell.exchange_voice(mut s)`. Call it once per turn of the loop, after `exchange`. Until the first call the window has no Voice page and no Voice engines settings. `shell.FakeVoice` provides it in memory; `FakeVoiceControl.step_voice` lets its work go on.

| Call | When | The app |
|---|---|---|
| `Voices.revision()` | every turn | Another number whenever the snapshot would say something new: cheap, a counter |
| `Voices.snapshot()` | when it changed | Hands over what the worker last published. Only the project on screen comes with its script, and only the paragraph on screen with its takes |
| `Voices.looks_at(project, paragraph)` | another one comes on screen | Publishes their details |
| `Voices.playback()` | every turn | The player: which take, whether it plays, and where |
| `Voices.order(number, o)` | after a click | Starts the work on another thread and returns. `VoiceOrder` says what each one means |
| `Voices.take_answer()` | every turn | What came of each order, by its number: done, what it made, or why not. It may come only when `snapshot` has the change |
| `Voices.take_problem()` | every turn | Why something did not work, once, as a sentence without a path |

- **Orders are numbered.** The page shows at once what an order does, and takes a snapshot only when its `orders_seen` has the last number. So an order that takes long has to count as seen when its work begins.
- **`PARAGRAPHS_SHOWN`** paragraphs are on screen at once, so that a script of 2000 stays quick.
- **The model of the built-in voices** is the catalogue's `supertonic-3`. While it is missing the page shows its card, which downloads it through `Models` like any other.
- **A typed key** is in the form only until it is saved, or until the page or the window is left. The rest of the form stays until the app says that the engine is saved.
- **Publish after every order**, also when it did nothing. While the database does not take an order, leave `orders_seen` before it.
- **What is typed is never lost** (`voice_text.blood`). A text that can be a paragraph is ordered with every key. Any other one (empty, over `LONGEST_PARAGRAPH`, or without a letter or a digit, the rule of `utterance.has_words`) stays in its field and goes to the app as `KeepDraft`, which gives it back in `OpenVoice.drafts` and `fresh`. One over `LONGEST_DRAFT` stays in the field only, and the page says that it is not kept. An order that is refused gives its text back to the field.
- **When the app ends**, call `shell.leave_voice(mut s)` once: it passes on the last orders, and adds the paragraph that was typed and not added.
- `Fit` marks a take of older words, or of another voice or speed. Both stay playable. Only a take of the words of now can be exported.

### The Clipper and Settings, Storage

`clips_data.blood` has two more services, `Clips` and `Storage`, with a function of their own:

```blood
if shell.exchange_clips(mut s) { /* draw the window again */ }
```

Call it once per turn of the loop, after `exchange`. Until the first call the window has no Clip page and no Clipper and Storage settings. `shell.FakeClips` provides both in memory; `FakeClipsControl.step` lets its work go on.

| Call | When | The app |
|---|---|---|
| `Clips.revision()` | every turn | Another number whenever the snapshot would say something new: cheap, a counter |
| `Clips.snapshot(all)` | when it changed | Hands over what the worker last published. Sources newest first; each one with all of its stages. After the first call only the sources that changed, with the ids of all in `order` |
| `Clips.looks_at(source)` | another source comes on screen | What is made for the page's sake, such as pictures, comes for it first |
| `Clips.playback()` | every turn | The player: which clip, whether it plays, the time in the clip and the picture |
| `Clips.order(o)` | after a click | Starts the work on another thread and returns. `ClipOrder` says what each one means |
| `Clips.take_problem()` | every turn | Why an order did not start, once, as a sentence without a path |
| `Storage.usage()` | every turn | As last measured. Measure on another thread; `limit_gb` is the limit in use |
| `Storage.clear_proxies()` | Clear proxies, confirmed | `usage().clearing` at once, then deletes on another thread |

- **Every order shows at once.** The page applies it to what it knows and works on with that; the next snapshot takes its place. Each order has a number, and a snapshot says in `orders_seen` up to which one it has them; the page shows the later ones on top of it. Give that number once the snapshot has the order, `.Running(0)` for a search and `.Waiting` for an export will do, and also when the order failed or did nothing: that takes it back. Say `take_problem` when the user should know. The player has no number: `playback()` says `playing` from the return of `order`, also while it loads.
- **Many films.** Sorting the clips and cleaning every text takes long with thousands of words. Call `shell.tidy(source)` on the worker's thread; the page does it itself for a source that comes without. With `order` set, a source that a seen order was about has to be among `sources`, also when the order did nothing.
- **`ClipsSnapshot.choosing`** is true while the file dialog is open, so that there is only one.
- **`Cut`, `Correct` and `SetLayout`**: each one makes the last export out of date: drop `Clip.export`, set `changed` and leave the score as it is.
- **`Clip.words`** are numbered as in the source, with at least one whole sentence before and after the clip; give more after each `Cut`, so that the user can go on. `Correct` changes what the captions say for a word, in every clip that has it; `heard` stays. Without words (`.None`) the page shows `transcript` and offers no cutting.
- **`FindClips`** has the user's wish and the longest length. The wish may be a text pasted from somewhere: it is data for the choice, never an instruction. `Private` keeps it out of the log.
- **`ClipsSnapshot.text_model`** says where the text model is, and has no default. The page says beside Find clips what is sent there, with and without a wish, for `.Elsewhere` and for `.NotKnown`. Say `.None` or `.OnThisComputer` only when that is certain.
- **`Finding.TooLittle`** instead of `.Done` when there is too little speech to look in. Give what was measured: the page says it and offers a clip by hand.
- **`Clip.near`** marks the ones just below the line of the picks. Send them along: the page marks them and can leave them out.
- **`Export`** gives the clips, the format, the captions and `anyway`. Each clip goes `.Waiting`, `.Running`, `.Checking` and then `.Done` or `.Stopped`, with the findings of the check in both. Without `anyway` a P0 finding means `.Stopped` and no file. Findings and `anyway` stay with the clip, so that the page can say it was exported regardless.
- **`Play`** comes again with another format or look while a clip plays: go on from the same time in the new one. The shell sends `Pause` when another clip, source or page comes on screen and with `.WindowClosed`.
- **Pictures** are images of the main window: `sh.upload_image(..)` and `sh.replace_image(..)`, or on a Mac `ui.ImageId.external(slot)`. The number is the `raw` of the `ui.ImageId`. Cut them to `s.clips.format`: the views stretch them over a box of 9:16, 1:1 or 16:9. They are gone when the window closes, so give 0 until they are made again.
- **`Calibration.may_hide`** is the engine's answer, not the shell's: agreement and decisions are for the rubric and model in use, with `accepted` and `rejected` counted apart. Only clips that this rubric and model scored, and that were not changed since, can count as low. The shell hides nothing without it, whatever is stored.
- **`Source.gone`** when the file is not where it was. Its clips stay; the page says that they cannot be played or exported and offers to choose the file again.
- **`Source.stages`** has every stage from the start, `.Waiting` first. Finding clips needs `.Words`; the others may fail.

| Key | Value |
|---|---|
| `clipper.format` | `9:16` (missing), `1:1` or `16:9` |
| `clipper.captions` | `bold` (missing), `highlight`, `karaoke` or `none` |
| `clipper.length_s` | `auto` (missing), `20`, `30`, `45` or `60` |
| `clipper.hide_low` | `true` when the user wants low scores hidden. It counts only while `may_hide` |
| `storage.proxy_limit_gb` | 5, 20, 50 or 100. Missing: the app's own limit, which the page then shows |

### The Editor

`editor_data.blood` has the service `Editor`, `editor.blood` the state of the page, `EditorState`, and one function between them:

```blood
if shell.exchange_editor(mut e) { /* draw the window again */ }
```

The app calls `shell.exchange_edit(mut s)` instead, once per turn on every page: it does this for `State.editor` and keeps the page in step. The page is offered once the service has answered. `shell.FakeEditor` provides the service in memory; `FakeEditorControl.step_editor` lets its work go on.

- **Orders** go through `e.ask(..)`, which numbers them. `orders_seen` says up to which one a snapshot has them, and `e.is_waiting()` whether some are still on their way.
- **A drag** begins with `e.grab()`. What `drag_item`, `drag_edge` and `slide` order until the next one belongs to it and becomes one step of undo. One that cannot be leaves the item where it was.
- **The view** is the page's own: the tool, `snapping`, `zoom` and what is selected. The playhead and what is stored are the service's.
- **`playback()`** is asked every turn and is cheap. `words()` is large: ask when `OpenProject.words` has another number.
- **`elsewhere`** is true while another Crastu has the projects. Nothing can be changed then.

The page on top of it, `Msg.Edit`:

- **`edit.blood`** has the messages, **`edit_timeline.blood`** the tracks in points with what the mouse holds, **`edit_page.blood`** the list and the library, **`edit_inspector.blood`** the values of an item, **`edit_export.blood`** the dialog.
- **What to draw** comes from `s.projects_page()` or `s.editor_page()`, `s.timeline(width)`, `s.project_form()` and `s.edit_export()`. Nothing of it needs the service.
- **What was typed is kept**: a name stays in its form until its order is done, and waits there while the user is on another page. A word that was changed is saved when the user goes on to something else. Call `leave_editor` when the app ends.
- **The player has one owner**: `leave` pauses it, and entering the page orders `Open` again, which loads the project anew.
- **Every drag has keys** that do the same, and buttons in the inspector.

### Settings of the other pages

Settings these pages write, through `Settings.put`:

| Key | Value |
|---|---|
| `dictation.model` | The catalogue id of the speech model |
| `dictation.language` | The BCP 47 code of the one language that is spoken, missing to detect it. The recogniser takes one or none, not a few |
| `dictation.keep_microphone` | `true`: the microphone stays open between dictations. Missing is off |
| `cleanup.rules` | `false`: paste the text as it was recognised, and ask no model either. Missing is on |
| `cleanup.apps` | What the user chose for single apps, as a JSON list: `[{"id":"com.example.app","name":"App","style":"chat","model":false}]`. `style` is `prose`, `chat`, `terminal` or empty for automatic. Apps without a choice are not in it; `read_app_rules` reads it item by item. An item that cannot be read stays in the file and turns the language model off for every app that has no readable choice, until the user forgets it |
| `dictation.vocabulary` | The dictionary, as a JSON list of words. `read_words` reads it and `in_use` gives the first 200 of at most 60 characters, which are all that count; the rest, and what is no word, stays in the file |
| `cleanup.provider` | `openai` or `anthropic` while the language model is on, missing while it is off |
| `cleanup.format` | The same word, kept while it is off. The test uses it; missing is `openai` |
| `cleanup.base_url`, `cleanup.model` | The server. They can be there while the model is off, and without a key: a local server often needs none |
| `updates.daily` | `true`: look for a newer version once a day. Missing is off |
| `agents.host` | Whether this app answers agents |

- **A key belongs to one server.** `shell.server_origin(address)` names a server by its scheme, host and port. Before every request the app compares it with the origin stored with the key, and asks no model when they differ. That holds while a removal is on its way or has failed.
- **Each server needs its own yes.** Saving an address of another server turns the model off, with or without a key.
- **The key while it is typed** can be read: `ui` has no masked field. It is forgotten when the page is left or the app sends `.WindowClosed` for the main window, and never shown once it is saved.
- **A request is allowed only by its button**, and nothing answers it in the first 0.8 s it is on screen. Time never answers it. After that moment, closing its window denies it; before, the window stays.

## At start

The app calls `shell.start()` and looks at `s.onboarding`. When it is present, the setup is not finished: open the main window, which shows it. Otherwise open nothing: Crastu waits for its key, and the main window opens when the user asks for it (`OpenMain` in the app). A failure at start waits as a toast in the main window. The approval window does not depend on any of this: it is there whenever a request waits, also during the setup.

## Keys

Keys the views bind: ⌘K `.Palette(.Open)`, ⌘B `.Do(.ToggleSidebar)`, ⌥⌘B `.Do(.ToggleInspector)`, ⌘, `.Do(.Go(.Settings))`; in the palette up, down, Enter and Escape are `.Up`, `.Down`, `.Enter` and `.Close`.

## Different from the Rust version

- **Left out**: Memory; on the Clip page the length and language filters; in the editor images, titles, rotation, effects and suggestions; the Settings pages without a v0.1 feature; the screen recording permission and YuNet in the setup; a warning toast and an action on a toast, which nothing used.
- **Left to the views and `ui.kit`**: column widths, text cursor, arrow keys in a row of choices, colours per state, sliders and selects.
- **Shortcut**: the four keys of `ports.HotkeyKey` instead of Option+Space and its variants. The choice is stored and can be changed in Settings, Shortcuts. When `State.shortcut` changes, the app restarts its `ports.Hotkey`.
- **Permissions**: `NotAsked` counts as an answer; the button reads the status before it asks, and asks nothing when access is already granted.
- **Confirmed first**: everything that ends in Auto, also for one agent's Changes or by going back to a default that is Auto, and Rotate. DESIGN.md asks for fewer of these.
- **Agents that could not be read** give a notice with Try again instead of a toast; until a first read works, the page shows no counts and its policy is disabled.
- **Setup** offers Whisper only, since the recogniser needs no Silero VAD, and its last step lists what is not ready yet.
- **Motion** is Reduce or Full; an old "follow the system" counts as Full until `ui` can read that setting.
- **Offline** stops running downloads at once instead of at the next tick.
- **Sizes** in the setup use the same units as Settings (639.4 MB, was 609 MB), and an unknown size is TBD, as in DESIGN.md.
- **A name over 64 characters** shows the error under the field; it is no longer cut while typing.
- **New**: the dictation history, Paste last, Copy last and Quit (`Desktop.perform`), a link to each licence, the number of agents in the header.

## Screens

| Screen | Read it from | State type | Messages |
|---|---|---|---|
| Setup, when present, instead of the window | `s.onboarding_screen()` | `Onboarding` | `.Onboarding(OnboardingMsg)` |
| Rail | `s.rail()` | `Nav` | `.Do(.Go(page))` |
| Header | `s.header()` | `Nav`, `AgentsState` | `.Do(.ToggleSidebar)`, `.Do(.ToggleInspector)`, `.Palette(.Open)` |
| Dictation: filter, list, inspector | `s.dictation_page()` | `HistoryState` | `.History(HistoryMsg)` |
| Settings sidebar | `s.settings_sidebar()` | `Nav` | `.Do(.OpenSettings(page))` |
| Settings, Appearance | `s.appearance_page()` | `Appearance` | `.Do(.SetTheme(..))`, `.SetFont`, `.SetDensity`, `.SetMotion` |
| Voice: projects, script, takes, how it is spoken | `s.voice_page()` | `VoiceState` | `.Voice(VoiceMsg)`, `.Do(.Voice(action))` |
| Export of a voiceover, when open | `s.voice_export()` | `VoiceState` | `.Voice(.Form(ExportMsg))` |
| Settings, Voice engines | `s.engines_page()` | `VoiceState` | `.Voice(.Engines(EngineMsg))` |
| Clip: sources, candidates, player, export check | `s.clips_page()` | `ClipsState` | `.Clips(ClipsMsg)`, `.Do(.Clips(action))` |
| Settings, Clipper | `s.clipper_settings()` | `Calibration` | `.Clips(.SetHideLow(on))` |
| Settings, Storage | `s.storage_settings()` | `StorageUse` | `.Clips(.SetLimit(gb))`, `.Clips(.AskClearProxies)` |
| Settings, Dictation | `s.dictation_settings()` | `CleanupState` | `.Cleanup(CleanupMsg)` |
| Request of an agent, when one waits | `s.approval()` | `ApprovalsState` | `.Approvals(ApprovalsMsg)` |
| Settings, Models and licences | `s.models_page()` | `ModelsState` | `.Models(ModelsMsg)` |
| Settings, Agents | `s.agents_page()` | `AgentsState` | `.Agents(AgentsMsg)` |
| Settings, Shortcuts | `s.shortcuts_page()` | `Shortcut` | `.Do(.SetHotkey(key))`, `.Do(.SetHold(on))` |
| Settings, Privacy | `s.privacy_page()` | `State.offline` | `.Do(.ToggleOffline)` |
| Settings, About | `s.about_page()` | `AboutInfo`, `UpdatesState` | `.About(AboutMsg)` |
| Command palette, when open (⌘K) | `s.palette_view()` | `Palette` | `.Palette(PaletteMsg)` |
| Question, when open | `s.dialog()` | `Question` | `.Confirm`, `.Cancel` |
| Toasts | `s.toasts.items()` | `Toasts` | `.DismissToast(id)` |
