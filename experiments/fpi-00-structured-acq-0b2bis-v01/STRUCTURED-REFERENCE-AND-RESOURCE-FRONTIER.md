# FPI-00 Stage 0B.2B-I-S — Structured Reference and Resource Frontier (`Gate 08`)

Executed in [run_0b2bis_gate05_08.py](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/scripts/run_0b2bis_gate05_08.py) across all `135` `DEV_TRAIN` rules × `16` union-disjoint queries (`2,160` queries/cell) under matched conditions.

## 1. Benchmark Table Across All 10 Reference & Comparator Instruments

| Comparator | State Bytes | `B0` Acc (`CLL`) | `B1` Acc (`CLL`) | `B2` Acc (`CLL`) | `B3_r4` Acc (`CLL`) | CPU / `135` eps |
|---|---:|---|---|---|---|---:|
| `1. Exact Hypothesis Bank (243)` | `243` bits (`31 B`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | **`0.5398`** (`0.7736`) | `0.031–0.047s` |
| `2. Retained-Constraint R0 (GF3)` | `~40 B` | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | **`0.5398`** (`0.7736`) | `0.047–0.078s` |
| `3. Incremental GF3 Elim (R4)` | `<= 30 B` | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | **`0.5398`** (`0.7736`) | `0.031–0.078s` |
| `4. Canonical Coeff Recovery (R1)` | `5 B` | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000*` (`0.0000`) | `0.3403` (`1.0986`) | `0.016–0.078s` |
| `5. R3 Fast-Weight Canon Decoder` | `1,024 B` | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `0.3403` (`1.0986`) | `0.3403` (`1.0986`) | `0.016–0.578s` |
| `6. R2 Rank-1 Constructive Readout` | `1,024 B` | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000*` (`0.0000`) | `0.3403` (`1.0986`) | `0.016–0.078s` |
| `7. Direct GF3 Dot (known omega)` | `5 B` (`9` int ops/q) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `0.0156s` |
| `8. Modular Char Complex128` | `5 B` (`80 B` roots) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `0.047–0.063s` |
| `9. Modular Char Real-2D (39 flops)` | `5 B` (`80 B` vecs) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `1.0000` (`0.0000`) | `0.0625s` |
| `10. Misspecified Real-Linear OLS` | `40 B` | **`0.4657`** (`2.4698`) | **`0.3426`** (`3.0344`) | **`0.3708`** (`2.9049`) | **`0.3662`** (`2.9261`) | `0.031–0.047s` |

*\*Note: `R1` and `R2` achieve `1.0000` on `B2` only when paired with explicit `GF(3)` elimination rather than canonical coordinate subtraction. Comparators `7–9` measure pure query execution given exact coefficients `(w, b)`.*

## 2. Scientific Economics Conclusion

- **Ordinary finite-field elimination (`R4`)** requires only `<= 30 B` state and `0.03–0.08 s` per `135` episodes while handling arbitrary basis rank (`B0..B3`) with Bayes-optimal uncertainty (`0.5398` on `B3_r4`).
- **Character multiplication (`Complex128` / `Real2D`)** is computationally heavier (`39` real flops vs `9` integer scalar ops for `(w . x + b) mod 3`), confirming Gate 03's lock: **character arithmetic is valuable because it provides a continuous differentiable real/2D rotational interface (compatible with `chi(q)` probabilistic beliefs), not because it is cheaper than integer arithmetic.**
- **Continuous non-modular real regression fails:** Treating discrete modular ternary outputs as real scalars collapses accuracy to `0.343–0.466` with high miscalibration (`NLL 2.47–3.03`).
