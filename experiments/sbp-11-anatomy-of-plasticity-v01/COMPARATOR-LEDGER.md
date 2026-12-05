# COMPARATOR LEDGER — `sbp-11-anatomy-of-plasticity-v01`

| Domain / Cell | Target Learner | Baseline Comparator | Target Score | Baseline Score | Paired Diff (`df=4 Fam 95% CI`) | Resource Note | Verdict |
|---|---|---|---:|---:|---|---|---|
| `E2_primary_acq` (`GF2 d=6`) | `incremental_gf2_p` | `frozen_p_with_context` | `BA=1.0000` | `BA=0.5000` | `+0.5000` (`[0.5000, 0.5000]`) | `1120 B` vs `1632 B` peak | **`Gate B=True`** |
| `E2_primary_acq` (`GF2 d=6`) | `incremental_gf2_p` | `fixed_hypothesis_bank` | `BA=1.0000` | `BA=1.0000` | `+0.0000` (`[0.0000, 0.0000]`) | `1120 B` vs `3696 B` (`3.3x` smaller) | Exact solver tie (`Gate D=False` valid ceiling) |
| `E2_primary_acq` (`GF2 d=6`) | `incremental_gf2_p` | `simple_mistake_flip` | `BA=1.0000` | `BA=0.7571` | `+0.2429` (`[-0.0344, 0.5202]`) | `F2` weight-1 basis enables bit flip | `Gate D_ord=False` (`F` structure-dependent) |
| `E2_primary_acq` (`GF2 d=6`) | `incremental_gf2_p` | `normalized_lms` | `BA=1.0000` | `BA=0.4837` | `+0.5163` (`[0.4822, 0.5504]`) | Parity linearly non-separable over R | **`Gate D_lms=True`** |
| `C1 d8_K16_clean` (`LinReg`) | `rls_ridge` | `normalized_lms` | `MSE=0.0000` | `MSE=0.1149` | Preconditioned covariance solve vs anisotropic step | `1216 B` vs `640 B` | **`C5: RLS True, LMS False`** |
| `E6_2_lookup_repeat` | `exact_lookup` | `incremental_gf2_p` | `BA=1.0000` | `BA=1.0000` | Equal ceiling on repeated observed inputs | Lookup sufficient without transform synthesis | Tie on seen inputs |
