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

Send `.History(.Refresh)` after a deletion too: a text may have come in meanwhile.

Settings these pages write, through `Settings.put`:

| Key | Value |
|---|---|
| `dictation.model` | The catalogue id of the speech model |
| `dictation.language` | The BCP 47 code of the one language that is spoken, missing to detect it. The recogniser takes one or none, not a few |
| `cleanup.rules` | `false`: paste the text as it was recognised, and ask no model either. Missing is on |
| `cleanup.provider` | `openai` or `anthropic` while the language model is on, missing while it is off |
| `cleanup.format` | The same word, kept while it is off. The test uses it; missing is `openai` |
| `cleanup.base_url`, `cleanup.model` | The server. They can be there while the model is off, and without a key: a local server often needs none |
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

- **Left out**: Voice, Clipper, Editor and Memory; the Settings pages without a v0.1 feature; the screen recording permission and YuNet in the setup; a warning toast and an action on a toast, which nothing used.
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
| Settings, Dictation | `s.dictation_settings()` | `CleanupState` | `.Cleanup(CleanupMsg)` |
| Request of an agent, when one waits | `s.approval()` | `ApprovalsState` | `.Approvals(ApprovalsMsg)` |
| Settings, Models and licences | `s.models_page()` | `ModelsState` | `.Models(ModelsMsg)` |
| Settings, Agents | `s.agents_page()` | `AgentsState` | `.Agents(AgentsMsg)` |
| Settings, Shortcuts | `s.shortcuts_page()` | `Shortcut` | `.Do(.SetHotkey(key))`, `.Do(.SetHold(on))` |
| Settings, Privacy | `s.privacy_page()` | `State.offline` | `.Do(.ToggleOffline)` |
| Settings, About | `s.about_page()` | `AboutInfo` | `.About(AboutMsg)` |
| Command palette, when open (⌘K) | `s.palette_view()` | `Palette` | `.Palette(PaletteMsg)` |
| Question, when open | `s.dialog()` | `Question` | `.Confirm`, `.Cancel` |
| Toasts | `s.toasts.items()` | `Toasts` | `.DismissToast(id)` |
