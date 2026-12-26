# nemesis-a001

A tile that attacks other tiles. Given a target and its game, it tries **every** program of up to four steps in a small
8-bit language, about 40 million of them, and reports the best one or the fact that none reaches the target.

First target: `qst`, the integer signal tracker, and its second version (QST-V2).

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core`.

## The language

Sixteen lanes play side by side. Each keeps one signed 8-bit register `r`, starting at zero. On each tick a program
computes the new `r` from the old one and the lane's input `x`; the lane with the largest `r` alone is the answer, and a
tie counts as wrong. Steps: saturating `+` and `-`, `xor`, `min`, `max`, arithmetic shift right by 1 to 4. Operands: `r`, `x`,
0, 1, 2, 4, 8, 16, 32, 64 and earlier results.

Eight bits make the search exact. A program is a function with at most 4,352 possible inputs, so two programs are compared
on all of them. Programs are then merged again if their reachable states move in the same order, because the answer depends
on order only.

| Game | Programs walked | Different functions | Different machines |
|---|---|---|---|
| signs, size only (`PARITY`) | 39,840,986 | 7,572,221 | 1,631,929 |
| signs kept (`SIGNED`) | 43,267,437 | 9,327,291 | 2,937,180 |
| single targets (`ONE_HOT`) | 39,366,106 | 6,583,337 | 731,081 |

## How a fight is judged

1. All machines meet the **search** streams. A program is dropped only when it can no longer reach the best 64.
2. Those 64 meet the **choice** streams; the best becomes the champion.
3. The champion meets the **final** streams, which nothing was chosen on.

- `UNDEFEATED`: no program reaches the target's score on the search streams.
- `DEFEATED`: the champion also wins the final by more than three standard errors, episode by episode.
- `NOT_CONFIRMED`: the search found one, the final did not bear it out.

## Results

**Control.** At 30 % noise QST's own README says that V2 beats its fading sum with 50 ticks between changes. That sum
runs in 32 bits and fades by a quarter. Nemesis, told nothing, found the 3-step fading sum `r + x - (r >> 3)`, which fades
by an eighth and beats V2 there. **Pure noise** as a second control: a program looked better on the search streams and the
final rejected it.

Right answers in percent on the final streams, 50 ticks between changes. "All" is one program for ten noise levels from 0
to 45 %, which is the fair fight, since V2 also has to handle all of them without being told.

| Game | Noise | Verdict | Champion | Target | Program |
|---|---|---|---|---|---|
| signs, size only | all | UNDEFEATED | 79.05 | **79.28** | `x + max(x, min(16, r - 2))` |
| | 10 % | DEFEATED | **99.73** | 99.44 | `x - ((32 - (r ^ 8)) >> 3)` |
| | 20 % | UNDEFEATED | 97.09 | **97.42** | `min(r, 16) + x - (r >> 2)` |
| | 30 %, 3 steps | DEFEATED | **88.56** | 87.50 | `r + x - (r >> 3)` |
| | 35 % | DEFEATED | **76.12** | 71.00 | `x + max(4, min(16, r - 2))` |
| signs kept | all | DEFEATED | **86.86** | 85.40 | `x - min(8, 1 - min(r, 8))` |
| single targets | all | DEFEATED | **95.73** | 95.16 | `max(1, min(16, r + x)) - 2` |
| | 5 % | NOT_CONFIRMED | 98.28 | 98.28 | |
| | 25 % | DEFEATED | **96.23** | 95.79 | `max(1, min(16, r + x)) - 2` |
| | 45 % | DEFEATED | **91.71** | 88.63 | `r - (x ^ ((r >> 3) - x))` |

All three all-round champions are the same idea: a counter with a floor and a ceiling.

**What this says about QST**

- **V2's rule for signs holds**, narrowly, as an all-round rule against programs that see what it sees.
- **V2 throws away the sign of the correlation.** Keeping it, with nothing else changed, lifts V2 from 79.33 to 85.40 %. That is
  most of the gap in the third game, and it is why the target there is V2 with the sign kept (`QST_V2_SIGNED`, written
  here, not part of QST). The gain exists only where a signal never arrives with all signs turned over.
- **The two-strikes rule for single targets loses** to the clipped counter by 0.57 points overall. The counter leads or ties
  at every level; the lead is below 0.1 up to 10 % noise and 1.5 at 45 %.

## Limits

- "Undefeated" covers this language, up to four steps, on these search streams. A longer program or a second register
  may win. It never means best possible.
- Programs get each lane's correlation for free. V2 skips many of the transforms behind it; that saving is real and is not
  scored here.
- The champions were found with 50 ticks between changes. With 200, V2 with the sign kept beats the signed champion
  (96.0 to 93.0 %); with 20 the champion leads (76.9 to 73.7 %). The clipped counter also wins the single-target game at both.
- The signed champion wins on the sum of all levels, through the noisy ones. Up to 30 % noise its target is better.
- The fights at single noise levels favour the programs: each is chosen for that level, the target is not.
- Functions and machines are told apart by 64-bit fingerprints. A collision among ten million has a chance of
  roughly one in 400,000 and could hide a program.
- A snapshot replays every fight but not the search. The number of machines, the best search score and the number of
  rivals rest on its chain, which has no key; a forger can change them. The gates show it.

## Use

```
powershell -File build-nemesis.ps1             everything, about five minutes, then receipt and manifest
nemesis.exe OUT_DIR                            all hunts, about a minute on eight threads
nemesis.exe OUT_DIR --quick                    programs of up to three steps
nemesis.exe OUT_DIR --timing | --byte-flip | --tamper-sweep
```

A new target needs its rule in `src/targets.odin`, a way to draw its streams in `src/arena.odin`, and a gate that holds it to
its own sealed scores, as `gate_2` does for QST.

## Evidence

The copies of the QST rules reproduce 150 scores of its sealed receipt exactly. 600,000 random programs were looked
up and each was covered by the census. `oracles/verify_nemesis.py` draws the streams again and plays every champion and
target lane by lane, and counts the one- and two-step census from scratch for two games. It does not repeat the four-step
search; it tries random programs against its best score. `trials/mutants.py` breaks one line at a time and checks that
something notices.
