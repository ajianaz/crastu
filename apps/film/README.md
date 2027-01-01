# film

A clip as ordered in, a playing picture or a finished file out. It joins `render`, `mix`, `timeline` and `check`, which do not know each other. The programs that use it are elsewhere.

```blood
let order = film.FilmOrder { source, proxy, facts, start_us, end_us, corrections, format, captions, layout }

// On screen. `run_player` has a task of its own, `Player` answers at once from anywhere.
fork { film.run_player(fonts) }
film.Player.fit(540, 960)
film.Player.load(.Some(order))
film.Player.play()
let state = film.Player.state()
if film.Player.picture(last) is .Some(p) { last = p.number }   // RGBA for an image

// Into a file, on a worker.
match film.make(order, fonts, folder, "My clip", false, { (stage, share) -> bool => go_on })? {
    .Done { path, report } => ..,       // `path` has a number behind the name when that was taken
    .Stopped { report } => ..,          // breaks a rule of level P0: no file, unless `anyway`
    .Cancelled => ..,
}
film.judge(order, fonts, keep_going)?   // the report without a file
film.still(order, fonts, at_us, 270, 480)?
```

| File | Holds |
|---|---|
| `order`, `panes`, `caption` | From an order to a `render.Composition`: frames on the beat of the source, one still crop for each shot, captions with corrections |
| `sound` | The sound of the clip, at the loudness of social media |
| `make`, `files`, `watched`, `subject` | The file, its name, and the export check, which sees every frame and sample that is written |
| `project`, `runs`, `windows` | A clip as a project of the timeline (`project_of`), and the picture and sound of a project: any speed, a crop by hand, several video tracks, sources of any size and frame rate. At the source's own speed and frame rate a cut may be at any microsecond: how far the source is ahead of the timeline, in frames, decides what shows, and a cut does not change that. Otherwise every frame asks for the moment of the source that belongs to it. Another speed also changes the pitch of the sound, like a tape |
| `material`, `preset` | What `make` and the player take, from a clip or from a project (`ProjectOrder`), and the sizes and frame rates for an export |
| `player`, `playing`, `clock` | The player: what it is asked, its two tasks, and the clock for the picture |

`make` and `judge` get the pictures, draw them, and check and write them side by side (`pkg/render/line.blood`).
How long that takes, for a film of your own: `FILM_EXPORT=/path/film.mp4 blood test --release apps/film -k 'how long an export takes' --show-output`.

A project goes through the same code: `make_project`, `still_of_project` and `Player.load_project`. Another state of the project that is shown (`ProjectOrder.id`) keeps its place and goes on playing. A clip plays as loud as its file will be; a project plays at its own level, because measuring all of it after every edit would take too long, and its file is at -14 LUFS like that of a clip. What the model of the timeline does not have cannot be drawn: images, titles, rotation.

What the preview promises and how to measure it: [docs/PREVIEW.md](../../docs/PREVIEW.md).

`make` always reads the original. The player reads the proxy when the order has one.
