# mix

One mixer for preview and export. Start with the doc comment in `mix.blood`.

## Why our own graph

`blood pkg search` (Blood 0.0.28) has no mixer; the nearest is `Studio` in `audio`, a fixed rack of synthesisers and drums that also renders the same bits for any block size, but it plays notes and whole clips held in memory, without timeline clips from files, fades per clip or ducking under speech. We keep our graph and take the measuring from `audio`: K-weighting for loudness, and WAV decoding in the tests.

The question for the Rust version, Firewheel or our own, was answered in `docs/spikes/mixer-graph.md`.

## Which gain preview plays at

The mixer's own, `Config.master_gain`, which is 1.0 unless it is set. Preview is not at the export's loudness by itself. To hear the export, measure on a second mixer for the same timeline and hand the gain to the player:

```blood
let level = measuring.match_loudness(0, timeline_end, mix.SOCIAL_TARGET_LUFS)?
player.set_gain(level.gain)?
```

After that the device gets the samples of the export, before its 24-bit rounding.

## Speed

`Clip.speed` is percent, 25 to 400. Every output sample is a weighted sum of the source around its place (a windowed sinc, lower for a faster source, so that nothing folds down), which makes the sound higher when it is faster, like a tape. `blood pkg search` (0.0.28) finds nothing for time stretching, and one of our own would have to keep the promise that a seek gives what playing gives.
