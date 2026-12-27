# Inspection and cleanup, harmonia-sure-a001

Review: by the AI that wrote it, nobody else.

## What was inspected

- **Is the comparison fair?** TRIO is the sealed code itself, on the same lives with the same dice. This package's own code with nothing new switched on equals it in idea, decision and questions (a unit test, and all 96 practice lives).
- **Does she peek?** The habit tries ideas on in the ticks she has listened to. A unit test replaces the deciding ticks and demands the same questions and the same idea. PEEK, which may look, was no better.
- **Is the trying-on a second chance to be fooled?** It can only prolong the asking. The final say is unchanged.
- **Were real tiles used for tuning?** No setting was tried on them. But I knew which had failed, and made toys like them.
- Taken over from the trio and written again here because it is private there: the race, the choice of the moment, the sorting behind glasses (about 100 lines). The habit sits in the middle of the race, and a sealed package is not changed.

## What was found and repaired

1. **The diagnosis in the trio's README was incomplete.** It named one reason for falling silent. On toys even "always all questions" stopped early, which led to the other two.
2. The page's rules were written for at most 16 wires. With the shy box's 30: too small arrays, a checkerboard of 16 places, and lamp patterns remembered by their lower 16 bits, which made different recipes look equal. Found by replay
   (56 of 320 lives, then 6 of 640), now 0 of 640. The older pages have no tile with more than 16 wires and are not affected.
3. The planted fault "she peeks at the deciding ticks" was not noticed at first: my test used only lives in which she asks all eight questions anyway. The test now demands lives that stop earlier.

## Tried and dropped, on toys

- A last patient sorting by Ferryman when the questions are used up: one life better in 160.
- Asking about moments in which she heard nothing, instead of any moment: no difference.

## After the judging

- `cli/shy.odin` and one line in `cli/main.odin` were added after the judging. The habit, the judge, the worlds and the plan are unchanged; the build checks their fingerprints and repeats the judging.
- The table "what really holds her back" sorts lives by causes that I named after seeing them.

## Checks

- 7 unit tests, 18 planted faults (`receipts/faults.json`), 640 lives replayed by the page's own rules. All results are the same when run again; the build demands it.

## Open

- 12 lives still end turned down with questions left: the idea sounded right in the old ticks, and not in the fresh ones.
- Why eight answers do not help in most of the 84 lives was sorted by kind, not followed life by life.
- The shy box is one box for each size; its words were not varied.
- Everything that was open in the trio stays open, except the early silence.
