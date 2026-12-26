# PANTHEON-LACEY-a009 · HEREDITAS

**Namespace:** `pantheon-lacey-hereditas-a009` · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
**Status:** `partial` (`13 PASS / 2 PARTIAL [F,M] / 0 MISS` + `P: NOT_ADMITTED_CPU_AUTHORITATIVE`)

## Summary
- **Donors & Custody:** `23/23` live frozen Odin donors verified (zero bright-eye deps), `172/172` locked files unchanged (`0` modified), `float=do=src_div=0`, `1/1` Odin unit test (`606.2 µs`), exact Python integer-only verification **`0` errors** (`Cyclic_C8`, `Affine_XOR` 6-bit, `GF2_Basis_6x6`, `OCTAVA` $R^{16}=I$, stabilizers, XOR residuals), `det=true`, `ckpt=true`, Cold-H `CBWA_ABI_V2_5` byte-exact Odin↔Python.
- **HEPHAESTUS (`P`):** Read-only admission audit complete — **`NOT_ADMITTED_FOR_HEREDITAS_REACTION_CPU_AUTHORITATIVE`** (zero HEPHAESTUS modifications; CPU-native Odin ran all `H01..H11`).
- **Key Findings & Honest Negatives:**
  - `C05_Shared_Acq_Corr` (`4,578`, `writes=1,148`) beat `C03_Indep_Per_Env` (`4,688`, `writes=1,727`, **`-33.5%`** persistent writes).
  - `H06 MUTATIO`: `Direct_Shared_Mut` corrupted unrelated descendants (`collat_forget>0`), while `COW_Versioned` kept `collat_forget=0`.
  - `H10 GRAND CRUCIBLE`: `4,194,304` cands (`1,048,576` = `25%` exploratory), `67,108,864` real eps (`3.67 s`), `1,048,576` confirm/arm, `262,144` sealed terminal/arm. **Sealed terminal:** `HEREDITAS_COW_RES` (`2,093,253`, `fa=55,401`, `writes=281,321`) beat `ENZYME_A003` (`2,094,118`, `fa=74,320`, `writes=333,932`).
  - `H11 ÆTERNUM` (`256×1M..4×10B` real ticks, `361.5 s`): naive single-bit-triggered shift jumps hurt `HEREDITAS_COW_RES` at `10B×4` (**`9.42B`** vs `ENZYME_A003 6.56B` vs `Local_T2 5.62B`), while saving `9.4%` writes vs `ENZYME_A003`. **`ENZYME_A003` retained as lifetime incumbent** pending full-donor review.
  - Verdicts `F=PARTIAL` (`C06 4,437 < C07 4,578` under 3/64 noise) and `M=PARTIAL` (`unseen_comp=75.0%`).

## Paths
- Source: [attempts/lacey-a009/](file:///C:/code%20land/clean-rust/Orraea-Odin/pantheon/attempts/lacey-a009/)
- Outputs (all 28 named deliverables): [runs/lacey-a009/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a009/)
- Results: [RESULTS.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a009/RESULTS.md) · [NEGATIVE-RESULTS.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a009/NEGATIVE-RESULTS.md) · [COUNTEREXAMPLES.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a009/COUNTEREXAMPLES.md)
