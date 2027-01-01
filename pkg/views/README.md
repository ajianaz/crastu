# views

The main window, drawn from `shell.State`. Views decide nothing: every text, badge and enabled state comes from `pkg/shell`, every colour and size of the design system from `pkg/design`.

## What an app calls

| Call | Does |
|---|---|
| `views.window_spec(s)` | The window's options: 1280 by 800, at least 1120 by 640, light or dark and reduced motion from the appearance settings. Declare it on every turn |
| `views.draw(s, mut v)` | Draws the whole window and binds its keys. Sends `shell.Msg` |
| `views.approval_spec(s)` | The options of the small window for a request of an agent, `.None` while none waits |
| `views.draw_approval(s, mut v)` | Draws that window. Sends `shell.Msg` |
| `views.player_room()`, `views.editor_room()` | The most room the player has on the Clip and on the Edit page, in points, for the size of its pictures |
| `views.focus_id(focus, under)` | The control for the focus that `shell.update` returned |

```blood
r.next(mut s,
    { s, mut sh =>
        sh.window_with(.Main, "Crastu", views.window_spec(s))
        if s.tick_ms() is .Some(ms) { sh.every("tick", std.time.millis(ms.to_i64()), .Tick(ms)) }
    },
    { _w, s, mut v => views.draw(s, mut v) },
    { mut s, move msg, mut cmds =>
        if shell.update(mut s, move msg) is .Some(f) { cmds.focus(views.focus_id(f, ui.Id.root())) }
    })
```

An app with more windows has its own message type. Wrap the drawing, and look for the focus under the same key:

```blood
v.scope("main", |move m: shell.Msg| -> Msg { .Main(move m) }) { mut v => views.draw(s, mut v) }
cmds.focus(views.focus_id(f, ui.key("main")))
```

## The window for a request

Declare it apart from the main window, so that it is there when that one is closed. Closing it denies.

```blood
if views.approval_spec(s) is .Some(spec) {
    sh.window_with(.Approval, "Crastu: an agent asks", spec)
    sh.on_close(.Approvals(.DenyShown))
}
```

It floats above other windows and never takes the keyboard, so nothing typed for another app answers it. For the keyboard and screen readers the same card is at the top of Settings, Agents: Space on Allow once allows, Enter only says so. Without `origin` the system places it.

## Fonts

`pkg/design/fonts.blood` gives each file of the three pairings a slot of its own in `ui`. The app:

1. ships the files of `design.font_files()` with their `OFL.txt` (they are in `crates/ui/crastu-ui/assets/fonts` today)
2. registers each one before the first window: `r.font(f.face, "$folder/${f.path}")`. The path needs a slash in it, or `ui` takes it for a family name
3. sets `AboutInfo.has_fonts` only when every file is there. `Runner.font` does not say whether it worked; `Window.font` does

From then on the views use the pairing of the Appearance page, and that page offers the choice. Without `has_fonts` everything stays in the system's fonts. A weight is a file: `ui` cannot make another one from it. The pill uses the system's fonts until it takes `design.fonts(..)` too.

This was looked at on Linux only. The Mac code of `ui` reads files the same way.

## Keys

`draw` binds these itself: ⌘K palette, ⌘B sidebar, ⌥⌘B inspector, ⌘, Settings, ⌘Z the last decision, cut or correction on the Clip page; left, right, Home, End, S and E in the words of a clip; up, down, Enter and Escape in the palette; Escape in a question; Enter in the agent name; left and right in a row of choices; on the Edit page ⌘Z, ⇧⌘Z, ⌘E and ⌘I, and while the timeline has the focus Space, the arrows (⇧ a second, ⌥ another item, ⌘ moves it), Home, End, S, M, [, ], Delete, V, C, R, N, + and -. The system-wide shortcuts belong to the app.

## Look at it

```sh
blood run views.demo.main                         # the window with sample data
blood run views.demo.main -- --setup              # the first run
blood run views.demo.main -- --ask                # with two requests of an agent
blood run views.demo.main -- --pictures FOLDER [--fonts crates/ui/crastu-ui/assets/fonts]    # a PNG of every screen
blood run views.demo.main -- --gallery            # every control in every state, live
blood run views.demo.main -- --gallery-pictures FOLDER [--fonts FOLDER]    # the same as PNGs, per theme and density
```

On Linux the pictures need clang 19, wgpu-native v29 in `/usr/local` and a Vulkan driver (Mesa's `lavapipe` will do), and `--headless-daemon` at the end when there is no display.

## Good to know

- The words of a clip are one control and one stop for Tab. `clip_words.blood` places them itself, because `ui` has no text with words that can be clicked.
- The timeline is one control and one stop for Tab too (`edit_timeline.blood`). It draws only what is in view.
- The Clip page reads the width of the window for its columns and its source line, the Voice page for its buttons and rows, and the Edit page for its timeline, so they are built again on every step of a resize. The other pages only move.
- The Voice page draws the 40 paragraphs of the part on screen, never the whole script.
- The focus returns to the control that opened the palette or a question. When that control is gone, for example after deleting an entry, nothing has the focus until the next Tab.
- The list shows the first 160 characters of a dictation; the inspector shows all of it.
- The one-time token lies above the scrolling part of the Agents page, so it is always in view.
- `ui.kit` draws only in its own two palettes, so `controls.blood` builds the controls from the same parts of `ui` with our colours.
- The toolkit draws the focus ring in its own colour, not in the accent, and only around a style with `focus_for: <id of the control>`. Without it a control has no visible focus.
- The edge of a field, select, checkbox or switch is `Theme.edge()`. The `border` token is for cards and dividers: it has less than 3 to 1 against the page.
- Toasts are in the middle of the bottom edge, so that they never cover the buttons of the inspector.
