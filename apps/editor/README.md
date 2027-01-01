# editor

Everything behind the Editor page but the page: the projects on the disk, the open one with its undo, its media, the preview, exports, and the tools for agents. `timeline` has the rules of editing, `film` draws and plays, `ingest` reads files. This package joins them for `shell.Editor`.

## For the app

```blood
provide { clips.FileDialog .., clips.FileShow .., clips.Screen .., film.Player.Live, proxy.Proxies .., jobs.Queue.Live } {
    provide { editor.Board.Live, editor.Library.In(database), editor.PageEditor } {
        let dialog = fork { editor.ask_files() }
        let worker = fork { editor.work(editor.Place { projects: editor.projects_folder(data), exports }) }
        ..
        editor.Board.close()     // before `jobs.Queue` and `film.Player` are closed
        join(worker)             // the last edit is on the disk now
    }
}
```

| Layer | Goes |
|---|---|
| `RealMakes(fonts)`, `EditorJobs` | Over the worker of the jobs, below what lowers the priority. The kind of its jobs is `editor.EXPORT` |
| `AgentTimelines`, `EditorTools` | Over the toolbox of the agent host: `timeline_get`, `timeline_apply_edits`, `export_render` |
| `AgentExports` | Over its `agents.Jobs`: `job_status` and `job_cancel` for those exports |

The database needs the tables of `ingest`, `clipper` and `clips` before `work` starts.

## How it works

- **The interface never waits.** `order` puts the order in a line and returns. `work` alone changes projects, `keep` alone writes them. Both are one call for the app.
- **A project is a folder** in `projects`: `project.json` in the format of `timeline`, and `about.json` with its name, its media, and since when it is in the trash. The trash is a mark, so nothing is moved. Only `DeleteForever` removes files.
- **Stored after every step**: 0.3 s after the last change, and after 2 s of changes without a pause. Each file is replaced in one step, so a crash leaves the old or the new one. When the disk takes nothing, the page says so, the edits stay in memory and are tried again every 2 s. `work` returns when everything is written; when the app is closed on a full disk it tries five times and then gives up.
- **One Crastu at a time.** `projects.lock` is held while `work` runs. A second one shows `elsewhere`, refuses every order, and takes over when the first one ends.
- **A project that cannot be read**, damaged or of a newer Crastu, stays in the list with the reason. Nothing in its folder is changed.
- **Undo** is that of `timeline`: 100 steps, and a drag is one. The last eight projects keep theirs while Crastu runs. It is not stored.
- **Media** are files with their content (`ingest`). A file gets into the list without a step of undo, and into the project with the first item that uses it. Where a file is now is no step either: undo never loses a file that was found again.
- **A missing file** is looked for among the files that Crastu knows, by content. `FindMedia` takes another path only when the content is the same. Until then the preview leaves its items out, and an export is refused with its name.
- **The first video** in an empty project sets its frame rate, up to 60. The size is chosen when the project is made.
- **An export** works on a copy of the project as it was ordered, in a folder of its own that the next start removes after a crash. One runs at a time. The file has -14 LUFS and goes through the same check as a clip.
- **A clip as a project** (`FromClip`) is `film.project_of` of the very order that its export would have. `film` tests that both files have the same frames and samples.

## Agents

- `timeline_get` shows names, never paths.
- `timeline_apply_edits` names the state it was made for. The question to the user lists the changes, what is lost first, and how many more there are. When the project changed since, also while the question was open, it is refused. It is one step, and undo brings back all of it.
- An agent adds only files that the user brought into that project.
- A finding of level P0 stops its export. Only the user can export anyway, in the window.

## Not here yet

- Images, titles and a turn of the picture: `timeline` has no place for them. Images are refused when they are chosen.
- The pitch changes with the speed, as `mix` does it.
- The preview is not brought to -14 LUFS, the file is.
- Captions have the length the project had when they were added.

## Tests

`stage_tests.blood` is the world: real threads, real files, and a fake library, player and renderer. `real_tests.blood` uses the real ones with films from FFmpeg. How long the editor's own work takes for ten minutes with five tracks and 1,500 words:

```sh
EDITOR_SPEED=1 blood test --release apps/editor -k 'long project' --show-output
```

On a busy cloud machine with 4 threads (2027-01-01): store 1.8–2.2 ms, open 0.6–0.8 ms, an edit and its undo 0.5 ms, the page 0.03 ms, the words 0.1–0.2 ms. The preview is in [docs/PREVIEW.md](../../docs/PREVIEW.md).
