# Inspection and cleanup, holotsugi-qst-a001

Self-audit by the AI that wrote the package. Nobody else has reviewed it.

## Inspected

- **Donors, read-only:** source of `holo`, `kintsugi`, `qst`, `qst-v3`, and the noise and search ideas of `apate` and `nemesis`. Only `qst-v3/src` is imported, for one rival. None was changed.
- **Execution path:** `act` calls `see`, `rest`, `add`, `regrow`; the tournaments call the same procedures. The players get the noisy signs only; the true byte is used for drawing and for scoring.
- **State:** the body is a `u32`. A first version remembered "nothing seen yet" through the receipt chain. That was state outside the 4 bytes, so it became the act `START`.

## Defects found and repaired

| defect | repair |
|---|---|
| With the four T alone the body lost to four plain copies. The cell had too few laws to judge by. | The 280 laws of four cells were found; the body listens to 13 per cell |
| The status PART was never met in the test life (a001) | more cells are lost there |
| Resting sheets were followed for 64 beats only, so slow ones counted as restless | exact cycle detection |
| The copies played a rule taken from a trial with two beats, two entries off the best (a002). This flattered our body. | best rule; eight climbs in different orders all end in it |
| Three deliberate faults went unnoticed (a002): which law wins in a damaged sheet, one entry of the threshold table, an unknown act with a correct root | a unit test, a checked fact, a unit test |

## Removed or consolidated

- Constants of all rivals were tuned again with the final code (`trials/tune`) and replaced.
- One table-driven search result (`f` in `trials/majority`) was replaced by the formula `max(p, 4 - p)`. The held-out score stayed the same within noise.
- Programs built by the trials are deleted from the output folder. Private copies made for the deliberate faults are deleted at the end of the run.

## Tried to disprove

- **Is the reading doing the work?** Partly. Reading looks at the whole sheet and corrects five cells. The latest sighting gets the same reading and is far worse, so the memory matters.
- **Is it only a repetition?** Four copies with their own rule are clearly worse overall, and better with fast changes and much noise. This is in the README.
- **Are the streams fresh?** Searches used seeds `speed << 32 | 1` and `| 2`; the gates use `0x4A51 << 32` and up. The gate run was looked at before the copies' rule was corrected; the body's own rule was not changed after the first look.
- **Could the healing counts be an artefact of symmetry?** The Python checker recounts them by a different method, jumping ahead in the map of all 2^24 sheets, and proves the eleven lost cells by searching for sets that no law helps.

## Unresolved

- Wrong cells: healing promises three, the distance would allow five. No rule that sees only 13 laws was found that reaches it.
- It is only level with an ordinary 4-byte program. Living costs something, and the README says so.
- The rule was found by search. There is no proof that it is the best local rule.
- Noise aimed at the body was not tried.
- The page keeps the mask of removed cells next to the 4 bytes, and if no law can tell them it lets them start empty.
- The timing depends on how busy the computer was; the receipt says whether it was quiet.
