# check

Measures a rendered clip against a quality floor before it is exported (issue #29). `check.blood` shows how to use it, `preset.blood` holds every value.

| Rule | Severity | Fires when (default preset) |
|---|---|---|
| `loudness` | P2, P1 over 6 LU, P0 silent | Integrated loudness is not -14 LUFS ±1 |
| `true_peak` | P2, P1 over 0 dBTP | True peak over -1 dBTP |
| `music_over_voice` | P1 | Music less than 12 dB under the voice while someone speaks |
| `loud_without_voice` | P2 | A second or more without voice is louder than the voice |
| `hard_stop` | P2 | A sound falls by 30 dB or more within 20 ms of a cut |
| `frozen` | P1 | The picture stands still for 2 s while a video layer plays |
| `flashing` | P0 | More than three flashes in a second over a quarter of any 10 degree field |
| `text_off_frame` | P0 | Text leaves the picture |
| `text_under_interface` | P1 | Text of a 9:16 clip is where a platform draws its own interface |
| `text_over_face` | P2 | Text covers more than 15% of a face |
| `text_off_word` | P1 | Captions are more than 0.3 s from the spoken words |
| `text_contrast` | P2, P1 under 1.5 to 1 | Contrast with the pixels around the text is under 3 to 1 |
| `ends_in_word` | P0 | The last word goes on after the end of the clip |

P0 blocks an export unless the user overrides it for that clip.

## Where the interface zones come from

Looked up on 2026-12-31. All three are written for ads or by third parties: none of the platforms was found to publish measures for ordinary posts. The pages themselves could not be opened from the build machine, so the official figures were read from search excerpts of those pages. **Someone should open them once and measure each app on a phone before these values are relied on.**

| Platform | Top, bottom, left, right | Source | Status |
|---|---|---|---|
| Reels | 14%, 35%, 6%, 6% | Meta, [Instagram Reels ad specs](https://www.facebook.com/business/ads-guide/update/image/instagram-reels); the bottom 35% also in the [Reels ads documentation](https://developers.facebook.com/documentation/ads-commerce/marketing-api/creative/reels-ads) | Official, for ads |
| TikTok | 240, 660, 120, 120 of 1080 × 1920 | Third party: [ManyPixels](https://www.manypixels.co/blog/social-media-design/tiktok-ad-specs). TikTok's [own page](https://ads.tiktok.com/help/article/video-ads-specifications?lang=en) offers overlay files and no numbers, and says the zone shrinks with a longer caption | Unconfirmed |
| Shorts | 288, 422, 65, 130 of 1080 × 1920 | Third party: [AdManage](https://admanage.ai/youtube-shorts-safe-zone). Google's [own page](https://support.google.com/google-ads/answer/9128498?hl=en) shows the zone in a picture and [offers overlays](https://services.google.com/fh/files/misc/universalsafezones-youtube.pdf); the text has no numbers | Unconfirmed |

Other third-party figures differ by up to 250 pixels at the bottom. A finding that rests on an unconfirmed zone says so.

## Other sources

- Flashing: [WCAG 2.2, 2.3.1](https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html), with its working definition of a saturated red. WCAG estimates the 10 degree field as 341 × 256 pixels of a 1024 × 768 screen; the same third by third of the picture is used here. A phone held close shows a smaller part of the picture in that field, so this is an estimate too.
- Contrast: WCAG 2.2, 1.4.3, the 3 to 1 for large text.
- Loudness: ITU-R BS.1770-4. The tests compare it and the true peak with `mix`.
- The -14 LUFS, -1 dBTP, 12 dB, 15% and 0.3 s are the issue's or this package's own values, not platform rules.

## Limits

- Music under the voice needs voice and music as separate sounds. Without them the rule is in `skipped`.
- A cut is where a video layer of the composition starts or ends. A cut inside the source file is not known here.
- Contrast compares with the pixels around the text, not those under the letters.
- Flashing needs every frame. Faces and words are only as good as the ingest facts.
