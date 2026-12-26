# QST-A001 and QST-V2

An integer-only library in Odin that follows a hidden symbol through a noisy stream. Sixteen lanes hold Gaussian integers;
observations turn phases, a Walsh–Hadamard transform makes them interfere, and Cryostasis freezes the answer until enough
observations disagree with it. **This is ordinary exact arithmetic on a normal processor.** It uses the mathematics of
quantum states and claims no quantum hardware, advantage or speed-up. Status: proposed / HOLD, reviewed by AI only.

## Use

```odin
import qst "../src"

s := qst.state_uniform()
chain: qst.Qst_Chain
r := qst.qst_parity_cryo_step(&s, &chain, qst.PARITY_DEFAULT, observed_signs) // r.result_u64 is the key
r  = qst.qst_grover_cryo_step(&s, &chain, qst.GROVER_DEFAULT, 1 << observed_lane)
```

Every public step returns a sealed 64-byte receipt; nothing allocates. A refused step says so in `status` and leaves the
amplitudes as they were.

```powershell
powershell -ExecutionPolicy Bypass -File build-qst.ps1
```

runs everything and seals the package. The program alone: `qst.exe DIR` (gates and JSON), `--timing`, `--byte-flip` (ends
with 4), `--tamper-sweep`. Output goes to `C:\orraea-odin-target\qst`.

| Folder | Content |
|---|---|
| `src` | states and receipts, transforms, Born measurement, Cryostasis, the reservoir comparator, tournaments |
| `v2` | the second version: evidence for parities of 16, 64 or 256 signs, two strikes for single targets, the endless ring |
| `cold` | the snapshot: loading repeats the whole run and compares it byte for byte |
| `oracles`, `trials`, `tests`, `fixtures` | independent Python checker, deliberate faults and tuning, unit tests, the Pass II script |

## What QST-A001 does

All Pass II figures come out again, from the same random streams (CPython's generator is rebuilt in `src/mt19937.odin`).
100 episodes of 200 ticks, four regimes, share of right answers:

| Wrong | one-hot: QST | one-hot: reservoir | one-hot: no Cryostasis | parity: QST | parity: unsigned reservoir | parity: decode every tick |
|---|---|---|---|---|---|---|
| 0 % | 95.50 | **97.00** | 81.79 | 95.50 | 0 | **100** |
| 5 % | 95.18 | **96.98** | 30.32 | 95.52 | 0 | **99.55** |
| 10 % | 94.56 | **96.97** | 24.25 | **95.39** | 0 | 95.35 |
| 15 % | 93.98 | **96.79** | 19.74 | **94.90** | 0 | 85.09 |

- **Plain one-hot counting belongs to the reservoir**, at every noise level.
- **Parity needs signs.** The unsigned reservoir gets nothing, but it is a weak opponent. Decoding each tick alone, with
  no Cryostasis, beats QST up to 5 % noise and spends 200 transforms per episode instead of 8 to 14.
- On eight more sets of streams the picture holds. Two bounds of the charter do not carry over exactly: at 15 % noise three
  of the eight sets need 15.2 to 15.4 transforms per episode (bound 15), and one shows a false freeze for `qst_f2` (0 on
  the inherited streams).

## What V2 adds

**1. Parity with exact skipping** (`v2/parity.odin`). Every key collects evidence against the current answer and replaces it
at a threshold that follows the measured noise. If `d` of `K` signs disagree with the answer, no other key's evidence can
grow by more than `4d - K`. When that is enough to wipe out all evidence, the transform is skipped, and the state is
exactly what the transform would have given: no differing tick in any tournament, nor over all 65,536 observations at
twelve evidence levels.

| Wrong | V1, 16 signs | V2, 16 signs | fading sum with signs, 16 | V2, 256 signs | fading sum, 256 |
|---|---|---|---|---|---|
| 0 % | 95.50 (8.0) | **100** (4.0) | 97.00 | **100** (4.0) | 97.00 |
| 10 % | 95.38 (9.0) | **99.49** (8.6) | 97.04 | **100** (4.0) | 97.00 |
| 15 % | 94.93 (14.8) | **98.84** (23.4) | 96.91 | **100** (4.0) | 97.00 |
| 20 % | 89.86 (43.8) | **97.46** (53.7) | 96.69 | **100** (8.0) | 97.00 |
| 25 % | 73.05 (100.8) | 93.92 (99.4) | **94.84** | **100** (96.2) | 97.00 |
| 30 % | 47.92 (151.2) | **86.75** (149.0) | 84.07 | **100** (191.9) | 97.04 |
| 35 % | 26.04 (176.6) | **70.16** (183.7) | 55.85 | **99.78** (199.9) | 97.06 |
| 40 % | 14.42 (183.8) | **35.69** (196.3) | 27.15 | 93.92 (200) | **96.85** |

In brackets: transforms per episode of 200 ticks. The threshold table was set on other seeds (`trials/tune-v2.json`).

**2. Two strikes for single targets** (`v2/one_hot.odin`). A lane seen twice while the answer is absent takes over. That is a
few bit operations per tick, and with 50 ticks per regime it beats the reservoir on its own ground at every noise level
from 0 to 45 % (98.50 against 97.00 at 0 %, 97.26 against 96.65 at 15 %). It also names tied targets exactly and drops the
loser on the tick the tie breaks, where V1 needs two more.

**3. Mixing without a wall** (`v2/ring.odin`). The FEISTEL step on Gaussian integers modulo 2^61 - 1 never grows. A million
steps come back to the exact start, and the norm modulo that prime stays put.

## Where it stops working

- **Growth.** FEISTEL steps roughly double the amplitudes; the integer form refused after 20 and after 31 steps in the two
  runs here. Without a fresh start a Grover run in 64-bit numbers refuses at its tenth tick; the pure unitary comparator
  and the stall without a fresh start therefore run in 1,024-bit integers (`src/wide.odin`).
- **The ring has no sizes.** Residues cannot be compared, so there is no Born measurement and no largest lane.
- **The Pass II reservoir never freezes** on the inherited streams: its small remainders keep the winner below 75 %. Its
  score is that of a plain fading sum.
- **Transform counts are not time.** At 16 signs a transform takes about as long as checking the frozen answer, so skipping
  saves nothing there; at 256 signs it saves a factor of about 10. The Grover diffusion needs no transform at all
  (`mean_diffusion`, same states).
- **The Grover step is made for 16 lanes and one target.** The restart after four ticks fits that size only.
- **V2 is not best everywhere.** With 200 ticks per regime the reservoir leads two strikes by up to 0.7 points between 5 and
  35 % noise. Simply repeating the last observation is better up to 10 % noise with 10 ticks per regime, and at 0 % with
  50. In parity the fading sum leads at 16
  signs from 25 % noise with 20 ticks per regime (by up to 15 points), at 25 % with 50 and by up to 0.4 points between 15
  and 25 % with 200; at 64 signs at 35 %; at 256 signs from 40 %.
- **V2 is a classical change detector** (cumulative evidence with a threshold) and is not claimed to be new or optimal.
- **Odd projection growth** (5 to 341) had no definition in the charter. Here: transform and keep three lanes, repeated;
  that gives 1, 3, 5, 11, 21, 43, 85, 171, 341.
- **Snapshots carry no key.** They catch damage and patches, also with a recomputed digest, but not someone who writes a
  different, consistent run.
- **The independent checker** recomputes 419 of the 427 recorded facts. It leaves out the allocation run and seven of the
  ten noise levels at 256 signs.
