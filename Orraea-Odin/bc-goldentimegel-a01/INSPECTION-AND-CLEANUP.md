# Inspection and cleanup, BC-GoldenTimeGel-a01

One AI built it and looked it over again in a separate pass. No human and no second reviewer has checked it.

## Read before building
All of base camp a00 (`line`, `book`, `ways`, `body`), whose sources are used as they are and not copied. The healing of one fibre is a00's `mend`.

## Found and repaired while building
| Found | Repair |
|---|---|
| A small gel full of nonsense stayed in doubt although all others knew better | layers vouch for cells (`sure`), and what is vouched for overrules the rest (`follows`) |
| It was overruled with what a failed cure had left in the working space, and then never came to rest | the fibre is fetched again first |
| Hopeless fibres were tried again and again | a fibre that looks the same as when it failed is left alone (`tried`) |
| The bench for lives tore holes into places that do not exist, so nothing was ever whole | such places are skipped |

## Second pass: trying to prove it wrong
- **Part of the judging was missing.** I had left out the runs with half of the small gels gone on the three larger nests, so N4 was not judged there. They were run afterwards with the same frozen program and seed, and passed.
- **Does somebody peek?** `src` never sees the original. Only the benches compare with it. `mend` says "whole" only when nothing is missing, nobody is in doubt and every check on every layer adds up.
- **Is the flat gel treated fairly?** It gets the same kinds of damage at the same strength on the same size, with a00's best cure, and it heals more in two of nineteen rows. That is said.
- **Is "touches so many cells" the whole price?** Cells touched, yes. Before the first write the echo is worked out once.
- **Do the tests bite?** At first badly: 14 of 23 planted mistakes were noticed. Tests for cells that doubt each other, for letters in circles, for goals under wounds and for the counted price were added. Now 18 of 23 (`receipts/faults.json`). The other five were looked at one by one, four of them planted in the judging program itself:
  - *raised hands are not seen*: healed exactly as often in all twenty kinds of damage on side 256, with fewer rounds. So this part of the healing is not needed there. It stays, because the source is what was judged, and the README says so.
  - *whole without asking all checks again*, *free cells believed at once*: no judged row on side 256 changes. Safety nets that had nothing to catch.
  - *a letter may go to a room that is no nearer*: 7,200 letters go exactly the same ways. Without it nothing would forbid going to and fro, so it stays.
  - *what failed is tried again*: only slower, by design.
- **A second voice**: `oracles/no_mistakes.py` makes the past tick by tick, finds with plain sets which losses can grow back, and floods the whole picture for ways. The page's engine was compared in 914 lines. That found one difference: what the page kept from a cure that had failed. The page was corrected.

## Not repaired, and open
- N2 failed on 32 in 32. A smaller outer or inner gel, or three layers, writes much cheaper; the mark stays failed.
- Three layers of 32 were not tried (they would need gigabytes).
- Tests, oracles and the page were finished after the judging; `src`, `cli` and the plan were not touched (`receipts/before-the-judging.sha256`).

## Cleaned up
Trial programs and helper scripts are gone. Built programs lived outside the repository and were removed after sealing. Nothing outside this folder was changed, except the entry in Tile-Tech.
