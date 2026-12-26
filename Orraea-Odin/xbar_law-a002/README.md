# xbar-law-a002

An Odin library that wires small integer laws into larger ones and refuses the wirings it can show to be bad. Whatever
the chosen composition does not explain stays in a residual, so `composition + residual == observations` always holds.

Successor of `xbar-law-a001`, which stays as it was. One rule changed: when a dearer composition may replace a cheaper one.

Status: `proposed` / `HOLD`. Reviewed only by the AI that wrote it. Whole numbers only, no division in `src/`, no heap use
in the library, Odin standard library only.

## What it does

A law is eight bytes: a line on a half-space, a constant on an interval, a line on a context parity, or a shifted product
`x0*x1`. Given a bank of up to 8 laws and up to 256 observations, the compiler looks for the cheapest of:

| Composition | Cost | Meaning |
| --- | --- | --- |
| `COMP_ABSTAIN` | 0 | nothing is let in; everything stays in the residual |
| `COMP_SINGLE` | 1 | one law |
| `COMP_ADD` | 3 | `F + G` |
| `COMP_CHAIN2` | 4 | `G(F(x))` |
| `COMP_MODULATE` | 4 | `G` where `F` is not zero, else 0 |
| `COMP_SWITCH` | 5 | `F` on one side of a boundary, `G` on the other |
| `COMP_CHAIN3` | 6 | `H(G(F(x)))` |

`COMP_LOCAL_SUB` (cost 2) is separate: `certify_localized_sub_2d` finds a band or circle where a cheap law may replace a
dear one.

```odin
pool := new(xl.Shared_Pool)
ok := xl.build_shared_pool(pool, laws, boundaries, xs0, xs1, ctxs, {-8, 8}, {-8, 8}) // once per bank
c := xl.compile_from_pool(pool, y, idx_A, idx_B, 6, 0, resid)                      // once per consumer
```

- `idx_A` chooses among compositions of one price. `idx_B` only decides whether the chosen one is let in, except that it
  parts compositions which `idx_A` cannot tell apart. Keep the two halves disjoint.
- In a pipeline the wire replaces the variable the next law reads. The product law takes it as `x0`.
- Static checks use only the laws and the declared input ranges. The pool refuses observations outside those ranges.

## What changed

In a001 a dearer composition had to beat the cheaper one at six or more observations of half B. A true answer that differs
from a cheaper one in few places could therefore never win. Now it also gets in when both hold:

- over both halves it saves at least what six average observations leave under the cheaper one;
- it leaves no more on half B than the cheaper one does.

And the search stops early only when both halves are within the tolerance, not half B alone (`tol_l1` applies to each half).

What is let in *first* is decided as before, so noise alone is refused in exactly the same cases. Without noise there is now
a guarantee: if the true composition is on offer and speaks on ten or more observations of half B, nothing is left over.
It saves everything, so it always passes.

