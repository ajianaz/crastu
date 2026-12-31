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
- `assets`, `asset` and `facts` read the results, `forget` deletes them (off the interface's thread, see `store.scrub`).
- `FactTools` adds the tool `asset_facts` for agents.

At shutdown cancel the jobs, close the queue and close the desk.

## Which file is which

1. The same path, size, time and inode: the same file, nothing is read.
2. The same inode, size, time and quick key under another path: renamed. Its asset keeps its id.
3. The quick key (size, first and last MiB) is new: a new content. Reading starts at once, and `ingest-hash` reads the whole file in the background.
4. The quick key is known: the full hashes of both files decide. When the earlier file cannot be read as it was any more, its facts are not reused, because nobody can tell whose they are.

A file is compared with its size, time and inode before and after every stage, so what was read while it changed is thrown away.

## Cuts

`cuts.blood` compares luma pictures 96 pixels wide. The score of a hard cut is the one of FFmpeg's `select` and `scdet` filters: `ffmpeg_tests.blood` makes a film with FFmpeg, encodes it with H.264 and finds no score that differs by more than 0.001 of 100 in 810 frames. FFmpeg's score alone reports a flash twice and no slow change, so there are rules on top:

- **Flash**: within 250 ms the picture before the jump comes back.
- **Dissolve and fade**: the picture went from one to another, has settled, and half-way it was a blend of both. Movement is never a blend.
- **Black or white** between two shots belongs to neither; the cut is at the first frame that shows something.

Compared on 2026-12-31 with PySceneDetect 0.6.4 (default settings) on nine films of 16 minutes in all, H.264, that were made after the rules were fixed. They have 126 shots of FFmpeg's test sources at random (some with film grain, some moving), 37 flashes, and random transitions:

| | Hard cuts | Fades through black | Dissolves (0.4 to 2 s) | False cuts |
|---|---|---|---|---|
| `CutFinder` | 67 of 67 | 20 of 20 | 25 of 30 | 1 |
| `detect-content` | 67 of 67 | 20 of 20 | 4 of 30 | 40 |
| `detect-adaptive` | 67 of 67 | 16 of 20 | 8 of 30 | 40 |

These are drawn pictures. **Real footage was not tried**: hand-held cameras, changing light and compression at low rates may need other thresholds. A dissolve between two similar or fast-moving shots can be missed, and a slow change of the light in one shot can look like a dissolve.

In a release build on the 4-core Linux machine of the CI sandbox, comparing costs 0.13 ms a frame, which is 14 s for an hour at 30 fps without the decoding, and the full hash reads 1.4 GiB a second from memory.

## Black bars

`Facts.picture` is the part of the frame without black bars. A row or column is a bar when no more than 3 % of its pixels are lit in more than 1 % of the pictures of the whole file, and when the picture next to it is lit along at least 80 % of the edge. The small pictures find it, twelve larger ones say where exactly it ends. A bar of less than one row of the small pictures (about 20 of 1080) is not found.

## Long files

Sound is read in pieces of 60 s that share 6 s with the next, 4 MB at a time. Words are joined at a word that both pieces heard, and one without a length gets up to 200 ms before the next; the test reads an hour with a word every half second and finds all 7,200 once and in order. Faces are looked for every 2 s and texts every second, at least once in every shot, with a seek when the next picture is more than half a second away.

## Limits

- A stage that ends with `Unsupported` is tried again with the next import.
- Words are not made again when only the language of the import changes: `forget` the file first.
- Facts of a content go when its last file is forgotten or replaced.
