# Operation Looking Glass — LG-C01 Commission 11 Report (*The Empty Workshop*)

- **Campaign:** `LG-C01` | **Volume III, Chapter XXIII** | **Candidate:** `VESPER-LG-v3-experimental` | **Coordinator:** `WORKSHOP-00`
- **Owner:** Kitt | **Scientific Collaborators:** Luz, Pylara, Pyrlar | **Execution Lead:** Maeris
- **Qualification:** **`HOLD`** (`proposed` research only; `17/17` frozen files and `VESPER-LG-v2` verified unchanged before & after Commission 11).

---

## 1. Track Results & Verification Summary (`a048`–`a055`)

| Track | Attempt | Status | CPU (s / h) | Headline Verified Outcome & Preserved Failure / Limit |
|---|---:|---|---:|---|
| `C11-00` Custody & Blade | `a048` | `PASS` | `0.2812 s / 0.000078 h` | `3/3` pinned Ch. XXIII NB revisions match; `17/17` digests intact; reproduced `exp_ch23_workshop_blade.py` & diagnosed `rank_3..6` negative cone drift causing `k*=1` collapse (`rank_6 step=100 raw_p=[-0.077, 1.078]`). Audited C10 `a046` seed separation (`2107100` vs `2107950`) without rewriting `a046`. |
| `C11-01` Spectral & OOM | `a049` | `PASS` | `6.4375 s / 0.001788 h` | Exact `6`-ring forward column OOM `TV = 2.89e-15 < 1e-12` (vs `0.512` row bug). Switch process discovers **`rank=2`** autonomously (`0.631665 < Markov1 0.640653`). IID coin stays `rank=1`. Small-sample `N=400/50` stress emits `SPECTRAL_CONE_VIOLATION`; raw finite-sample `6`-ring honestly logs `COLLAPSED_TO_RANK1_AFTER_CONE_REJECTION` in [C11-CONE-VIOLATIONS.jsonl](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission11/C11-CONE-VIOLATIONS.jsonl). |
| `C11-02` Rank Surface | `a050` | `PASS` | `0.1875 s / 0.000052 h` | Exact `lag5` `L=2` slice deltas `0.000000` vs fair coin; exact rank progression **`[1, 1, 2, 8, 32, 32]`** emitted under **`RANK_BOUNDED_TO_SURFACE(p,q)`** without global-rank claims. |
| `C11-03` IO Policy Shift | `a051` | `PASS` | `6.5938 s / 0.001832 h` | Aligned recovers `(2,5,A)` `24/24` with **strict frozen transfer** (`0.324827 -> 0.324182` at `t>=8000` feedback); blind & late fail `0/24`; env-shift breaks frozen (`1.206787`) & adapts separately (`0.324591`); const `A` flags `PREDICTIVE_ONLY_NO_ACTION_SUPPORT`. |
| `C11-04` `PARALLAX-2` | `a052` | `PASS` | `15.1719 s / 0.004214 h` | Zero offline enumeration: covers `56/56 (1.0)` at `H=8`, **`499/560 (0.8911)`** at `H=16` (`61` uncovered), `1540/4960 (0.3105)` at `H=32`. Confirm `[2,3,15]`: **`PARALLAX2 = 14/16` (`post_nll = 0.38956`)** vs `FIXED8 = 0/16` (`0.69315`); **`0/16`** FPs on IID & `beyond_age29` (`NO_STRUCTURE_FOUND_WITHIN_SCOPE`); lifetime shift reopened `14/16`. |
| `C11-05` `64 KiB` Memory | `a053` | `PASS` | `2.0000 s / 0.000556 h` | Strictly **`24,922 / 65,536 B`** (`HeapPeak = 1,006,062 B`). Aligned `64 B` bundles (`256` slots, `pi_bundle=0.130081`) recover `256/256` (`est_acc=0.9609`) vs `1/256` individual scalar hits. `45` oversize records tracked completely (`579.0/579.0` sketch total, `9` hazards, raw stamped `TRUNCATED_DETAIL_UNRECOVERABLE`). |
| `C11-06` Factored `PSR-f` | `a054` | `PASS` | `0.6875 s / 0.000191 h` | `12` local params vs `64` monolithic on `6` entities (`1.70526` vs `2.517428` NLL); finds exact `(1,4)` & `(0,2)(3,5)` pairs; common-input conditioning blocks false merges (`False->True`); reversible `MERGE(1,4)->SPLIT(1,4)`; triple `(0,1,2)` honestly pairwise-invisible. |
| `C11-07` Blind Crucible | `a055` | `PASS` | `9.6094 s / 0.002669 h` | Sealed blind suite (`20` worlds): **`ADAPTIVE_WORKSHOP_V3`** reaches **`net_U = +0.2161`** (`masked_nll=0.4796`, `ent_nll=1.7266`, `beyond_fp=0/5`, `iid_fp=0/5`, **`melts=0`**), beating `FIXED_PORTFOLIO (-0.0035)`, `RANDOM_PROPOSAL (+0.1137)`, `WORKSHOP_NO_ADMISSION (-0.0186)`, `WORKSHOP_NO_EXPANSION (+0.0057)`, and `ABL_NO_FACTORED_SCOPE (+0.1954)`. In-session online memory ablation `ABL_NO_JOINT_MEMORY` scored `+0.2190` because raw history was live in-session without an archive-only recall gate (preserved honestly). |

---

## 2. Cumulative Resource Ledger (`a001`–`a055`)

- **Commission 11 Total (`a048`–`a055`):** **`40.9688 s = 0.011380 CPU core-hours`** (`<= 0.550 h` ceiling)
- **Cumulative `LG-C01` (`a001`–`a055`):** **`2.297183 CPU core-hours`** (`<= 4.000 h` ceiling)
- **Remaining Reserve:** **`1.702817 CPU core-hours`** (`>> 1.164197 h` expected closing reserve and `>> 1.079353 h` protected floor)
- **Peak Process RSS:** `0.0473 GiB <= 2.0 GiB` | **Min Host Available RAM:** `8.7891 GiB >= 4.0 GiB` ([C11-RESOURCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission11/C11-RESOURCE-LEDGER.json)).
