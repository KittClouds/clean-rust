# VITALIS · `vitalis-a001` Baseline Fairness Audit

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

| Comparison | Fair Controls Included | Honest Winner & Trade-Off |
| --- | --- | --- |
| **`V7` Memory Admission** | Strictly equal `256 B` (`LRU_16`, `Anchor_16`, `Admit_12d_8g8`, `Admit_14d_8g4`); `384 B` `Admit_16d_16g` isolated separately | **`Admit_14d_8g4_256B`** wins equal-byte (`66.15%`, `-85.34%` writes); `Admit_12d_8g8` loses to `LRU_16` (`63.02% < 63.90%`) |
| **`V5` Static Overwrite vs Deliberation** | `mutable_kv`, `generation_kv`, `recency_kv`, and `Σ1+` Delta-FOEM on identical `24` writes + `8` overwrites (`8,192` bits) | **Mutable / Generation / Recency KV tie at `8,192/8,192 (100.00%)`**, beating `Σ1+` Delta-FOEM **`7,948/8,192 (97.02%)`** on static key overwrites; conversely, `V5` compositional `1/3/5`-hop wins **`192/192 (100%)`** vs `1-hop KV = 64/192 (33.3%)` |
| **`V8-A` 3-Currency Regulator** | `fixed_lease`, `fixed_adaptive`, `sigma_reg` — all funded through identical real `Vitalis_Treasury_64` conservation | `sigma_reg` wins `switch`/`hidden` & beats `fixed_adaptive` `5/5`; `fixed_lease` wins calm `stable`/`partial`/`drought` |
| **`V8-B/C` Coalition Credit** | `uniform`, `local`, `joint`, `lease_coalition`, `adaptive_joint`, `fac_lease_adaptive` — all anonymous, zero mandatory flags | `fac_lease_adaptive` wins both `total_util = 5,286,435` and `fac_maxgap = 96 <= 128` |
| **`V9-B` Virgin Transplant** | Exact identical `newborn` vs `transplant` (`0` task `Q`-values transferred, `64` fresh seeds) | **`newborn` wins** (`1,141,914` vs `1,130,364`, `delta = -11,550`, `early = -22,261`) |
