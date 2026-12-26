# Inspection and cleanup: the Tiles view in SeekerType

Date: 2026-12-25. Standing: application work, uncommitted and unregistered. Review: AI only, by the author.
Nothing here is research evidence; the view exists to look at tiles, not to measure them.

## What was inspected before building

- The code, not only the READMEs, of `kintsugi-fano`, `apate`, `qst-v3` and `holotsugi-qst`: what one beat is, what it needs, what it can refuse. All three benches import them unchanged.
- How the dock, the header, saved layout, keys, timers and worker threads of SeekerType fit together.
- `Tile-Tech/tiles.json` (111 tiles and 63 smaller ones) and the `import` lines of all of them.

## What each bench really runs

| Bench | Path from click to picture |
|---|---|
| Heal | `heal_use` → `kf.hurt` / `kf.paint`; every beat is `kf.doubt` or `kf.mend` in the order of `kf.heal` |
| Trick | `trick_plan` → `ap.scheme` and `ap.way_there` on a thread; every tick is `ap.track`, and `ap.throw` with a seeded die for the Shield |
| Alive | every beat is `hq.see` or `hq.regrow`; the program beside it is the tile's own rival `Packed` |

The benches know the truth and use it only to colour what is wrong. No tile is handed it, except Apate, whose game that is.

## Found and repaired

1. Healing was over before the eye could follow and left no trace: slower beats, and gold seams around every cell that came back.
2. The status line pushed the buttons below it down when it wrapped, and so did the replay notice: it now has a fixed height.
3. "Same again" on Alive would have replayed hours: it passes over all but the last 100 beats, still exactly.
4. A note opened from the sidebar, the Hall or a link stayed hidden behind the view: opening one now shows it.
5. A test gap: a score counted too high on Alive went unnoticed. `alive_score_recounted` gives the tile every sighting again and counts for itself.
6. The map lacked tiles that the catalogue does not list, Apate among them, and lost underscores in descriptions.

## Tried against it

Eight faults put into a copy of the bench code: the healing beats in the wrong order, healing that stops early, Apate's worth counted for the wrong key, signs turned twice, a replay that keeps the old future, one that forgets the last blow, an inflated score, and a damaged map. Seven were caught at once, the inflated score after repair 5.

7. Heal said "Round 3" just before "Mended in 2 rounds", since the last look counts as no round: it now says it is looking once more. Trick coloured 41 wrong answers red and 36 green, for no reason: one colour now.

## Seen working in the full app

A separate copy (`seekertype-tiles.exe`) on a throwaway workspace with two invented notes, driven by posted clicks and keys:

- all four tabs, with the graph and models loaded; whole games against QST-V3 (41 wrong of 200 for 160 signs, 200 for 800) and the Shield (36 for 160);
- Esc, TILES, Close, ATLAS, Ctrl+K and opening a note all give back the dock as it was; typing while the view covers the page does not reach the note;
- both side panels open, split view, scrolling the controls and clicking what was scrolled to;
- closing the app while Apate plans: gone in about a second, notes unchanged, and the saved layout is the one from before Tiles;
- no CPU while nothing moves; memory level at 855 MB with Alive on Fast for 24 s, and the 66 MB of Apate's search given back.

Windows logged a `RADAR_PRE_LEAK_64` notice (fast growth, not a crash) for this copy. The app grows by about 730 MB in its first seconds, before Tiles is opened, and older builds without Tiles drew the same notice on 2026-12-21. The measurements above found no growth from Tiles, but the notice does not say what set it off.

One TILES click in the early checks had no effect. The same sequence again, and 20 clicks in a row, all worked. Not explained.

## The model tests

Two of four runs of the 8 model tests failed, each time on another model that did not load (Kammi's, then the voice). The runner starts all tests at once. In two passing runs that took the GPU to 11.1 of 12.3 GB, with 4 GB already in use by other programs. One at a time all 8 pass and the peak is 8.0 GB, so `build.ps1` now runs them that way. The GPU was not being watched during the two failures, so lack of memory is the likely cause, not a proven one. The app code is unchanged by this.

## Not resolved

- **The map ages.** It shows the tiles of the day `tools/tile-map.py` last ran. Other sessions add tiles daily.
- **65 of 274 tiles have no description** because nobody has written one; the card says so. The others are quoted from their own papers, cut to length, and not checked.
- **"On hold" is read from the papers by a pattern.** A tile that words its status in another way shows "gives no status".
- **Apate cannot be interrupted** while she plans. A changed game waits for her, up to ten seconds; closing the app does not.
- Only three benches. Tiles cannot be wired together by hand.
