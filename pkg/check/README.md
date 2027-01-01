# check

Measures a rendered clip against a quality floor before it is exported (issue #29). `check.blood` shows how to use it, `preset.blood` holds every value.

| Rule | Severity | Fires when (default preset) |
|---|---|---|
| `ends_in_word`, `starts_in_word` | P0 | The clip cuts through its last or first word |
| `flashing` | P0, P1 for moving patterns | More than three flashes in a second over a quarter of any 10 degree field |
| `text_off_frame` | P0 | Text leaves the picture |
| `ends_in_sentence` | P1 | The sentence of the last word goes on in the source |
| `stray_shot` | P1 | The first or last 0.5 s holds frames of another shot |
| `text_off_word` | P1 | Captions are more than 0.3 s from the spoken words |
| `text_over_text` | P1 | Text covers over 10% of a text the source already shows |
| `text_under_interface` | P1 | Text of a 9:16 clip is where a platform draws its own interface |
| `music_over_voice` | P1 | Music less than 12 dB under the voice in any second of speech |
| `frozen` | P1 | The picture stands still for 2 s while a video layer plays |
| `starts_in_sentence` | P2 | The sentence of the first word began before the clip |
| `caption_joins` | P2 | A caption line goes on with the next sentence |
| `caption_in_pause` | P2 | A caption stands through a pause of more than 1 s |
| `text_over_face` | P2 | Text covers more than 15% of a face |
| `text_contrast` | P2, P1 under 1.5 to 1 | Contrast with the pixels around the text is under 3 to 1 |
| `black_bars` | P2 | The source's own black bars are in the picture |
| `face_out_of_picture` | P2 | For more than 1 s a crop shows nobody although the source shows somebody there |
| `repeats_clip` | P2 | From `check_batch`: two clips share over a third of the shorter one |
| `loud_without_voice` | P2 | A second or more without voice is louder than the voice |
| `hard_stop` | P2 | A sound falls by 30 dB or more within 20 ms of a cut |
| `loudness` | P2, P1 over 6 LU, P0 silent although words are spoken | Integrated loudness is not -14 LUFS ±1 |
| `true_peak` | P2, P1 over 0 dBTP | True peak over -1 dBTP |

Nothing is P3 yet; the level is there for rules a preset may add.

### Why these levels

They follow a [review of 90 delivered clips](../../docs/research/user-needs.md): loudness was fine in all of them, captions and endings were not.

- **P0** is for a clip that nobody would want to publish as it is: a word cut in two, text cut off, silence, or a danger to health. It blocks, so it must hardly ever be wrong. A cut sentence is not here: it can be on purpose, and it is judged from a transcript that may lack a full stop.
- **P1** is what viewers notice at once and blame on the maker: half of the reviewed clips ended before the point was made, and 37 of 90 showed frames of another shot.
- **P2** is what makes a clip look careless. Joined sentences (79 of 90) and frozen captions (55) are common, but the clip can still be followed. If half of all clips were P1 for them, P1 would mean nothing. A missing beginning is P2 and a missing end P1, because a viewer picks up a sentence that has started more easily than one that never ends.
- Loudness and true peak come last among findings of the same level.

P0 blocks an export unless the user overrides it for that clip.

## Where the interface zones come from

Looked up on 2026-12-31. All three are written for ads or by third parties: none of the platforms was found to publish measures for ordinary posts. The pages themselves could not be opened from the build machine, so the official figures were read from search excerpts of those pages. **Someone should open them once and measure each app on a phone before these values are relied on.**

| Platform | Top, bottom, left, right | Source | Status |
|---|---|---|---|
| Reels | 14%, 35%, 6%, 6% | Meta, for ads: [Instagram Reels ad specs](https://www.facebook.com/business/ads-guide/update/image/instagram-reels); the bottom 35% also in the [Reels ads documentation](https://developers.facebook.com/documentation/ads-commerce/marketing-api/creative/reels-ads) | Official source, read second-hand, not measured |
| TikTok | 240, 660, 120, 120 of 1080 × 1920 | Third party: [ManyPixels](https://www.manypixels.co/blog/social-media-design/tiktok-ad-specs). TikTok's [own page](https://ads.tiktok.com/help/article/video-ads-specifications?lang=en) offers overlay files and no numbers, and says the zone shrinks with a longer caption | Unconfirmed |
| Shorts | 288, 422, 65, 130 of 1080 × 1920 | Third party: [AdManage](https://admanage.ai/youtube-shorts-safe-zone). Google's [own page](https://support.google.com/google-ads/answer/9128498?hl=en) shows the zone in a picture and [offers overlays](https://services.google.com/fh/files/misc/universalsafezones-youtube.pdf); the text has no numbers | Unconfirmed |

Other third-party figures differ by up to 250 pixels at the bottom. No zone is `confirmed` until somebody measured it in the app, and every finding that rests on one says it is an estimate.

## Other sources

- Flashing: [WCAG 2.2, 2.3.1](https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html), with its working definition of a saturated red. WCAG estimates the 10 degree field as 341 × 256 pixels of a 1024 × 768 screen; the same third by third of the picture is used here. A phone held close shows a smaller part of the picture in that field, so this is an estimate too. Stripes that move past turn every point light and dark without the picture flashing as a whole; read by the letter they count, but it is debatable, so they are P1 and do not block. Areas that flash in turn, such as the left and right half, do block: each is large enough by itself.
- Contrast: WCAG 2.2, 1.4.3, the 3 to 1 for large text.
- Loudness: ITU-R BS.1770-4. The tests compare it and the true peak with `mix`.
- The -14 LUFS, -1 dBTP, 12 dB, 15% and 0.3 s are the issue's or this package's own values, not platform rules.

## Limits

- Music under the voice needs voice and music as separate sounds. Without them the rule is in `skipped`.
- A cut is where a video layer of the composition starts or ends. A cut inside the source file is not known here.
- A sound that stops up to 20 ms before a cut, or a little after it, counts as stopping at the cut. A fade of 20 ms or more does not.
- Contrast compares with the pixels around the text, not those under the letters.
- A sentence ends at a mark (`.`, `!`, `?` and those of Arabic, Urdu, Hindi, Chinese and Japanese) or a pause: 0.7 s in a transcript without marks, 1.4 s in one with marks. After a dot that may belong to a short form ("5 a.m.", "plan B.") and after dots that trail off no rule fires. A transcript with wrong marks gives wrong findings.
- Whose sentence it is comes from the words: the first and last spoken word of the clip are looked up in the source. A muted shot over the talk changes nothing. A word that is not found there is in `skipped`.
- A video or colour over the whole frame hides what is under it unless its opacity is under 1. An image may have transparent parts that are not known here: text under it is still judged, and a stray shot, black bars, text of the source or a still picture under it goes to `skipped` instead of the findings.
- Text and black bars of the source count where the layer's crop puts them, and not at all where it leaves them out. When a crop moves, the bars are looked for in the middle of the layer and at every key.
- `face_out_of_picture` looks at every video layer ten times a second, with the crop of that moment. A face counts as in the picture when 60% of it is, in this layer or in another one of the same moment of the same file, such as the other half of a split screen. Somebody small beside the largest face of the layer is not missed, and neither is anyone while somebody else is in the picture: who should be shown is the maker's choice. Who was last seen inside the crop in this shot counts as sitting there and looking away until seen elsewhere. Seen elsewhere is a face at most one size away within 1.5 s, or up to 3.5 sizes between short looks (0.5 s or less). So with older facts, somebody who walks quickly out of a still crop may be taken for somebody else and not be reported. It is P2 because the places of faces are only as good as the facts: older ones have one place for two seconds or more. It needs the `Facts` of every video asset.
- Captions are compared with the speech when they have three words or more and at least two in five of their words are found in it, in order. With fewer, as in a translation, `text_off_word` is in `skipped`.
- The rules about words around the clip, stray shots, black bars and texts of the source need the `Facts` of every video asset. A rule that lacks them is in `skipped`.
- The seam of a split screen and a title across it are not checked.
- Flashing needs every frame. Faces and words are only as good as the ingest facts.
