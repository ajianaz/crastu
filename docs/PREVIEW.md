# The preview

What the player in `apps/film` promises, and how to see whether it holds.

## What it promises

- The sound never waits for the picture. The picture follows the clock of the sound, and a frame that would come late is not drawn.
- 30 frames a second always. The rate of the clip, up to 60, when the machine keeps up.
- HDR of more than 30 frames a second is read with 30, unless there is a proxy. Any film that loses more than a quarter of its frames is read with 30 after the next pause or jump. An export always has every frame.
- The same picture as the file: both come from `render.draw_frame` and the same composition. Only its size differs.
- The same colours, for sources in BT.601, BT.709, BT.2020, HLG and PQ. The middle of each patch of a chart (75 % bars and skin tones) is within 1 of 255 between the screen and the frame for the encoder, and within 3 between that and the finished file, read again. The test is "screen, encoder and file agree on every colour, whatever the source is". Measured with FFmpeg: 0 and at most 1.
- The same loudness as the file.
- It reads the proxy when there is one. Without one, a video whose longer side is over 1920 pixels is read at 1920, and one in BT.2020, which HDR is, at 1280.

The first two are goals until they are measured on a Mac.

## How to measure

After every stretch of playing, the player writes a line to the log:

    film: played shown=239 dropped=2 frame_us=8579 worst_us=44531

`shown` and `dropped` are frames of the clip. `frame_us` is the mean time to read and draw one, `worst_us` the longest. At 60 frames a second there are 16,667 µs for each.

Without a window, on any machine:

```sh
FILM_SPEED=5 blood test --release apps/film -k 'player keeps up' --show-output
```

It plays two films of 60 frames a second from memory, so the time to decode is not in the numbers, and it also prints how long it takes to hand a picture over (about 0.28 ms). With a real file, through FFmpeg:

```sh
FILM_FILE=/path/film.mp4 FILM_SPEED=5 blood test --release apps/film -k 'a real file keeps up' --show-output
```

Measured 2026-12-31 on an Intel Xeon with 4 threads (a cloud machine), 5 seconds of a tall clip with karaoke captions at 540x960, from test films of 60 frames a second, played once the first picture was there. Two runs each:

| Film | Read at | Wait for a frame from FFmpeg | Read and draw, mean | Shown | Dropped |
|---|---|---|---|---|---|
| 1920x1080 H.264 | 1920, 60 a second | 4.2–4.4 ms | 11.6–12.2 ms | 273–277 | 10–11 |
| 3840x2160 H.264 | 1920, 60 a second | 4.3–4.4 ms | 12.9–13.1 ms | 268–270 | 14–18 |
| 3840x2160 HEVC, HLG | 1280, 30 a second | 2.8 ms | 9.9–10.2 ms | 140 | 2–3 of 30 a second |
| The same with all 60 frames, as before | 1280, 60 a second | 21 ms | 161–193 ms | 29–32 | 182–246 |

A dropped frame is still read, and its time counts for the next one that is shown.

A project is measured with a folder that holds `a.mp4` and the sounds `v.m4a` and `m.m4a` of ten minutes, and `b.mp4` of one:

```sh
FILM_PROJECT=/path/folder FILM_SPEED=10 blood test --release apps/film -k 'four tracks keeps up' --show-output
```

It makes ten minutes of them: a main video in 120 parts that jump to another place every five seconds, 20 parts of another one over it, a voice and music, 1080x1920 at 25 a second. Measured 2027-01-01 on the same kind of machine, with 1080p H.264 that has a key frame every second, while other work kept all four threads busy (load 8): 232 of 249 frames shown, 18.7 ms to read and draw one (40 ms are there), the longest 200 ms, both at the beginning and in the fifth minute. Two things are behind that. A part is opened up to three seconds before it shows, by another task, and a video that another one covers whole is not read.

**What remains.** 4K HDR has little to spare on this machine. In a spell in which the same machine ran slower, FFmpeg alone needed longer than the film lasts to decode it and turn its colours into sRGB; then 39 to 71 frames were shown and 60 to 94 dropped, and the picture stood still for up to 0.8 seconds while the sound went on. 1080p lost 106 of 280 in that spell. No player can help that: it needs the proxy, which HDR gets at any size. A copy of 1280x720 of the same film took 1.9 ms to wait for a frame. A Mac decodes with its own hardware and must be measured on its own.

Not measured yet: a Mac. The steps are in [MAC-TEST.md](MAC-TEST.md).
