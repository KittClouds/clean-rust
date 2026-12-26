# xbar-law-a001

An Odin library that wires small integer laws into larger ones and refuses the wirings it can show to be bad. Whatever
the chosen composition does not explain stays in a residual, so `composition + residual == observations` always holds.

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

## Build and check

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\xbar_law\build-xbar-law.ps1"
```

The program: `xbar-law.exe OUT_DIR [--timing | --byte-flip | --tamper-sweep]`. Results are in
`XBAR-LAW-A001-RECEIPT.json` and `receipts/`.

## Results

All gates XB-G0 to XB-G7 pass. The checker, a second implementation in Python by the same author, recomputes 335 values and
583 receipt fields without a mismatch. The observations are those of the owner's Pass II crucible, and its noise-free
figures come out the same: order defect 2635, nearest other order 979, circle coverage 35 and then 11.

| Noise on 128 observations | Chain found, 10 gate draws | Modulation found, 10 gate draws | Chain, 100 more | Chain taken for the sum `F + G`, 100 more | Modulation, 100 more |
| --- | --- | --- | --- | --- | --- |
| `TINY` ±1 | 10 | 10 | 100 | 0 | 100 |
| `RARE` ±50 on 10 % | 9 | 10 | 96 | 0 | 100 |
| `BURST` ±25 in 4 of 16 contexts | 10 | 10 | 94 | 1 | 99 |
| `OFTEN` ±50 on 30 % | 4 | 7 | 31 | 0 | 58 |
| `GROWS` 0 to ±8 | 0 | 10 | 4 | 96 | 100 |
| `BELL` deviation 3.5 | 0 | 10 | 6 | 73 | 100 |
| `WIDE` ±8 | 0 | 8 | 0 | 26 | 94 |
| `ONE_SIDE` +50 on 20 % | 6 | 9 | 64 | 32 | 93 |

Noise alone was never taken for a composition: 0 of 80 gate draws, 0 of 800 more, and 0 of 12,000 draws with fresh
observations and fresh random banks. That is a measured rate, not a proof.

The noise is generated here from the descriptions in `act-law-a004` and the crucible's table. The crucible's own generator
was not available, so the noisy counts are not a rerun of it.

Timing on a quiet host (10 % and 12 % load), middle and 95th percentile of 101 batches, from `receipts/timing.json`:

| Call | p50 | p95 |
| --- | --- | --- |
| `DRC_CHAIN3` | 37 ns | 65 ns |
| `COMMUTATOR_2` | 2.8 µs | 4.7 µs |
| `BUILD_POOL_6x128` | 25 µs | 41 µs |
| `COMPILE_FROM_POOL` | 137 µs | 213 µs |
| `CERTIFY_SUB_2D` | 20 µs | 31 µs |
| `SHAPE_A004` | 12 µs | 21 µs |

## Limits

- **A chain can hide behind a sum.** The gate chain and `F + G` are never more than 4 apart where the chain speaks. With `GROWS`, `BELL` or
  `WIDE` noise the compiler keeps the cheaper sum, or nothing.
- **The exact answer can lose to a cheaper wrong one without any noise.** Replacing something already let in needs at
  least six differing observations in half B. Among 9,000 noise-free random targets this left 394 with a residual, all
  394 for this reason: 12 % of modulations, 6 % of switches and of three-stage chains.
- **An exact fit can be wrong elsewhere.** In 18 of 8,606 exact fits the composition differs from the target on inputs
  that were not observed.
- **The shape test misses most laws.** It needs the equivalent of eight equally affected values, so it sees a line over all of `x0` but not the
  parity law, the gate chain or the gate modulation. It only sets a receipt flag. "No shape" does not mean "no law".
- **Two laws that nearly cancel are never offered as a sum**, even when the sum is true. The gate file records one such
  case, `(3x + 2) + (-3x - 1)`, where the compiler abstains.
- **A certificate for a cheap law covers the observations only.** An unobserved input inside the band or circle may still
  differ; a test shows one.
- **Dead-wire refusal finds stages that can only give 0.** It does not notice a stage that ignores its input, such as a
  parity law with slope 0. Such a chain costs more than the single law and equals it, so it is not chosen.
- The snapshot has no key. It shows damage, not forgery by someone who rewrites the whole chain and the digest.