## Build and check

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\xbar_law-a002\build-xbar-law.ps1"
```

The program: `xbar-law.exe OUT_DIR [--timing | --byte-flip | --tamper-sweep]`. Results are in
`XBAR-LAW-A002-RECEIPT.json` and `receipts/`.

## Results

All gates XB-G0 to XB-G7 pass, on the observations and noise draws of a001. The checker, a second implementation in Python by
the same author, recomputes 335 values and 583 receipt fields without a mismatch. The noise-free figures of the owner's Pass II
crucible still come out the same: order defect 2635, nearest other order 979, circle coverage 35 and then 11.

**The repair.** The same 9,000 noise-free random targets that left a001 with 394 residuals leave none.

**The gate chain**, found in 100 draws (and in the 10 gate draws):

| Noise on 128 observations | a001 | a002 | Modulation, both |
| --- | --- | --- | --- |
| `TINY` ±1 | 100 (10) | 100 (10) | 100 (10) |
| `RARE` ±50 on 10 % | 96 (9) | 96 (10) | 100 (10) |
| `BURST` ±25 in 4 of 16 contexts | 94 (10) | 100 (10) | 99 (10) |
| `OFTEN` ±50 on 30 % | 31 (4) | 44 (5) | 58 (7) |
| `GROWS` 0 to ±8 | 4 (0) | 98 (10) | 100 (10) |
| `BELL` deviation 3.5 | 6 (0) | 99 (10) | 100 (10) |
| `WIDE` ±8 | 0 (0) | 75 (8) | 94 (8) |
| `ONE_SIDE` +50 on 20 % | 64 (6) | 98 (10) | 93 (9) |

Noise alone was never taken for a composition: 0 of 80, 0 of 800, and 0 of 12,000 with fresh observations and banks. That
is a measured rate, not a proof.

**Both versions on the same fresh draws** (`trials/versus.odin`, `receipts/versus.txt`). Every draw has new observations, a new
bank of six random laws and a new target. "Right" means equal to the noise-free target on all 4,624 possible inputs. The pass
marks are at the top of the file and were written before these seeds were drawn.

| | Cases | a001 right | a002 right | Repaired | Spoiled |
| --- | --- | --- | --- | --- | --- |
| No noise | 9,600 | 9,167 | 9,567 | 400 | 0 |
| Eight kinds of noise | 76,800 | 54,722 | 64,025 | 9,317 | 14 |

Answers dearer than the truth became fewer under noise: 256 before, 156 now. a002 gives no answer in 10,941 noisy cases.

**With a stranger in the target**, a law the bank does not hold, no answer can be fully right. In 86,400 such draws the versions differed
9,005 times:

| | a002 nearer the truth | a002 farther |
| --- | --- | --- |
| No noise | 1,110 | 61 |
| Eight kinds of noise | 7,130 | 518 |

**Other sizes**, tried after the rule was fixed (`receipts/sizes.txt`), right answers under noise: 32 observations 1,046 to 1,142 of 19,200;
64 observations 6,740 to 7,985 of 19,200; 256 observations 12,411 to 13,699 of 14,400. At most 4 were spoiled at any size.

The noise is generated here from the descriptions in `act-law-a004` and the crucible's table. The crucible's own generator
was not available, so the noisy counts are not a rerun of it. Timing is in `receipts/timing.json`, which
also says whether the host was quiet. Compiling one consumer took 232 µs
(middle value) in the sealed quiet run. An earlier quiet run gave 143 µs; calls that did not change were slower by as much, so
the machine was slower, not the code. Run in turn with a001 on the same busy machine: a001 230 and 235 µs, a002 235 and 236 µs.

## Limits

- **Few observations, few answers.** With 32 observations it abstains in 93 % of noisy cases, and in over half of the noise-free
  ones. The check for the first composition causes this, not the changed rule.
- **Frequent wild values stay hard.** Under `OFTEN` the gate chain is found in 44 of 100 draws, and `WIDE` still takes it for the
  sum `F + G` in 24 of 100.
- **The new rule can overreach.** It spoiled 14 of 76,800 noisy cases that a001 had right. The threshold of six was chosen on
  exploration draws; four repaired slightly more and spoiled about twice as many.
- **An exact fit can be wrong elsewhere.** In 27 of 9,000 exact noise-free fits the composition differs from the target on inputs that
  were not observed. The observations cannot tell the two apart.
- **The shape test misses most laws.** It needs the equivalent of eight equally affected values, so it sees a line over all of
  `x0` but not the parity law, the gate chain or the gate modulation. It only sets a receipt flag. "No shape" does not mean "no law".
- **Two laws that nearly cancel are never offered as a sum**, even when the sum is true. The gate file records one such
  case, `(3x + 2) + (-3x - 1)`, where the compiler abstains.
- **A certificate for a cheap law covers the observations only.** An unobserved input inside the band or circle may still
  differ; a test shows one.
- **Dead-wire refusal finds stages that can only give 0.** It does not notice a stage that ignores its input, such as a
  parity law with slope 0. Such a chain costs more than the single law and equals it, so it is not chosen.
- The snapshot has no key. It shows damage, not forgery by someone who rewrites the whole chain and the digest. Its format is
  that of a001, but the receipt chain starts from another seed, so files of the two versions do not pass for each other.
