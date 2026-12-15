# COMPUTATIONAL-BLAST-RADIUS-ATLAS · FIREFLY XI (`SBP-09 Stage E`)

## 1. Exact Shared vs Independent Copy Failure References (`E1` & `E2`, `n=2400`/cell)

| K | p | E[N] (Th / Sh / In) | Var[N] Shared (Th / Emp) | Var[N] Indep (Th / Emp) | P(any) Sh / In | P(all) Sh / In | Shared p95 | Indep p95 | Fixed-1-Fault Sh / In |
| ---: | ---: | --- | --- | --- | --- | --- | ---: | ---: | --- |
| 2 | 0.01 | 0.02 / 0.03 / 0.02 | 0.040 / 0.054 | 0.020 / 0.021 | 0.0138 / 0.0213 | 0.0138 / 0.0000 | 0 | 0 | 2 / 1 |
| 2 | 0.10 | 0.20 / 0.18 / 0.20 | 0.360 / 0.336 | 0.180 / 0.180 | 0.0925 / 0.1854 | 0.0925 / 0.0112 | 2 | 1 | 2 / 1 |
| 2 | 0.30 | 0.60 / 0.59 / 0.59 | 0.840 / 0.833 | 0.420 / 0.410 | 0.2958 / 0.5050 | 0.2958 / 0.0842 | 2 | 2 | 2 / 1 |
| 4 | 0.01 | 0.04 / 0.05 / 0.04 | 0.158 / 0.191 | 0.040 / 0.041 | 0.0121 / 0.0387 | 0.0121 / 0.0000 | 0 | 0 | 4 / 1 |
| 4 | 0.10 | 0.40 / 0.37 / 0.41 | 1.440 / 1.343 | 0.360 / 0.357 | 0.0925 / 0.3575 | 0.0925 / 0.0000 | 4 | 2 | 4 / 1 |
| 4 | 0.30 | 1.20 / 1.18 / 1.20 | 3.360 / 3.333 | 0.840 / 0.880 | 0.2958 / 0.7492 | 0.2958 / 0.0104 | 4 | 3 | 4 / 1 |
| 8 | 0.01 | 0.08 / 0.09 / 0.09 | 0.634 / 0.738 | 0.079 / 0.085 | 0.0117 / 0.0821 | 0.0117 / 0.0000 | 0 | 1 | 8 / 1 |
| 8 | 0.10 | 0.80 / 0.71 / 0.82 | 5.760 / 5.154 | 0.720 / 0.706 | 0.0883 / 0.5792 | 0.0883 / 0.0000 | 8 | 2 | 8 / 1 |
| 8 | 0.30 | 2.40 / 2.27 / 2.38 | 13.440 / 12.996 | 1.680 / 1.692 | 0.2833 / 0.9367 | 0.2833 / 0.0000 | 8 | 5 | 8 / 1 |

## 2. Fault Injection By Substrate Location (`E3`, `K=4`)

| Location | Blast Count | Silent If Unprotected | Cross-Role | Effect |
| --- | ---: | --- | --- | --- |
| `common_label_shared` | 4 | True | True | All K readers see corrupted shared semantic label |
| `private_payload_role0` | 1 | True | False | Scoped to role 0 only; common & K-1 others unaffected |
| `shared_address_table` | 4 | True | True | Pointer aliasing corrupts lookup across all K roles |
| `decoder_weights_shared` | 4 | True | True | Corrupts common projection matrix for all K readers |
| `authority_metadata_shared` | 4 | False | True | Triggers checksum/version mismatch or blocks all writers safely if monotone |
| `reference_pointer_common` | 4 | False | True | Dangling common ref fails checksum -> cleanly detected UNKNOWN |
| `protected_anchor_direct` | 1 | True | False | Damages protected anchor directly unless isolated/checksummed |
