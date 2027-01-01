# clips

What is behind the Clip page and Settings, Storage: the real `shell.Clips` and `shell.Storage`. The features know nothing of each other, so this package joins `ingest`, `clipper`, `proxy`, `jobs` and `apps/film`. It has no windows, opens no connection and does not depend on `ui`.

## For the app

One database file for everything, opened again by each thread that needs it.

| Provide | What it is |
|---|---|
| `Board.Live` | What the threads share |
| `PageClips`, `PageStorage` | The page's services, for the interface's thread |
| `ClipJobs`, over the app's `jobs.Worker` | Runs the searches and exports. `ingest.Ingester` goes over it, and `proxy.make` belongs in a worker too |
| `AgentClips`, on an agent's connection | `clipper.Clips` for `clipper.ClipTools` |
| `AgentChecks`, there too | `check.ClipChecks` for `check.CheckTool`. It draws the whole clip, so the agent waits |
| `AgentErrands`, there too | `ingest.Imports` for `ingest.ImportTool` and `clipper.ClipExports` for `clipper.ExportTool` |
| `AgentJobs`, over the app's `agents.Jobs` | Adds those imports and exports to what `job_status` and `job_cancel` know |

| The app fills | How |
|---|---|
| `FileDialog.choose` | `ui.desktop.open_files` with `allows_multiple`. The app shows it on the interface's thread, so dictation stands still while it is open |
| `FileShow.show` | `ui.desktop.reveal_file` |
| `Choices` | The model from the settings, its key and address, the format and captions of the page, and `storage.proxy_limit_gb`. `reply` is `provider.TextModel.reply` with `PURPOSE` and `TIMEOUT_MS` |
| `RealFilms(fonts)` | `Films` over `apps/film`: it needs `film.Player.Live`, once for the whole app, and the fonts of the captions. Fork `film.run_player(fonts)` and call `film.Player.fit` with the size of the player on screen |
| `Screen` | The images of the main window: `sh.replace_image` for `show`, `sh.release_image` for `free`, and a number that is another one for each window that was opened. Called on the interface's thread |
| `proxy.Proxies`, `core.NetSwitch`, `jobs.Queue`, `ingest.Desk` | As everywhere |

Threads: get the file from `database.ready` first and give it to `Place.database`. Then fork `work(place)` once, `ask_files()` once, `ingest.serve()` and `jobs.run_jobs` as those packages say. `clips_folder(home, os)` is where exports go. To quit: `Board.close()`, wait for `work` (it stores what the user did last), then close the queue and the `ingest.Desk`. The app joins `ask_files` too; when a dialog keeps it, the time limit for quitting ends the process.

`film_of_clip` gives a clip of the page as the order for its film, for the editor. While the player has a project, `RealFilms` leaves it alone.

## How it works

- **The interface never waits.** `order` puts the order in a line and returns. `work` is the only one that opens the database for the page; it does what waits and then leaves a whole new snapshot. The page gets only the sources that changed, cleaned already, and takes them over without a copy: with 200 films of 15 clips a change of one costs its thread less than 2 ms (`speed_tests.blood`).
- **An order is stored as a whole or not at all**, in one transaction over the tables of `clipper` and of this package. After a failure everything it touched is read again, and the page is told nothing before that has worked. `fault_tests.blood` lets each statement of each order fail once.
- **What only waits, waits alone.** The result of a search and how an export ended stay in memory until the database takes them. With a full disk the page still plays and cancels.
- **An export is made in a folder of its own**, whose name is stored first, and is then moved to the first free name. After a crash the next start removes exactly that folder.
- **The pictures of the clips** (`stills.blood`) are made one at a time, only while no job waits and nothing plays: those of the source on screen first, then of the newest films. 90 of them stay in memory, about 30 MB. A cut, another layout or format, or faces that the reading finds later need a new one, and until then the page shows its placeholder.
- **A check for an agent** draws the whole clip. There is one at a time, and it ends when Crastu does.
- **What an agent imports or exports is an order** like those of the page (`errands.blood`): it waits in the same line, and the page shows it and can stop it. An agent's export never takes the place of one that waits or runs for the same clip. An agent that cancels an import the user wants too, or the same content under another path, only stops following it.
- **For an agent a film is its content**, not its path (`own_file.blood`): its exports and checks fail when another file lies there, before and after the work. The user's own exports go by the path, as before. A film whose time or place on the disk changed is read as a whole to compare it, each time, until it is imported again; on a slow disk that takes minutes.
- **Searches and exports are jobs**, whose input is a number. What was said and what the user wrote stays in memory: the queue is stored.
- **A source is a content**, not a file: two copies of a film are one source, or their clips would be there twice. While a file is being found it has a name of its own, which it keeps until Crastu ends.
- **A clip keeps its name** when another search finds it again. The clipper deletes clips nobody touched and gives new numbers, so `clip_names` maps them.
- **What the user worked on stays.** The clipper keeps clips that were decided or moved. A layout, a corrected word or an export counts here too: such a clip is moved to its own words, which says that to the clipper.
- **After a restart** nothing goes on by itself: a reading shows what is missing as cancelled and can be read again, a search is as if it had not begun, exports that waited or ran are cancelled.
- **`FacesAgain`** takes the faces of a film away and reads only them again, for films from before the closer look at people who move. Old facts look like new ones, so the page always offers it. Clips and decisions stay.
- **Offline, or without a model**, fixed rules score and `text_model` is `.None`. The gate is not even asked, so its log has no refusals for it. When a model is set but cannot be asked, the rules score and the page says why.
- **Exports** run one after the other. A change to a clip stops its export or makes the last one out of date.

## Not here yet

- `Source.levels` stays empty: no stage measures how loud a source is over its length.

## Tests

`crastu_tests.blood` starts the threads as the app does, over a real database and queue. Only the machine is made up: a film is a line of text (`stage_tests.blood`). Each act is a test of its own, and a second act on the same folder is a restart. `real_tests.blood` has the real `apps/film`: once with a loudspeaker that is made up, and once, tagged `ffmpeg`, with a real film from the dialog to the finished file.
