# lst-a002 · Liquid State Transducer (Tile 14)

Descendant of `lst-a001`, which stays sealed: the build checks its files before and after. The phases, sizes and commands are described in the [lst-a001 README](../liquid_transducer/README.md). This file covers what changed.

It is still not a drop-in for `kitsune-fst`: a cell gives one bit for a 6-bit address and has no arcs, weights, output strings or composition.

## What the review asked for

| Item | Outcome |
|---|---|
| Normal error rate `mu` drains to 0 | **Real. Fixed another way**, because the suggested update made detection worse |
| Five of eight envelope pairs are copies | **Real. Fixed** as suggested, with leaks offset by 0, 1, 2, 3 in each half |
| Wire the envelope into the answers | **Done.** It answers only while nothing is frozen, and only with at least 12 fewer errors out of 64 than the rule |
| Look at the shelter again after 64 unsettled ticks | **Done** |
| Allow more probe misses when noise is high (optional) | **Tried and left out.** At 10% noise, false wakes on D went from 1 to 9 in 200 streams, and learning a one-answer change got worse |

### Why `mu` was fixed another way
- **The drain did not cause the false melts.** In every trial with both alarms on, each melt came from the fast alarm, which does not use `mu`. With the suggested update alone, all lifecycle counts were the same as in lst-a001.
- **Following the 64-tick window hides faults.** The baseline rises along with the fault. When 4 of 16 answers changed, the slow alarm on its own caught 200 of 200 before, and 29 of 200 with the suggested update.
- **The slow alarm was barely working.** Its limits meant it only reacted to error rates above about 26%.

Now `mu` learns from right and wrong answers alike, but only on ticks that start with an empty slow sum. The alarm reacts when errors run at roughly twice the normal rate.

## lst-a001 against lst-a002, same streams
200 streams that neither version had been run on before (`oracles/compare_a001.py`):

| | a001 | a002 |
|---|---|---|
| notices 1 of 16 answers changing, within 512 ticks (of 100) | 26 | **72** |
| notices 2 of 16 changing | 82 | **100** |
| melts with no change (of 100) | 4 | 5 |
| ends up with the right rule after a one-answer change (of 200) | 40 | **97** |
| lifecycle score, 5% noise | 95.82% | 95.93% |
| streams meeting every G5 condition, 5% noise (of 200) | 173 | 169 |
| melts of a crystal that was still right, 5% noise | 22 | 30 |
| streams where A woke, 10% noise (of 200) | 165 | **182** |
| streams meeting every G5 condition, 10% noise | 116 | 121 |
| melts of a crystal that was still right, 10% noise | **185** | 245 |

**The lifecycle score barely moves**, and the two-label counter with no phases still gets 95.60%. The gains are in small rule changes, late returns, and history the address does not hold.

The envelope can now answer from input older than the address. When the label is the input *d* ticks ago, with 5% wrong labels, the rule alone gets 49.8%, which is chance:

| d | 3 | 4 | 5 | 6 | 8 |
|---|---|---|---|---|---|
| cell is right | 85.0% | 83.8% | 75.5% | 71.5% | 63.1% |

## Known limits
- **Half of all one-answer changes are still not learned.** The change is noticed, but the old rule is 15/16 right, so the shelter wakes it again.
- **More sensitive also means more false alarms**, mostly at 10% noise. Most are undone when the same rule wakes again.
- `mu` learns slowly. At 10% noise it goes from 16 to about 21 after 1,000 ticks and 25 after 4,000. The true value is 25.6.
- The envelope's readout is linear and sees only address bit 0. It can recall an old input but not combine two of them. It never freezes into a crystal, and it never answered in the 200 lifecycle streams, where the address already holds everything needed.
- The slowest lanes forget slowly in `CRYSTAL`. From opposite starts, the gap after 640 ticks is 133, against 16 in lst-a001.
- A liquid tick costs about 43 ns, up from 33 ns. A crystal tick is unchanged at about 30 ns.
- The other limits of lst-a001 still hold.

## Checks
Every lst-a001 gate still passes, and `A002-REPAIRS` covers the new behaviour. Settings were chosen on streams 1 to 200, and the results use streams 2001 to 2200, 3001 to 3200 and 4001 to 4012. Each repair has a test that fails when the repair is taken out. `trials/` holds the scripts behind the choices above.

`.\build-lst.ps1` runs everything in under a minute and writes `LST-A002-RECEIPT.json` and `LST-A002-MANIFEST.sha256`.

Status: proposed, HOLD. AI-only review: the tile, its tests and the oracle were written by the same AI.
