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
- **`Desktop.about()` tells the window about the app**: `executable`, the full path for the command that adds Crastu to an agent, and `has_fonts`, true once the font pairings are bundled. Until then no font choice is shown.
- **A finished dictation** is announced with `.History(.Refresh)`.
- **Never log `State` text**: it holds dictations. The types that hold one have no `Show` for that reason, and `Secret` shows a placeholder.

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
| Settings, Models and licences | `s.models_page()` | `ModelsState` | `.Models(ModelsMsg)` |
| Settings, Agents | `s.agents_page()` | `AgentsState` | `.Agents(AgentsMsg)` |
| Settings, Shortcuts | `s.shortcuts_page()` | `Shortcut` | `.Do(.SetHotkey(key))`, `.Do(.SetHold(on))` |
| Settings, Privacy | `s.privacy_page()` | `State.offline` | `.Do(.ToggleOffline)` |
| Settings, About | `s.about_page()` | `AboutInfo` | `.About(AboutMsg)` |
| Command palette, when open (⌘K) | `s.palette_view()` | `Palette` | `.Palette(PaletteMsg)` |
| Question, when open | `s.dialog()` | `Question` | `.Confirm`, `.Cancel` |
| Toasts | `s.toasts.items()` | `Toasts` | `.DismissToast(id)` |
