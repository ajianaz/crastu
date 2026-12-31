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
- **`update` returns the focus** when it has to move: the palette field, a dialog or the token box.
- **A finished dictation** is announced with `.History(.Refresh)`.
- **Never log `State` text**: it holds dictations. `State` and `HistoryState` have no `Show` for that reason, and `Secret` shows a placeholder.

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
| Settings, Privacy | `s.privacy_page()` | `State.offline` | `.Do(.ToggleOffline)` |
| Settings, About | `s.about_page()` | `AboutInfo` | `.About(AboutMsg)` |
| Command palette, when open (⌘K) | `s.palette_view()` | `Palette` | `.Palette(PaletteMsg)` |
| Question, when open | `s.dialog()` | `Question` | `.Confirm`, `.Cancel` |
| Toasts | `s.toasts.items()` | `Toasts` | `.DismissToast(id)` |

Keys the views bind: ⌘K `.Palette(.Open)`, ⌘B `.Do(.ToggleSidebar)`, ⌥⌘B `.Do(.ToggleInspector)`, ⌘, `.Do(.Go(.Settings))`; in the palette up, down, Enter and Escape are `.Up`, `.Down`, `.Enter` and `.Close`.
