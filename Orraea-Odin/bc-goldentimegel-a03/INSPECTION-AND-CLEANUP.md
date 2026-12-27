# Inspection and cleanup, BC-GoldenTimeGel-a03

One AI built it and looked it over again in a separate pass. No human and no second reviewer has checked it.

## Read before building
Base camp a00 (`body`: goo, tubes, letters), a02, `harmonia-why-a001` (the five reasons), `blastema-a002` (three feelings, two programs), `auto-council-a002/src/ac2.odin` (links earn their place by their record, otherwise a fixed neighbourhood).

## Found and repaired while building
| Found | Repair |
|---|---|
| Roads were laid while homes still rolled, which wasted goo | a road is laid when all have come to rest |
| Why held no roads in chaos, since it counted only letters written | it counts letters received too |
| The first control, homes that stand still, were born at the ideal place already and proved nothing | homes on places chosen by lot (SPREAD) |
| The way that was meant to fade its roads had become bare goo | two ways: FADE and GOO |
| The page lost letters when a hole opened under them (2 in my trial); the library lets them slip to the rim | the page does so too: 40 holes on top of letters, none lost |
| A planted mistake that switched off the homes of the control went unnoticed | a test that they are used and shorten the roads. The rows of the judging had shown them in use |

## Second pass: trying to prove it wrong
- **M3 failed by three letters.** A copy of the judge that prints them gave the same rows and showed a pocket of one place at the edge. The mark stays failed, and nothing was changed.
- **M5 failed.** The young mind won two practice rounds and lost one. Thirty lives say 0.6 %. Not rescued.
- **Do the homes see more than they say?** `turn` reads only the places of a node and of those whose hands it holds. Two things are shared by all and written down as limits: roads wait for all homes to rest, and lanterns know each other's places.
- **Is the planner a straw man?** In each round it sets every crossroads on its best place, tries every fork of two roads on the whole map, and takes the one that saves most. It is not proven best, so "as short as a planner" is all that is claimed. The homes lose on 1,597 of 5,000 maps.
- **Is `_TOLD` fair?** Those ways are given the true habits of writing, in all three arms alike.
- **A second voice.** `oracles/no_mistakes.py` tries every hand by brute force, over ways worked out by Floyd and Warshall, and checks that no home at rest should still roll. `oracles/page_replay.js` lives eight lives with the page's own engine.
- **Lean.** Both statements are about one axis and one step. They do not say that the roads end up shortest.
- **Do the tests bite?** See `receipts/faults.json`. One mistake (homes roll away from their hands) is noticed because a test never ends, which is what such homes do.

## Not repaired, and open
- M3 and M5.
- A letter in a closed pocket gives up at once. It could wait for the wound to heal.
- Tests, oracles, build script and page were written or finished after the judging had begun. `src`, `cli`, the plan and `marks.py` were not touched (`receipts/before-the-judging.sha256`).

## Cleaned up
Trial programs lived outside the repository and were removed after sealing. Nothing outside this folder was changed, except the entry in Tile-Tech.
