# views

The main window, drawn from `shell.State`. Views decide nothing: every text, badge and enabled state comes from `pkg/shell`, every colour and size of the design system from `pkg/design`.

## What an app calls

| Call | Does |
|---|---|
| `views.window_spec(s)` | The window's options: 1280 by 800, at least 1120 by 640, light or dark and reduced motion from the appearance settings. Declare it on every turn |
| `views.draw(s, mut v)` | Draws the whole window and binds its keys. Sends `shell.Msg` |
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

## Keys

`draw` binds these itself: ⌘K palette, ⌘B sidebar, ⌥⌘B inspector, ⌘, Settings; up, down, Enter and Escape in the palette; Escape in a question; Enter in the agent name; left and right in a row of choices. The system-wide shortcuts belong to the app.

## Look at it

```sh
blood run views.demo.main                         # the window with sample data
blood run views.demo.main -- --setup              # the first run
blood run views.demo.main -- --pictures FOLDER    # a PNG of every screen
```

On Linux the pictures need clang 19, wgpu-native v29 in `/usr/local` and a Vulkan driver (Mesa's `lavapipe` will do), and `--headless-daemon` at the end when there is no display.

## Good to know

- The focus returns to the control that opened the palette or a question. When that control is gone, for example after deleting an entry, nothing has the focus until the next Tab.
- The list shows the first 160 characters of a dictation; the inspector shows all of it.
- The one-time token lies above the scrolling part of the Agents page, so it is always in view.
- `ui.kit` draws only in its own two palettes, so `controls.blood` builds the controls from the same parts of `ui` with our colours.
- The toolkit draws the focus ring in its own colour, not in the accent.
- Toasts are in the middle of the bottom edge, so that they never cover the buttons of the inspector.
