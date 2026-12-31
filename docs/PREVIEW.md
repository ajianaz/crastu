# The preview

What the player in `apps/film` promises, and how to see whether it holds.

## What it promises

- The sound never waits for the picture. The picture follows the clock of the sound, and a frame that would come late is not drawn.
- 30 frames a second always, except for HDR of 4K at 60 frames a second without a proxy, see below. The rate of the clip, up to 60, when the machine keeps up.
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

Measured 2026-12-31 on an Intel Xeon with 4 threads (a cloud machine), 5 seconds of a tall clip with karaoke captions at 540x960, from test films of 60 frames a second, played once the first picture was there:

| Film | Read at | Wait for a frame from FFmpeg | Read and draw, mean | Shown | Dropped |
|---|---|---|---|---|---|
| 1920x1080 H.264 | 1920 | 4.3 ms | 12.0 ms | 276 | 10 |
| 3840x2160 H.264 | 1920 | 4.9 ms | 14.4 ms | 251 | 34 |
| 3840x2160 HEVC, HLG | 1280 | 21.5 ms | 270 ms | 23 | 255 |
| The same as a copy of 1280x720, like the proxy | 1280 | 3.9 ms | 8.7 ms | 286 | 1 |

A dropped frame is still read, and its time counts for the next one that is shown.

**HDR of 4K at 60 without a proxy does not play well here.** A frame takes longer to come than it lasts, so the picture stood still for up to 1.8 seconds while the sound went on. With the proxy it is fine. A Mac decodes with its own hardware and must be measured on its own.

Not measured yet: a Mac. The steps are in [MAC-TEST.md](MAC-TEST.md).
