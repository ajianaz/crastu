# render

A composition and a time in, a picture out. The preview and the export call the same function, so they show the same bytes.

```blood
let fonts = render.Fonts.new("Inter", bytes)?           // more with fonts.add(name, bytes)
let comp = render.Composition.from_json(json)?
let picture = preview.at(comp, seconds, fonts)?         // needs { Frames, Tasks }, cached
render.export(comp, fonts, path, spec, { (done, all) -> bool => go_on })?
render.apply_edits(comp, render.edits_from_json(json)?)?  // all or nothing, with what changed
```

| File | Holds |
|---|---|
| `model`, `style`, `motion`, `edit` | The data, its checks, and changes to it |
| `layout`, `caption`, `frame`, `key` | The display list at a time, and its content hash |
| `picture`, `scale`, `files` | Photos and video: crop, scaling, reading through `ports.Media` |
| `font`, `kerning`, `ink`, `surface`, `raster` | Drawing, in bands on all threads |
| `preview`, `export` | The frame cache, and the way to a file |

The app provides `Assets` (asset id to path) and `Sound` (the mix); `FileFrames(limit, width, max_fps)` is the layer that reads pictures. For a preview it reads video at most `width` pixels wide and `max_fps` frames a second; with 0 as it is. The same layer gives `Ahead`: `warm(asset, seconds)`, from another task, opens a video before its part begins, and `videos_at(comp, t)` says what a frame will ask for. A layer that a video covers whole is neither read nor drawn.

A video rate can be a fraction (`fps` over `fps_den`). A caption page ends at a sentence, before a pause and when it is full, and goes away a moment after its last word. `CaptionStyle.for_frame` puts captions where apps do not cover them.

A crop that moves by parts of a pixel was measured with stripes (`shimmer_tests.blood`): with ten source pixels to a stripe nothing but rounding differs from the truth, with five it is about 4% softer between pixels, and finer ones more, as with any filter of four pixels. Only the outermost column of each side goes on in whole source pixels, because what a crop cuts off must not show. A moving crop costs nothing more to draw: 7.6 ms a frame against 7.9 for a still one at 1920x1080, and 28.1 against 28.0 at 3840x2160 (release build, a busy 4-core cloud machine, frames in turn).

An asset fills its area with the middle of its crop and is never stretched. Crop keys count from the start of the layer; two keys at one time make a jump. `comp.part_shown(layer, t, width, height)` says which part of the picture is in sight, and `style.pages(words)` where the pages of a caption begin; `check` uses both.

## Speed

Measured 2026-12-31: Intel Xeon at 2.10 GHz (AVX2, a cloud machine), release build, 1080x1920, a karaoke caption and a title over a synthetic film with a moving crop, 300 frames. Real time at 30 frames a second is 33.3 ms.

| Film | 4 threads | 2 threads | 1 thread |
|---|---|---|---|
| 1920x1080 | 5.7 ms | 9.1 ms | 16.6 ms |
| 3840x2160 | 13.3 ms | 21.1 ms | 36.2 ms |

Before pictures existed, the same caption over one colour took 3.2 ms on one thread. The film is in memory, so decoding and encoding are not in these numbers. Not measured on an M1.

```sh
RENDER_SPEED=300 blood test --release pkg/render -k speed --show-output
```

## Not here

- Emoji in colour, and scripts that need shaping, such as Arabic, Hindi and Thai. A character no font has shows as a box.
- Turning a photo by its EXIF orientation.
- Blur and shadows. A caption can have a line around its letters (`CaptionStyle.outline`), a title cannot.
- Breaking one caption word that is wider than its area. It sticks out, because a word is what gets highlighted and filled.
