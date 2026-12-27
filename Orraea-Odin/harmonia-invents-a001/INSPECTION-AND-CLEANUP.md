# Inspection and cleanup, harmonia-invents-a001

Review: by the AI that wrote it, nobody else.

## What was inspected

- harmonia-a001's organs (`harmonia/src`), harmonia-a002's extra tiles (`harmonia-a002/boxes`) and the sister's box (`harmonia-lack-a001/src`). Imported, not copied, not changed. The sister runs by her own rules.
- **Does any truth reach her?** `invent` and `world_agrees` get wires, the spare copy and the notebook. `send` returns the unhurt wires too; only the way "told" uses them. The truth is used in `count_right` only.
- **Do the parts contain a cure?** No part names or performs one. But the maker knew the harms when choosing the parts. `cli/worlds.odin` was fingerprinted first and never changed (the build checks this). It proves the order, not a clean head.
- **Is the comparison between parts and notebook fair?** Same lives, same shelf, same number of looks (67,147 a life on average for both). The notebook only decides over which glasses she looks a second time, and what counts as a word.
- The notebook comes from `childhood`, which the build runs again and compares.

## What was found and repaired

1. **The shelf had lost recipes.** A single "already filled in" lamp was filed under what it does together with "now". So every recipe that really joins these two counted as known and was thrown out. For leaks she wore
   one-tick-late glasses instead. Found after the judging, by checking her recipes with a second program. Repaired in `src/shelf.odin`; childhood, practice and judging were repeated with the same dice; no habit was
   changed. All lives 55.91 -> 57.91 %, the same predictions held and failed. First results: `receipts/before-the-repair/`. Fingerprints: `before-the-judging.sha256`, `after-the-repair.sha256`.
2. **The reader accepted nonsense** ("the lamp at the place of a lamp"). It counted things but not their kind. Repaired. Only the notebook is read this way, and it held no nonsense.
3. **First tests were too weak.** Of 23 planted faults 20 were caught, and the shelf fault of point 1 would not have been noticed by a unit test. Four tests were added or sharpened. Now 23 of 23.
4. The sister's rule for the usual state of a first dark word was already known to be faulty in harmonia-a001. `feel` here has the repaired rule. `ha.grow` is used as sealed, with the fault: it changed no answer in 2,640 lives before.
5. My first try-out of the page had her notebook switched off by a mistake in the try-out, and looked like a fault of the page. It was not one.

## Tried and dropped, all on toys

- "What was understood must stay understood": prevents 5 of 24 mistakes and loses 60 of 135 successes. Glasses often help just where she was confidently wrong.
- "At least a fifth more": blocked right cures where much noise is. Replaced by "a quarter more, or three times as much".
- 6 and 8 pages in the notebook instead of 4: 76.0 and 76.3 instead of 77.5 % in practice.

## Checks

- 9 unit tests, among them: the fast way through the shelf agrees with the plain way for every recipe; nothing is missing on the shelf; painted glasses are refused.
- 23 planted faults, `receipts/faults.json`.
- The page has rules of its own in another language. It lived 348 judged lives again (every one with a tile of at most 16 wires that it knows) and came to the same glasses, the same shape, the same decision, the same answers and the same number of looks.
- All results are the same when run again.

## Open

- About 1 recipe in 28,000 is still missing: two that differ in one single moment can look the same by chance (`w / t`). It was measured and left.
- 9 of the 23 planted faults are noticed only by a short practice run whose result is sealed, not by a unit test. Such a run says that something changed, not what is right. See `receipts/faults.json`.
- The wall of proper words, the length of recipes and "every third tick" stay as they are. See the README.
- Time was not measured as a result. A hunt takes about half a second in the web page.
