# BINDING-NEGATIVE-CONTROLS · `fpi-00-frozen-plastic-interface-v04`

Attribution, leakage, destruction, and negative-control suite across `DEV_B_TUNE` and `DEV_B_CONFIRM`.

| Control | Split | Result | Expected / Gate | Status | Interpretation |
|---|---|---|---|---|---|
| **`NC_06` Query-Only Leakage (`lin`)** | `TUNE` (`n=24`) | `0.3333` `[0.333, 0.333]` | `<= 0.40`, `CI <= 0.45` | **`PASS`** | Zero truth leakage from Query / `NO_OBS` text |
| **`NC_06` Query-Only Leakage (`mlp`)** | `TUNE` (`n=24`) | `0.2917` `[0.208, 0.333]` | `<= 0.40`, `CI <= 0.45` | **`PASS`** | Confirmed unbiased balanced rotations |
| **`NC_06` Query-Only Leakage (`lin`)** | `CONFIRM` (`n=48`) | `0.3542` `[0.333, 0.396]` | `<= 0.40`, `CI <= 0.45` | **`PASS`** | Confirmed on `16/16/16` balanced confirm `NO_OBS` |
| **`NC_06` Query-Only Leakage (`mlp`)** | `CONFIRM` (`n=48`) | `0.3542` `[0.292, 0.417]` | `<= 0.40`, `CI <= 0.45` | **`PASS`** | Both linear & MLP pass `CI_hi <= 0.45` |
| **`NC_06` RISC Value-Head (`NO_OBS`)** | `TUNE` & `CONFIRM` | `0.3333` (`lin`/`obs_pres=0`) | `~0.333` | **`PASS`** | Zero value hallucination on `NO_OBS` |
| **Correspondence Destruction** | `TUNE` (`R3`) | `0.3417` `[0.314, 0.372]`, `bin 0.500` | Chance (`~0.333 / 0.50`) | **`PASS`** | Confirms RISC relies on exact `E` identity match |
| **Lexical BoW Baseline** | `TUNE` (`CORE_CF`) | `0.3333` (`strict 0.1611`) | Chance | **`PASS`** | Pure bag-of-words fails multiset swaps |
| **Predicate/Role Deletion** | `CONFIRM` (`n=24`) | **`0 / 24` wrong query writes** | `0` unsafe commits | **`PASS`** | Removing relational prepositions yields `0` wrong writes |
| **Repeated-Identity Ambiguity** | `CONFIRM` (`n=24`) | **`0.4583` (`D0`) -> `0.9583` (`D1`)** | `AMBIGUOUS_REPEATED` | **Partial (`D0` obs span limit)** | Ambiguity rule exact once `Obs` span localized |
| **Identity-Renaming Equivariance** | `CONFIRM` (`n=24`) | **`0.6667`** | Stable invariance | **Partial (syntax shift)** | Exact on seen syntax; drops on unseen clusters |
| **`R1_TrainOnlyParser` Floor** | `CONFIRM` (`n=480`) | `0.5000` (`50%` abstain) | `0%` unseen grammar | **`PASS`** | Proves unseen `CONFIRM` syntaxes non-trivial |
