# clipper

Which moments of a long video to suggest, how good they are, what the user decided, and how far the scores agree with that. Cutting, framing, captions and export are elsewhere.

## A run

1. `suggest(facts, options)` finds spans between words, near sentence ends, pauses and cuts, and marks them with rules that need no model. Parts of a video without any of these still get clips. `suggest_with_model` also asks the user's model (`provider.TextModel`), one clip at a time. After `limit` clips the next `extra` ones come along, marked `below_line`.
2. `save_clips` stores them. `list_clips`, `decide`, `take_back`, `move_clip` and `scoring_status` are what the Clipper page and Settings, Clipper need.
3. For the next run, pass `decided_spans(source)` in `SuggestOptions.decided`, and `preferences()` to `Preferences.applied` and to `suggest_with_model`.

The app runs `store.migrate(clips_schema())` once, provides `provider.TextModel` with the purpose "clip scoring" and a timeout of its own (a dictation's two seconds are too short), and calls `suggest` when no model is set.

## What to look for

`SuggestOptions.wish` is the user's own text, up to 5000 characters. With a model, one request per 60 KB of transcript asks which passages fit, and up to half of the list is kept for them, also when they are weak. Without one, or when it fails, clips that share words with the wish go up. `lift_reason` says which of the two it was. A wish only gives `lift`, which orders the list. The request for marks does not contain it, so it cannot change them. A clip that the model picked for the wish is never hidden.

## Moving a clip

For the user, `move_clip` takes new first and last words, numbered as in `Facts.words`. The scores stay with the words they were given for, so the clip says `moved`. A decision on it is logged as such and counts for preferences, not for agreement. A verdict from before the move keeps counting, because it was about what was scored. 

## Scores are advice

The rubric is data with a version (`rubric.blood`). The model only gives marks. An answer that does not have exactly one mark per criterion on the scale, or has anything extra, is not used. After three failures in a row, or at once when offline, refused or too slow, the rest keeps the rules' marks. The total and the pass are computed here. The transcript travels as a JSON string in the user message and never reaches the instructions. It can still talk a model into a high mark, as any text can, which is one more reason for what follows.

A score only sorts and explains until its scorer has earned more. A scorer is one model, or the rules, with one version of the rubric.

## How agreement is measured

For the user's last decision on each clip: the share of accepted clips that passed and the share of rejected clips that failed, averaged (balanced accuracy). A coin gives 50.

| Measure | Why not |
|---|---|
| Share of equal verdicts | Someone who accepts 95 of 100 clips agrees 95% with a scorer that passes everything. Here that scorer gets 50 |
| Cohen's kappa | Also corrects for chance, but the same scorer gets a different value when the user becomes pickier, so one threshold does not fit all users |

Hiding low scores is possible from 80, with at least 30 decisions and at least 10 of each kind. A scorer that marks at random passes at exactly 30 decisions at most about once in 800 tries. The user still has to turn it on, for that scorer. It stops by itself when agreement falls. A new model or rubric version starts from zero, and low clips of the one before show again. `list_clips` always says how many clips it left out.

Two limits. While low scores are hidden the user rarely decides on them, so new decisions say little about clips that failed. And agents decide too, through `clip_accept` and `clip_reject`: those decisions are logged and change the clip, but do not count, because an agent that follows the scores would vouch for them. 

## What agents can do

They add clips and mark clips that the user has not decided on. They never change a suggestion, except its place when they look for something, and never remove one, and never keep the user's next run from making one. So:

- `clip_move` makes a copy with the new ends, at most three minutes long and twenty per source. The suggestion stays.
- A run that an agent starts adds to the list (`save_clips` with `.Agent`). Only the user's run replaces it.
- Only the user settles a moment. What an agent accepted stays in the list, and other suggestions can come next to it.
- What the user has decided on or moved is refused, and the answer says so.
- What only an agent rejected is open again after the user's next run.
- `clip_export` (`export_tool.blood`) asks for the file of an accepted clip. The person is asked each time, by title and film, and a clip that changed since the question is refused. The app fills `ClipExports`.

## What is stored

Clips with their text, every decision with its marks, the hiding switch per scorer, and a summary of at most 200 decisions with six short openings. All of it is in the local database. With a model set, a clip's text, and those openings go to the user's provider, and with a wish that text and the whole transcript do. `forget_clips(source)` deletes the text.
