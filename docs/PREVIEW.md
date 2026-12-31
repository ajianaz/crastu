# The preview

What the player in `apps/film` promises, and how to see whether it holds.

## What it promises

- The sound never waits for the picture. The picture follows the clock of the sound, and a frame that would come late is not drawn.
- 30 frames a second always. The rate of the clip, up to 60, when the machine keeps up.
- The same picture as the file: both come from `render.draw_frame` and the same composition. Only its size differs. A colour on screen is within 1 of 255 of the colour given to the encoder; the test is "a colour on screen is the colour in the file".
- The same loudness as the file.
- It reads the proxy when there is one. Without one, a video whose longer side is over 1920 pixels is read at 1920.

The first two are goals until they are measured on a Mac with real files.

## How to measure

After every stretch of playing, the player writes a line to the log:

    film: played shown=239 dropped=2 frame_us=8579 worst_us=44531

`shown` and `dropped` are frames of the clip. `frame_us` is the mean time to read and draw one, `worst_us` the longest. At 60 frames a second there are 16,667 µs for each.

Without a window, on any machine:

```sh
FILM_SPEED=5 blood test --release apps/film -k 'player keeps up' --show-output
```

It plays two films of 60 frames a second from memory, so the time to decode is not in the numbers, and it also prints how long it takes to hand a picture over.

Measured 2026-12-31 on an Intel Xeon with 4 threads (a cloud machine), a tall clip with karaoke captions shown at 540x960, 4 seconds:

| Film | Shown | Dropped | Read and draw, mean | Hand over |
|---|---|---|---|---|
| 1920x1080 | 240 | 0 | 8.4 ms | 0.28 ms |
| 3840x2160, read at 1920 | 238 | 2 | 8.6 ms | 0.27 ms |

Before large films were read smaller, the second one showed 136 frames and dropped 163 in 5 seconds.

Not measured yet: real files, and a Mac. The steps for the Mac are in [MAC-TEST.md](MAC-TEST.md).
