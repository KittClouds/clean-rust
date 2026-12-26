# qst-v3-a001

The third version of the signal tracker in `qst`: which hidden key is behind a set of noisy signs, or which of sixteen
lanes is the target, while the answer keeps changing. It repairs what `nemesis` found wrong with QST-V2.

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core`. `qst` itself is unchanged.

## What is new

Like V2, every guess collects evidence against the current answer, never below zero, and the answer changes when one
collects enough. V3 differs in four ways:

1. **The sign is kept.** V2 takes the size of each correlation. V3 treats a key and the same key with all signs turned as
   two guesses, so a sign that stays put counts for it, and turned signals still work (`Sign.EITHER`). If the signal never
   arrives turned, say so (`Sign.KNOWN`) and it does a little better still.
2. **A change does not wipe the evidence.** Every guess keeps its distance to the new answer. That makes evidence a counter
   with a floor and a ceiling, the shape of all three champions of `nemesis`.
3. **The threshold follows the odds**: a logarithm of the share of wrong signs, from a table.
4. **Single targets** follow the same rule instead of "two strikes". How much one sighting counts depends on the share of
   misses.

V2's best trick stays: if the current answer explains a tick well enough, no transform is needed, and the state comes out
exactly the same. V3 transforms about as often as V2, on 44 to 50 % of the ticks over all noise levels.

## Results

Right answers in percent, average over ten noise levels from 0 to 45 %, on streams no constant was chosen on.

| Signs | Ticks between changes | V2 | **V3** | V2 with sign | **V3, sign known** | Clipped counter |
|---|---|---|---|---|---|---|
| 16 | 20 | 70.34 | **78.77** | 73.99 | **79.55** | 77.23 |
| 16 | 50 | 79.18 | **88.33** | 85.58 | **89.56** | 87.23 |
| 16 | 200 | 86.29 | **95.77** | 95.76 | **96.81** | 92.83 |
| 64 | 20 | 85.14 | **90.31** | 89.30 | **90.94** | |
| 64 | 50 | 88.51 | **95.45** | 93.67 | **95.96** | |
| 64 | 200 | 91.17 | **98.28** | 96.44 | **98.72** | |
| 256 | 20 | 93.15 | **96.67** | 95.27 | **97.10** | |
| 256 | 50 | 94.23 | **97.98** | 96.27 | **98.36** | |
| 256 | 200 | 94.95 | **98.61** | 96.94 | **98.97** | |

With keys that arrive turned half of the time, V3 (`EITHER`) scores the same as above within 0.6 points.

| Single targets, ticks between changes | V2 (two strikes) | Clipped counter | **V3** |
|---|---|---|---|
| 10 | **82.35** | 81.95 | 82.33 |
| 20 | 90.45 | 90.51 | **90.88** |
| 50 | 95.22 | 95.69 | **96.01** |
| 200 | 97.58 | 98.33 | **98.53** |

**Against `nemesis`** (50 ticks, all noise levels). On its search streams V3 scores more than the best of all programs of up
to four steps, and on its final streams more than the champions. For the first game V3 uses the sign that those programs
were not shown.

| Game | Best program, search | **V3** | Champion, final | **V3** |
|---|---|---|---|---|
| signs, size only | 50,786 | **56,619** | 202,365 | **226,600** |
| signs kept | 55,717 | **57,226** | 222,365 | **229,047** |
| single targets | 61,292 | **61,454** | 245,062 | **245,645** |

## Limits

- **Single targets with only 10 ticks each**: no gain over V2, and at one noise level V2 is clearly better.
- **The clipped counter still wins some single cells** with 16 signs, though never the average over all noise levels: three
  of ten noise levels at 20 ticks, two at 50, two at 200 (more than three standard errors, sign known).
- **The margin on single targets is small.** Little more is to be had there.
- **A decoder that is told the noise and the rate of change** did about 1 to 4 points better with 16 signs, on other streams
  (`trials/headroom.odin`, floating point, not part of the gates).
- State grows: evidence for 2K guesses instead of K.
- The threshold assumes independent wrong signs. Bursts were not tried.

## A mistake on the way

The first V3 averaged the noise over 64 ticks. It won every steady test and lost to V2 with 64 and 256 signs when noise
jumped in the middle of an episode (18,303 against 19,157 for 5 to 35 %). The window is now 24 ticks for 16 signs and 8
above, chosen on separate streams (`trials/tune_window.odin`), and the gates moved to new seeds. The tests with changing
noise are part of gate 4 and 5.

## Use

```odin
s: qst_v3.Parity(64, 1)
key, transforms := qst_v3.parity_step(&s, .EITHER, [1]u64{signs}) // a one is a negative sign

h: qst_v3.One_Hot
lane := qst_v3.one_hot_step(&h, seen)
```

`Tracker` and `step` do the same for 16 signs or lanes with a sealed 64-byte receipt per tick. `cold` stores the receipts;
loading runs the tracker again from its inputs. There is no key: this catches damage, not somebody who runs other inputs.

## Checks

`build-qst-v3.ps1` runs everything and seals the receipt and the manifest.

- 8 gates. The rivals are held to the sealed receipts of `qst` (80 scores) and `nemesis` first. "Better" means more than
  three standard errors over paired episodes.
- Skipping transforms: all 65,536 observations at 41 evidence levels, and every tick of every tournament.
- `oracles/verify_qst_v3.py` plays the rules again in Python, one guess at a time, without skipping: all of 16 signs and
  single targets, part of 64 and 256 signs. It also works out both tables again from their formulas.
- `trials/mutants.py` breaks one line at a time, 49 of them, and expects a check to notice.
