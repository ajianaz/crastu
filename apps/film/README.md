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
| `order`, `panes`, `caption` | From an order to a `render.Composition`: frames on the beat of the source, a crop for each shot, captions with corrections |
| `people`, `follow` | Whose face is whose in a shot, and the way of a crop that goes with somebody |
| `sound` | The sound of the clip, at the loudness of social media |
| `make`, `files`, `watched`, `subject` | The file, its name, and the export check, which sees every frame and sample that is written |
| `project`, `runs`, `windows` | A clip as a project of the timeline (`project_of`), and the picture and sound of a project: any speed, a crop by hand, several video tracks, sources of any size and frame rate. At the source's own speed and frame rate a cut may be at any microsecond: how far the source is ahead of the timeline, in frames, decides what shows, and a cut does not change that. Otherwise every frame asks for the moment of the source that belongs to it. Another speed also changes the pitch of the sound, like a tape |
| `material`, `preset` | What `make` and the player take, from a clip or from a project (`ProjectOrder`), and the sizes and frame rates for an export |
| `player`, `playing`, `clock` | The player: what it is asked, its two tasks, and the clock for the picture |

`make` and `judge` get the pictures, draw them, and check and write them side by side (`pkg/render/line.blood`).
How long that takes, for a film of your own: `FILM_EXPORT=/path/film.mp4 blood test --release apps/film -k 'how long an export takes' --show-output`.

A project goes through the same code: `make_project`, `still_of_project` and `Player.load_project`. Another state of the project that is shown (`ProjectOrder.id`) keeps its place and goes on playing. A clip plays as loud as its file will be; a project plays at its own level, because measuring all of it after every edit would take too long, and its file is at -14 LUFS like that of a clip. What the model of the timeline does not have cannot be drawn: images, titles, rotation.

## The crop

Each shot has one still crop whenever one holds the faces that count, which is the usual case and looks best. When the person who counts most walks out of it, and a moving crop shows at least half a second more of them, the crop goes along. Nothing says who talks, so the one who is seen longest and largest counts most, as for a still crop. In `TwoFaces` each half goes with its own person and has one size for the whole shot. `Whole` never moves.

- **People**: a face goes on as the person nearest to there, or nearest to where that person was heading, within a limit that grows with the time in between. Up to 1.5 s may be missing. Who was seen at one place for more than one look sat there until the end of it, so a face far away right after is somebody else: two who sit and are missed in turn stay two. In facts from before the closer looks, one look of 2 s at somebody else can still be taken for a step to there and back. Somebody who runs faster than about five faces a second becomes somebody else, and then the crop may stay.
- **Stands and moves**: the crop stands while the face is within half of the room it has before it would be cut off. Less than a second elsewhere and back moves nothing. Somebody who keeps walking gets one even move. It looks ahead, so it starts a little early.
- **Limits**, whatever the facts say: 0.8 of its own width a second, 0.87 s from standing to that speed and back, always inside the picture without its black bars, and every shot by itself.

On drawn walks (`follow_tests.blood`: across the picture, to and fro, a run, a wander) the face is well inside a moving crop in all frames, or 93% for the run, and in 42 to 68% with the best still crop. These are places made up by a test, with noise and missing looks. **Real faces were not tried**: that takes a Mac. Facts from before faces were looked for more closely ([ingest](../../pkg/ingest/README.md)) have a place every two seconds, which follows a steady walk but not somebody who goes to and fro quickly.

A project cut in the middle of a moving shot gets a way for each part, so the crop can jump at that cut.

What the preview promises and how to measure it: [docs/PREVIEW.md](../../docs/PREVIEW.md).

`make` always reads the original. The player reads the proxy when the order has one.
