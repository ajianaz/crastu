# timeline

The core of the editor: a project, edits as data, undo, the project file, and what is seen and heard when. It has no interface, reads no media and depends on no other package. `apps/film` joins it with the renderer and the mixer (`project_of`, `composition_of_project`, `mixer_of_project`).

```blood
let p = timeline.Project.new(30, 1, 1080, 1920)?
let dry = timeline.apply(p, edits)?            // p stays as it is; dry.changes says what would change
let editor = timeline.Editor.new(timeline.Project.open(path)?)
editor.apply(edits)?                            // one step, all of it or nothing
editor.drag(number, [.Trim { .. }])?            // the whole drag is one step
let _ = editor.undo()
editor.project().save(path)?
```

| File | Holds |
|---|---|
| `model` | `Project`, `Source`, `Track`, `Item` |
| `check` | `Project.check`, the one place for the rules and limits |
| `edit`, `diff` | `Edit`, `apply`, and the changes between two states |
| `history` | `Editor`: undo, redo, drags |
| `query` | `snap`, `seen_at`, and what to draw and play: `pictures`, `sounds`, `captions` |
| `file` | The JSON file, its versions, `open` and `save` |

## Rules worth knowing

- **Times** are whole microseconds, the unit of `ports.Facts`, clips and `ports.Media`. The frame rate is a fraction. A time stands for the nearest frame; items that touch share one number, so they touch at every rate.
- **Only integers** in the model: speed and volume in percent, a crop in ten-thousandths. So equal projects are equal and a file gives back exactly what was saved.
- **An item stores its length on the timeline** and where its source begins. The end in the source follows from the speed, so a cut at another speed leaves no gap.
- **Captions are a look over a stretch of time.** The words are those of the sources that are heard then, with the corrections of the source. Captions so stay with the sound through cuts and moves, and a corrected word is corrected wherever the source is used.
- **Ripple** is `Off`, `Track` or `All`. It moves what starts where time is taken out or put in, or later, and is refused when two items would meet. Trimming the start with `All` so keeps a voice-over on its picture. What starts before that place stays. After a change of speed, what lies over the item stays too, because its picture is elsewhere at every moment.
- **A split alone changes nothing.** `pictures`, `sounds` and `captions` give the halves back as one until something makes them differ. A split is refused where a fade would take more than half of what is left, because it would then play faster.
- **A drag** starts from the project as it was when the drag began, not from its last position, so rounding does not add up. `before` gives that project, for `snap`, and `goes_along` the items that a trim with ripple moves along with the edge, which are no places to snap to.

## Limits

5000 items, 50 tracks, 500 sources, 5000 corrected words, 1000 edits at once, a day of time, 100 steps of undo. Every step keeps the whole project, up to about half a megabyte of items: simple, and exact by nature.

## A new file format

Change the types, add a `Step` to `steps()` in `file.blood` that turns the old JSON into the new one, and add a copy of a file in the old format to `file_tests.blood`. The version follows from the number of steps. A released step never changes.
