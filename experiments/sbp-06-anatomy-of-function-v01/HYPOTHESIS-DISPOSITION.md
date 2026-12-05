# Hypothesis Disposition (`SBP-06`)

| ID | Hypothesis | Result & Evidence | Disposition |
|---|---|---|---|
| `C3-01` | Functional compression reduces state relative to general reconstruction when scoped | `F1` (`9 B` vs `49 B`, `+81.6%`), `B1 k=2` (`528 B` vs `4,096 B`, `+87.1%`), `H2` (`36 B` vs `288 B`, `+87.5%`); reverses at `F5` (`0%`) & `k=16` (`-25%`) | **CONDITIONALLY SUPPORTED (Scoped Rank / Alphabet)** |
| `C3-02` | Passive twins diverge under intervention/authority operations | `A1` (`2 -> 4` classes under `COND_FLIP_X_IF_A`), `A2` (`18 -> 31` classes under full authority ops) | **SUPPORTED (Exact Dual Proofs)** |
| `C3-03` | Static summary can fail dynamic update closure | `A3`: `3` static sum classes suffer `0.25` shift closure error; `4` classes (`+1` boundary bit) restore `0` error | **SUPPORTED (Exact Proof)** |
| `C3-04` | Expanding exact capability over fixed reachable universe cannot reduce behavioral classes | `A5`: `1 <= 2 == 2 <= 4 <= 8 <= 16`; practical byte reduction falls (`+89.8% -> 0.00%`) as operations expand | **VERIFIED MATHEMATICALLY (`Reference Proposition`)** |
| `C3-05` | Direct functional snapshot outperforms reconstruction compression under narrow contract | `B1 k=2` achieves `0.0000` prot error at `528 B` (`87.1%` savings) where `B2 SVD` gets `1.0000` err; reverses outside/rotated queries (`B5 int8` wins) | **CONDITIONALLY SUPPORTED (In-Span Exact / Out-of-Span Fragile)** |
| `C3-06` | Absent distinctions cannot be recovered without additional evidence | `A4` (`0.4921`) & `Stage C R3` (`0.5038`) match `~0.50` ceiling while public positive control & oracle reach `1.0000` | **SUPPORTED (Sharp Boundary Verified)** |
