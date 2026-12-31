# proxy

Phone and camera files are long-GOP: a seek decodes from the last keyframe, so scrubbing 4K stutters. This package makes a copy in which every frame stands alone, and says which file to read.

- A `Source` holds what `stamp_of(path)` gave before the content was read for the fingerprint. When the file changed since then, no proxy is made or shown for it.
- `request(source)` queues the copy when `source` needs one. `make(job)` is the work for the app's `jobs.Worker`, for jobs of kind `KIND`.
- A film whose copy comes out wrong is remembered in the folder and not copied again, until it changes or `clear` is called.
- `Proxies.place_for(source, purpose)` gives the file to read: the proxy for `.Preview` and `.Scrub` once it is complete, the original for `.Export` always. Give the `hold` back with `let_go`, or with `reject` when the proxy turned out to be broken.
- `Proxies.usage`, `clear`, `settings` and `change` are for Settings, Storage. The app stores the `Settings` value.
- The app provides `Disk.Df`, a `ports.Media` and `Proxies.Folder(owned_folder(owner, dir), settings)`; `owner` is the `jobs.Owner` of the data folder. A process without it provides `Proxies.Off`.

## Seek latency

From asking for a time to having the picture, 960 pixels wide, 60 places over the file, each with a fresh reader.

| Linux, 4 cores of a 2.3 GHz Xeon, no GPU, 2026-12-31 | p50 | p99 | Size |
|---|---|---|---|
| Source: 4K HEVC, 30 fps, 45 Mbit/s, a keyframe every 2 s | 680 ms | 1200–1270 ms | 114 MB |
| Proxy: 1080p ProRes Proxy | 80 ms | 86–89 ms | 103 MB |

**These are Linux numbers**, taken with FFmpeg 6.1 decoding in software on a synthetic 20 s clip. They include about 40 ms for starting the `ffmpeg` program at every seek, which the real layers do not do. They say nothing about frame rate on an M1; that needs a Mac.

To measure another file: `CRASTU_SEEK_FILE=/path/video.mov blood test pkg/proxy -k 'seek latency' --show-output`. With a real `ports.Media` layer, call `measure_seeks`.
