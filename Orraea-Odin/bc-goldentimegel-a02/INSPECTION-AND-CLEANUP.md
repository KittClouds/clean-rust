# Inspection and cleanup, BC-GoldenTimeGel-a02

One AI built it and looked it over again in a separate pass. No human and no second reviewer has checked it.

## Read before building
Base camp a00 (`body`, `book`), a01 (`nest`), the TwinTsugi byte in `twintsugi-beam-a001/src/tt1_core.odin`, and my own earlier look at scars (120 lives, 32 x 32: a hole over a busy road left a cheaper body in some lives and a dearer one in others; melting every road made it better in 64 of 120 and worse in 8).

## Found and repaired while building
| Found | Repair |
|---|---|
| With 31 sleepers by lot the others once could not wake them (pilot, 1 of 8 nights) | the gel tries the waking first (`can_wake`); who cannot be woken stays awake |
| The homes first were to count roads that nobody walks. In a steady world there are few, and the dream saved matter anyway | the word is road for every letter, so a busy detour counts too |
| One planted mistake makes a test run for ever, and the script that plants them stopped only the compiler, not the test, and waited | it stops everything it started; the whole build was run again |
| Always the same gels had the highest word and dreamt in vain | a lottery with tickets instead of an order |

## Second pass: trying to prove it wrong
- **My own first number was wrong.** Ten pilot lives said that the homes save 27 % where the lot saves 11 %. Thirty fresh lives say 27.5 and 24.8. The mark failed and stays failed. The table shows the lot beside the homes everywhere.
- **Would the body have become cheaper anyway?** Every life is compared with a life that does not dream, over the same ticks, with the same letters, and measured in a quiet stretch after the last night.
- **Does somebody keep a secret copy?** `forget` wipes all twelve cells of every place of a sleeper. `src` has no other store. The control in which all forget is never whole again. There the test bench writes a new book from outside so that life can go on, and this is counted as not whole.
- **Is the choice needed?** No, and that is said in the README.
- **Is the comparison fair to letters?** Slower or faster is measured against the shortest way of the same letters. The worst single life is given too.
- **Do the tests bite?** See `receipts/faults.json`: 20 planted, all 20 noticed, 17 by the tests and 3 by the comparison with the page.
- **A second voice**: `oracles/no_mistakes.py` works out homes, sleepers and choices from the definitions with other means. The page's engine lives the same four lives tick by tick and says the same 300 lines; the last ones are sums over all goo, roads and memory.

## Not repaired, and open
- D4.
- The homes' two bits for doubt are not protected (that is how TwinTsugi's byte is). A knocked doubt bit can make a home change its word one or two hearings too early or too late.
- Nothing goes wrong during a night here. Damage while many sleep would find fewer who can help.
- Tests, oracles and the page were written after the judging; `src`, `cli` and the plan were not touched (`receipts/before-the-judging.sha256`).

## Cleaned up
Trial programs and helper scripts are gone. Built programs lived outside the repository and were removed after sealing. Nothing outside this folder was changed, except the entry in Tile-Tech.
