# What users of dictation apps and auto-clippers need

All pages were read on 2026-12-31. Existing notes on models and libraries are in [auto-clipper.md](auto-clipper.md) and [speech.md](speech.md) and are not repeated here.

## How to read this

- **Sources.** Mostly public issues of open-source apps, plus Hacker News comments and App Store reviews. An issue tracker shows what breaks, not how often, and its writers are more technical than most users. Issues were found by searching and sorting; most were read in part, without the comments below them.
- **Not readable.** Reddit, Trustpilot and G2 refused the page. So paying clipper customers are thinly covered, above all on credits and billing.
- **Strength.** *Strong*: three or more unrelated products, or measured. *Medium*: two products, or one with numbers. *Weak*: one voice, or a vendor.
- **[code]** marks what was read in our own source at `7439445`. Nothing here was tried on a Mac.
- [vendor] marks marketing. It is used for facts only.

## Dictation, ranked

### 1. Speech that disappears (strong, six products)

The most repeated serious complaint. The user talked for minutes and has nothing.

- Cancelled by accident: five minutes gone after Escape closed another window ([Hex 786](https://github.com/anomalyco/hex/issues/786)); 30 minutes gone ([FluidVoice 1038](https://github.com/altic-dev/FluidVoice/issues/1038)).
- The microphone went away: closing the lid lost 75 minutes ([FluidVoice 1464](https://github.com/altic-dev/FluidVoice/issues/1464)).
- The middle, the start or the end is missing, and a second run over the same audio has it: [VoiceInk 727](https://github.com/Beingpax/VoiceInk/issues/727) and [755](https://github.com/Beingpax/VoiceInk/issues/755), [Hex 1517](https://github.com/anomalyco/hex/issues/1517) (13 of 200 dictations in one user's count), [TypeWhisper 1896](https://github.com/TypeWhisper/typewhisper-mac/issues/1896), [OpenWhispr 1454](https://github.com/OpenWhispr/openwhispr/issues/1454).
- A paying Wispr Flow user lost notes "five or six times" and expected at least the audio to be saved ([App Store](https://apps.apple.com/us/app/wispr-flow-dictation-notes/id6497229487)).
- What they ask for: keep the audio, run it again, undo a cancel ([Hex 1032](https://github.com/anomalyco/hex/issues/1032), [Hex 1068](https://github.com/anomalyco/hex/issues/1068)).

Our position [code]: a text that could not be inserted is kept, which is right. The **audio** is not kept. In hold mode, any other key pressed during the hold drops the recording, even after four minutes (`native/mac_input/hold.blood`, `Held` + `Other`). A microphone failure drops it too (`Machine.step`, `MicFailed`).

### 2. macOS 27.3 changed the permission that pasting needs (strong, official)

- Apple split the old permission in two: Accessibility, for assistive apps, and **System & App Protection Override**, for the rest. A user can allow single apps only, or be asked each time. Grants given earlier stay valid. Developers must handle partial access ([release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes), [Apple news, 2026-11-16](https://developer.apple.com/news/?id=oqng0zjk)).
- New users of a similar app get stuck in setup: the app never appears under Accessibility and Continue stays off ([Handy 2727](https://github.com/cjpais/Handy/issues/2727), [2708](https://github.com/cjpais/Handy/issues/2708), [2803](https://github.com/cjpais/Handy/issues/2803)). [Handy 2546](https://github.com/cjpais/Handy/issues/2546) reports the same and names macOS 26; that version may be a mistake.
- [TypeWhisper 2054](https://github.com/TypeWhisper/typewhisper-mac/issues/2054) expects a trusted app whose Cmd+V is dropped without an error, and checks `CGPreflightPostEventAccess()` as well. Its author had not verified this on 27.3.

Our position [code]: setup asks for Accessibility, opens the `Privacy_Accessibility` page and shows "Allow Crastu under Accessibility". `crastu_input_can_post` accepts **either** check, so partial access can look like full access. Unsigned builds ask again after each update, so "earlier grants stay" may not help us.

### 3. Text that does not land, or the wrong text lands (strong, five products)

- The old clipboard is pasted instead of the speech: [Handy 502](https://github.com/cjpais/Handy/issues/502) (94 comments), [OpenSuperWhisper 153](https://github.com/Starmel/OpenSuperWhisper/issues/153).
- Chrome 155 and 156 ignore some pastes after a fast clipboard write. One user counted 13% to 24% misses in two Chromium 155 browsers against 0.4% or less in older Electron apps; fixed delays did not solve it ([Hex 212](https://github.com/anomalyco/hex/issues/212)). Also [VoiceInk 1000](https://github.com/Beingpax/VoiceInk/issues/1000).
- Keyboard layouts: apps that send the physical V key fail on Dvorak and Neo ([OpenSuperWhisper 90](https://github.com/Starmel/OpenSuperWhisper/issues/90), [OpenWhispr 1478](https://github.com/OpenWhispr/openwhispr/issues/1478), [VoiceInk 552](https://github.com/Beingpax/VoiceInk/issues/552)).
- The clipboard is not restored ([VoiceInk 185](https://github.com/Beingpax/VoiceInk/issues/185), [485](https://github.com/Beingpax/VoiceInk/issues/485)).
- The user changed app during transcription ([Handy 2574](https://github.com/cjpais/Handy/issues/2574)).

Our position [code]: we remember the target app, restore the clipboard, and see whether the paste was read, then type instead. That is better than a fixed delay. Two gaps: `post_paste` always sends `kVK_ANSI_V`, which on Dvorak is a different shortcut; and a clipboard manager that reads first would count as success, so a Chromium miss could stay hidden.

### 4. The first words are cut (strong, four products)

People speak as they press. Reports of 0.5 to 4 seconds: [VoiceInk 277](https://github.com/Beingpax/VoiceInk/issues/277) and [385](https://github.com/Beingpax/VoiceInk/issues/385), [TypeWhisper 315](https://github.com/TypeWhisper/typewhisper-mac/issues/315), [FluidVoice 751](https://github.com/altic-dev/FluidVoice/issues/751), [OpenWhispr 1944](https://github.com/OpenWhispr/openwhispr/issues/1944), and AirPods at 1.1 to 1.8 s ([FluidVoice 1718](https://github.com/altic-dev/FluidVoice/issues/1718), title only). Users notice this more than the time to the finished text. The roadmap measures only key-up to text.

### 5. Two languages (strong for the need, weak for Indonesian)

- Mixed in **one sentence**: [VoiceInk 2](https://github.com/Beingpax/VoiceInk/issues/2), [Hex 4065](https://github.com/anomalyco/hex/issues/4065) (Persian), [Hex 1835](https://github.com/anomalyco/hex/issues/1835) (Chinese), [FluidVoice 1387](https://github.com/altic-dev/FluidVoice/issues/1387) (Arabic), [Hex 1068](https://github.com/anomalyco/hex/issues/1068) (Turkish).
- Automatic detection picks a language the user never speaks: Polish heard as Russian ([VoiceInk 518](https://github.com/Beingpax/VoiceInk/issues/518)). The common request is "choose my two or three languages, detect only among these".
- One person left Handy for Wispr Flow because of Greek ([HN](https://news.ycombinator.com/item?id=50458784)); another pays for "seamless language switch" and an automatic dictionary ([HN](https://news.ycombinator.com/item?id=48896955)).
- Speech comes out translated: [OpenWhispr 188](https://github.com/OpenWhispr/openwhispr/issues/188), [Handy 2592](https://github.com/cjpais/Handy/issues/2592). Cleanup by a language model does it too ([FluidVoice 1624](https://github.com/altic-dev/FluidVoice/issues/1624)).
- **Indonesian:** one user reports calls "a lot of them mixed with english" and quotes these FLEURS word error rates: Qwen3-ASR 1.7B 5.37%, Whisper large-v3 6.08%, large-v3-turbo 7.20% ([Hex 3082](https://github.com/anomalyco/hex/issues/3082)). These are clean read sentences in one language, second-hand. No measurement of mixed Indonesian and English was found. A Nemotron streaming model gave unusable Indonesian captions ([meeting-transcriber 12](https://github.com/TrigrD3/meeting-transcriber/issues/12)).

### 6. Words nobody said (strong)

Whisper writes "Thank you for watching" in silence ([OpenWhispr 462](https://github.com/OpenWhispr/openwhispr/issues/462), [HN](https://news.ycombinator.com/item?id=47990553)). Vocabulary sent as a prompt can be pasted as the result ([OpenWhispr 851](https://github.com/OpenWhispr/openwhispr/issues/851), [743](https://github.com/OpenWhispr/openwhispr/issues/743)). A cleanup model answers a dictated question instead of writing it down ([OpenWhispr 688](https://github.com/OpenWhispr/openwhispr/issues/688), [523](https://github.com/OpenWhispr/openwhispr/issues/523)).

Our position [code]: only audio below −80 dBFS is skipped, which is a muted microphone, not a quiet room. Vocabulary is applied after transcription, which avoids the prompt problem.

### 7. Own words (medium)

Names and terms are asked for everywhere: [OpenSuperWhisper 19](https://github.com/Starmel/OpenSuperWhisper/issues/19), bulk import in [OpenWhispr 460](https://github.com/OpenWhispr/openwhispr/issues/460), learning from corrections in [TypeWhisper 708](https://github.com/TypeWhisper/typewhisper-mac/issues/708). The opposite complaint exists: a dictionary that changes ordinary words or links (FluidVoice 1578 and 1571, titles only).

### 8. Memory and idle load (medium, users disagree)

About 1 GB kept all day is a complaint ([OpenSuperWhisper 171](https://github.com/Starmel/OpenSuperWhisper/issues/171)), and 52 GB after idle hours is a bug ([TypeWhisper 800](https://github.com/TypeWhisper/typewhisper-mac/issues/800)). But unloading makes the next dictation slow, and people complain about that as well ([VoiceInk 595](https://github.com/Beingpax/VoiceInk/issues/595), [OpenWhispr 766](https://github.com/OpenWhispr/openwhispr/issues/766)). No single default suits all.

### 9. Cost and privacy (weak as a reason to leave)

Some leave paid cloud apps for price or privacy, but many such comments come from people showing their own app. Others stay because the paid app is more polished ([HN](https://news.ycombinator.com/item?id=48896955)). Local and free gets a user to try it. Reliability and language keep them.

## Clippers, ranked

The best single source is SupoClip's [review of 90 delivered clips](https://github.com/FujiwaraChoki/supoclip/blob/main/docs/clip-quality-review-2026-11-21.md) (17 tasks, 2026-11-21). By [issue 528](https://github.com/FujiwaraChoki/supoclip/issues/528) the clips came from accounts that had cancelled, so the sample leans to bad results, and it does not prove why they left. It is the maintainer's own review. On a scale to 5, 64 clips got 1 or 2, and one got 4. Loudness was −12.4 to −15.8 LUFS and there were no broken frames: **the clips were technically fine and editorially bad.**

| Problem | Clips of 90 |
|---|---|
| Caption line joins two sentences | 79 |
| Picture reduced to a third of the frame, blur above and below | 77 |
| Caption frozen through a pause | 55 |
| Wrong words burned in | 50 |
| Ends before the payoff, mid-sentence or on a question | 47 |
| Title over a face or on a split-screen seam | 43 |
| Frames of another shot at the start or end | 37 |
| Layout changes without a cut, or lasts under 1.5 s | 35 |
| Crop shows the wrong thing | 32 |
| Source's black bars kept | 15 |
| Footage repeated between clips | 10 |

Independent voices for the same points:

1. **Start and end (strong).** Clips Kitty users: endings "in the middle of a centense" ([249](https://github.com/ColinGPT9/clips-studio/issues/249)), wanting to move start and end ([242](https://github.com/ColinGPT9/clips-studio/issues/242), a comment). [Vendor] Zoupyu says its picker's edges moved by about 2.8 s when the transcript changed ([post](https://zoupyu.com/blog/why-ai-clipping-tools-suck)).
2. **The tool chooses, the person cannot (medium).** "just give us a fully manual editor" ([192](https://github.com/ColinGPT9/clips-studio/issues/192)); "Id actually hand pick my clips" ([144](https://github.com/ColinGPT9/clips-studio/issues/144)). They also want to say what to look for ([106](https://github.com/ColinGPT9/clips-studio/issues/106)), and one asks, in Indonesian, to paste a campaign brief with rules ([336](https://github.com/ColinGPT9/clips-studio/issues/336)). [Vendor] Zoupyu's summary of 24 people in a podcasting thread finds the same: the AI suggests, the person cuts. We could not read that thread.
3. **Captions need correction before they are burned in (strong).** Fix words and times, import SRT ([OpenClipper 5](https://github.com/GrepCut/OpenClipper/issues/5)); hide them in silence ([228](https://github.com/ColinGPT9/clips-studio/issues/228)); do not put them over captions the source already has ([SupoClip 291](https://github.com/FujiwaraChoki/supoclip/issues/291)); keep the style when the clip is opened in the editor ([193](https://github.com/FujiwaraChoki/supoclip/issues/193)); no captions on the part added by hand ([120](https://github.com/ColinGPT9/clips-studio/issues/120)).
4. **Framing with two people or a game (strong).** Users want to set the layout by hand when the automatic one is wrong ([OpenClipper 13](https://github.com/GrepCut/OpenClipper/issues/13), [SupoClip 512](https://github.com/FujiwaraChoki/supoclip/issues/512)). Cropping to the face also cuts off signs and on-screen text ([290](https://github.com/FujiwaraChoki/supoclip/issues/290)).
5. **Waiting without an end or a way out (medium).** 28% after 1 h 42 min ([316](https://github.com/ColinGPT9/clips-studio/issues/316)), "80 hours" and cancel does nothing ([291](https://github.com/ColinGPT9/clips-studio/issues/291), [364](https://github.com/ColinGPT9/clips-studio/issues/364)). SupoClip has several "stuck at 30%" and "stuck at 50%" reports ([67](https://github.com/FujiwaraChoki/supoclip/issues/67), [191](https://github.com/FujiwaraChoki/supoclip/issues/191)).
6. **Scores (medium).** Users do want to sort and filter by score when a stream gives 400 clips ([283](https://github.com/ColinGPT9/clips-studio/issues/283)). A missing score was a bug that mattered (15.5% of SupoClip tasks, [528](https://github.com/FujiwaraChoki/supoclip/issues/528)). But the top pick was once a "programme interrupted" card ([288](https://github.com/FujiwaraChoki/supoclip/issues/288)). [Vendor] Zoupyu got the same pick only 72.6% of the time from identical input.
7. **Cutting pauses removes what matters (medium).** Game action without speech ([281](https://github.com/FujiwaraChoki/supoclip/issues/281)) and sung music ([542](https://github.com/FujiwaraChoki/supoclip/issues/542)).
8. **No key, no card (medium).** Local models are too slow for long videos on a 16 GB laptop that gives 6 GB to Docker, says one user, who proposes to export a prompt and import the answer of any chat app ([517](https://github.com/FujiwaraChoki/supoclip/issues/517)).
9. **Uploads, credits (weak).** Confusion about automatic payment ([397](https://github.com/FujiwaraChoki/supoclip/issues/397)) and one angry line. Nothing solid could be read.

## Numbers with an official source

| Subject | What the platform says | Source |
|---|---|---|
| TikTok zones | No fixed numbers. The zone depends on format, caption length and extras. It is given as template files to download. We could not open the files. These are for **ads**. | [TikTok In-Feed ads](https://ads.tiktok.com/resources/help/article/tiktok-auction-in-feed-ads) |
| Shorts zones | Overlays differ by format and screen. A 1080×1920 template with pixel measures exists as a picture, which we could not open. Also for **ads**. | [Google Ads Help](https://support.google.com/google-ads/answer/13547298) |
| Reels zones | No official source could be read. | — |
| Loudness, TikTok, Reels, Shorts | **No official source found.** −14 LUFS for YouTube appears only on third-party pages. YouTube's help page on Stable volume gives no number. | [YouTube Help](https://support.google.com/youtube/answer/14106294) |
| Loudness, Apple Podcasts | About −16 LKFS ±1 dB, true peak not above −1 dB FS, measured by ITU-R BS.1770-5. | [Apple](https://podcasters.apple.com/support/893-audio-requirements) |

So −14 LUFS is a fair habit, not a rule to cite. The blogs' pixel numbers for the zones are left out here on purpose.

## The open issues against this

| Issue | Confirmed | Contradicted or weakened | Missing |
|---|---|---|---|
| #22 Offline | Local work is a reason to try an app | Weak as a reason to stay | — |
| #28 Ingest | Cuts, words, faces, on-screen text are all needed | — | Black bars; words with zero length (they made captions vanish, [289](https://github.com/FujiwaraChoki/supoclip/issues/289)); who speaks |
| #29 Check | Captions over faces, wrong ends | Loudness was not what made clips bad; "platform guidance" has no public numbers | Ends, stray frames, seams, source text, repeated footage |
| #31 Scoring | Scores as advice; never hide early | Users want a filter by score on long streams | Search by request; a visible "why"; the picks just below the line |
| #32 Proxies | — (no user voice found) | — | — |
| #33 Mixer | — (no user voice found) | — | — |
| #35 Renderer | Same captions in preview, editor and export | — | Caption lines follow sentences and pauses |

## What this changes in the plan

Ordered by what to do first. Rows without an issue number need a new one.

| Issue | Proposal | Evidence |
|---|---|---|
| New, dictation | Support macOS 27.3 setup: name the new permission, open its page, test `CGPreflightPostEventAccess()` separately, say when only some apps are allowed. Try it on a **new** 27.3 user account. | Strong |
| New, dictation | Never drop speech of more than about 5 s. On cancel, another key or a lost microphone: keep the audio and offer "Undo" and "Transcribe again". Keep only the last recording, on this Mac, for a short time, and say so in Privacy. | Strong |
| New, dictation | Find the key that types "v" in the current layout, or go straight to typing. Test Dvorak, and 20 dictations in a row in current Chrome with a clipboard manager running. | Strong |
| P1 exit criteria | Add: time from key down to first recorded sample, built-in microphone and AirPods. | Strong |
| New, dictation | Setting "My languages" (up to three). Detect only among these where the model allows it. Record 30 mixed Indonesian and English sentences of our own before choosing a default model. | Need strong, model weak |
| New, dictation | Use the voice gate before Whisper, so a quiet room gives no text. | Strong |
| #29 | First rules in this order: ends mid-word or mid-sentence; another shot in the first or last 0.5 s; caption over a face, a seam or source text; caption held through a pause over 1 s; two clips sharing more than a third. Then loudness. | Strong |
| #29 | Keep zones as dated data per platform, measured by us and marked "not official". Keep −14 LUFS as a changeable default. | Official pages |
| #28 | Add the active picture area (black bars) to the facts, and repair words with zero length. `Facts` has neither today. | Medium |
| #31 | Show the picks before rendering anything, include those just below the line, and let the user sort and filter. Add a text field "what to look for" that also takes a brief. | Medium |
| #31 | Without a provider: export the prompt and import the answer. Small, and it needs no key. | Weak, one voice |
| #35 and captions | Break lines at sentence ends and at pauses over 1 s, never by word count alone. Correct words before rendering. Import SRT. | Strong |
| P3 clipper UI | Start and end move by word, and "add the line before or after". A layout choice per shot: one face, two faces, whole picture. | Strong |
| P3 jobs | Every stage shows progress and really stops on cancel. Finished stages stay. | Medium |
| #32, #33 | No change. They rest on engineering reasons, not on user voices. | — |
