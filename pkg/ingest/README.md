# ingest

Reads a source file once and keeps what it finds as `ports.Facts`: format, cuts, words, sounds, faces and texts. The facts belong to the content, not to the path, so a renamed, moved or copied file needs no second reading. This is issue #28.

## Use

```blood
// Once, next to the other schemas.
let _ = store.migrate(ingest.facts_schema())?

// The worker of the app stays below, `Ingester` takes the jobs whose kind begins with `ingest-`.
provide { ingest.Desk.Live, TheWorkerOfTheApp, ingest.Ingester } {
    scope {
        // A thread with a database connection and the services. More of them read more at once.
        let work = fork { provide { sql.sqlite.Open(path, .{}), words, pictures, sounds } { ingest.serve() } }
        defer std.tasks.Task.join_ok(move work)
        defer ingest.Desk.close()
        // jobs.run_jobs as before, then:
        let _ = ingest.import("/path/of/the/film.mp4", .None)?
    }
}
```

- `import` finds the content and runs what is missing, each stage as a job. `order_of` and `stage_of` say which file and stage a job of the queue is about. `cancel(path)` stops them.
- `assets`, `asset` and `facts` read the results, `read_again` does one stage once more and keeps the old result until the new one is there, `forget` deletes them (off the interface's thread, see `store.scrub`).
- `FactTools` adds the tool `asset_facts` for agents.

Each file has jobs of its own. Of two files with the same content the second waits for what the first is finding and does not look for it again, and cancelling one leaves the other alone.

At shutdown cancel the jobs, close the queue and close the desk.

## Which file is which

1. The same path, size, time and inode: the same file, nothing is read.
2. The same inode, size, time and quick key under another path: renamed. Its asset keeps its id.
3. The quick key (size, first and last MiB) is new: a new content. Reading starts at once, and `ingest-hash` reads the whole file once the format, and the jobs for cuts, words and sounds, are under way.
4. A file in the place of another is a new asset; the old one is `lost`, with its facts, until its file turns up again. A file that was written over keeps its id and is read again.
5. The quick key is known: the full hashes of both files decide. When the earlier file cannot be read as it was any more, its facts are not reused, because nobody can tell whose they are.

A file is compared with its size, time and inode before and after every stage, so what was read while it changed is thrown away.

## Cuts

`cuts.blood` compares luma pictures 96 pixels wide. The score of a hard cut is the one of FFmpeg's `select` and `scdet` filters: `ffmpeg_tests.blood` makes a film with FFmpeg, encodes it with H.264 and finds no score that differs by more than 0.001 of 100 in 810 frames. FFmpeg's score alone reports a flash twice and no slow change, so there are rules on top:

- **Flash**: within 250 ms the picture before the jump comes back.
- **Dissolve and fade**: the picture went from one to another, has settled, and half-way it was a blend of both. Movement is never a blend.
- **Black or white** between two shots belongs to neither; the cut is at the first frame that shows something.

- **Shaken camera**: steps of about the same size come before and after the jump.

Compared on 2026-12-31 with PySceneDetect 0.6.4 (default settings) on two sets of nine H.264 films, about 15 minutes each. Each set has 126 shots of FFmpeg's test sources at random (some with film grain, some moving), flashes and random transitions. Both were run with the rules as they are now:

- **Set A** showed a mistake in the rule for a shaken camera, which was corrected on it.
- **Set B** was made afterwards. No rule was changed because of it, so it is the one to judge by.

| Set | | Hard cuts | Fades through black | Dissolves (0.4 to 2 s) | False cuts |
|---|---|---|---|---|---|
| A | `CutFinder` | 67 of 67 | 20 of 20 | 24 of 30 | 4 |
| A | `detect-content` | 67 of 67 | 20 of 20 | 2 of 30 | 41 |
| A | `detect-adaptive` | 67 of 67 | 17 of 20 | 7 of 30 | 41 |
| B | `CutFinder` | 62 of 62 | 14 of 14 | 27 of 41 | 9 |
| B | `detect-content` | 61 of 62 | 13 of 14 | 13 of 41 | 46 |
| B | `detect-adaptive` | 61 of 62 | 9 of 14 | 6 of 41 | 32 |

FFmpeg makes some of the sources differently every time, so a set that is made again gives slightly other numbers: set A once had 25 dissolves and 1 false cut. On the same files the first version of the rules gives as many dissolves and one more false cut in each set.

All 13 false cuts are in smooth colour gradients that turn and fill the frame. They have no edges, so the picture on the way from one position to the next is a blend, as in a dissolve. Filmed pictures have edges and texture, and those do not blend when they move, so this should be rare there; a title card or an animated background can still do it.

These are drawn pictures. **Real footage was not tried**: hand-held cameras, changing light and compression at low rates may need other thresholds. A dissolve between two similar or fast-moving shots can be missed, a slow change of the light in one shot can look like a dissolve, and a shaken camera can still give a false cut now and then.

In a release build on the 4-core Linux machine of the CI sandbox, comparing costs 0.13 ms a frame, which is 14 s for an hour at 30 fps without the decoding, and the full hash reads 1.4 GiB a second from memory.

## Black bars

`Facts.picture` is the part of the frame without black bars. A row or column is a bar when no more than 3 % of its pixels are lit in more than 1 % of the pictures of the whole file, and when the picture next to it is lit along at least 80 % of the edge. The small pictures find it, twelve larger ones say where exactly it ends. Both sides have to agree to a small row: dark on one side only may be the sky at night, and with a logo or subtitles in one bar nobody can tell where it ends, so there is no `picture` then. A bar of less than one row of the small pictures (about 20 of 1080) is not found.

## Long files

Sound is read in pieces of 60 s that share 6 s with the next, 4 MB at a time. Words are joined at a word that both pieces heard, and one without a length gets up to 200 ms before the next; the test reads an hour with a word every half second and finds all 7,200 once and in order. Faces are looked for every 2 s and texts every second, at least once in every shot, with a seek when the next picture is more than half a second away.

Faces are looked for more closely where somebody has moved by more than half a face between two looks (`faces.blood`): the looks on both sides are divided into five, 0.4 s or less each. That is what a crop needs to follow somebody: in a straight line between two places so far apart, somebody who reaches a quick walk in half a second, is about 0.01 of the picture's width away at most. Where everybody sits nothing more is read; where somebody walks all the time it is five times the pictures, and a second reader goes through the film beside the one for the looks, without going back (`faces_tests.blood` counts the openings). How long that takes on a Mac is not measured. Somebody who goes and comes back within 2 s is not noticed.

A `FaceSpan` ends as soon as the face is a quarter of its size away, so the spans of somebody who walks are short and follow each other. Facts made before that have one place for 2 to 4 s, up to half a face wrong, and stay valid: `FACTS_VERSION` is the same. To read such a file again, `forget` it and import it.

## For agents

- `asset_facts` (`tools.blood`) lists the imported files and gives the facts of one in parts.
- `asset_import` (`import_tool.blood`) takes the path of a video with one of `FILM_TYPES`, while the user can choose any file. `agents.prepare_file` resolves it before the person is asked. `import_agreed` then reads that very file: when its device, number, size or time differ, the job fails and nothing is kept. The stages read it through `OnlyThese` (`pinned.blood`), which looks at the file around every opening. `ports.Media` takes a path, so one gap stays: a program that puts another file there just for the moment of the opening, and the first one back before the next look, is not noticed. Nothing is imported from Crastu's own folder. The app fills `Imports`.

## Limits

- A stage that ends with `Unsupported` is tried again with the next import.
- Words are not made again when only the language of the import changes: `forget` the file first.
- Facts of a content go when its last file is forgotten or written over.
