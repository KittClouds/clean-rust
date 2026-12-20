# Operation Looking Glass — LG-C01 Commission 12 Report (*The Long Night & First Contact Pre-Bridge*)

- **Campaign:** `LG-C01` | **Volume III–IV, Ch. XXIV–XXV** | **Candidate:** `VESPER-LG-v4-experimental` | **Coordinator:** `PALIMPSEST-00`
- **Owner:** Kitt | **Scientific Collaborators:** Luz, Pylara, Pyrlar | **Execution Lead:** Maeris
- **Qualification:** **`HOLD`** (`proposed` research only; `17/17` frozen files, `VESPER-LG-v2`, `VESPER-LG-v3`, and `a001`–`a055` verified byte-identical before & after Commission 12).

---

## 1. Track Results (`a056`–`a064`)

| Track | Attempt | Status | CPU (`s` / `h`) | Headline Measured Outcome & Limits |
|---|---:|---|---:|---|
| `C12-00` Intake & Pre-Probes | `a056` | `PASS` | `0.1094 s / 0.000030 h` | Pinned `5/5` Ch. XXIV–XXV + Owner GO NB revisions (`digest_match=True`); `17/17` frozen digests, `v2`, `v3`, and `8/8` C11 receipts verified. Reproduced [exp_ch25_vial_rabbit_and_semaphora_repro.py](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission12/exp_ch25_vial_rabbit_and_semaphora_repro.py) unchanged (hubness drop `+0.6310 -> -0.1124`; `heat/cool` `+0.1720 < 0.25` threshold caught). Logged `exp_ch24_palimpsest_honing.py` honestly as `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED`. |
| `C12-01` `PHANTASMA-00` | `a057` | `PASS` | `4.8438 s / 0.001346 h` | Overload `K=4..96`: **`0` wrong commitments** across both `complex64` and `uint4_lut` (`K=48: 56/60`, `K=96: 21/60`, remaining abstain). Correlated clusters (`sigma=0.10, 0.03`): raw collapses `0/100` (`100` abstain); **RPO** differential channel restores **`100/100`** (`0` wrong). |
| `C12-02` `uint4` Resonator | `a058` | `PASS` | `7.9219 s / 0.002201 h` | Strict packed `D/2` (`512 B/vec`, `36,864 B` codebook), 16-entry `int16` LUT Wake & `atan2` Sleep. `25` canceling-slot invalid composites: `slot_only` falsely converged **`25/25`** vs Composite Reconstruction Gate **`0/25`** (`0` wrong on valid `K=1,3,12`). |
| `C12-03` Melting Dict | `a059` | `PASS` | `0.0312 s / 0.000009 h` | Autonomous `3`-category discovery (`554 B` serialized); refcount blocks silent dissolution; split/dissolve flags dependent `LITHOS` bridges **`REVERIFICATION_REQUIRED`** (`0` silent corruptions); factored `K_max<=4` delayed sense tracking evaluates `30` vs `59,049` flat states and retracts `seal: arctic_mammal -> mechanical_gasket`. |
| `C12-04` `SOMNIUM-00` | `a060` | `PASS` | `5.3281 s / 0.001480 h` | Exact depth-12 CTW (`0` cone violations) hits `4,275` nodes (`66,441 B > 64 KiB`, frozen NLL `0.340959`); MDL Sleep pruning shrinks it **29x** to `143` nodes (**`2,272 B`**) retaining `0.356372` NLL. Functor order locks tag `heat before open` & `not` (`0` safety-reversing folds). |
| `C12-05` **Long Night** | `a061` | `PASS` | `9.2362 s / 0.002566 h` | True OS termination: `Life 1 PID 40152 -> 6,262 B SHA-256 archive -> 5 fresh PIDs [4384, 37084, 20908, 8724, 38568]`. Regime 1 `G_inherit = +220.0` steps (`240 - 8 - 12`). Regime 2 drifted law: `PALIMPSEST_CONFLICT` catches shift (`0.0` unlearning lag, **`0` melts**) vs `294.0` steps lag in `JOINT_WITNESS`. Regime 3: `equiv_identical_payloads=True`, emits **`HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED`** (`0` fabricated recalls). See [C12-LONG-NIGHT-SEVERANCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission12/C12-LONG-NIGHT-SEVERANCE-LEDGER.json). |
| `C12-06` Unwritten Dict | `a062` | `PASS` | `0.3438 s / 0.000096 h` | 5-creature ladder: `B_UNGOVERNED_HD` suffers `47` melts (`wrong=47`), `A_CRISP` fragments (`178` cats, `5` melts), `C_CALIBRATED_HD` eliminates melts (`0`), `D` discovers `4` cats (`2,220 B`), `E_WAKE_SLEEP_PALIMPSEST` adds MDL motifs (`F1=0.80`, **`420 B`**, `0` melts). |
| `C12-07` Foreign & `PALIMPSEST` | `a063` | `PASS` | `2.3145 s / 0.000643 h` | Foreign streams: chaotic tent NLL `0.65761`, non-binary `Z_4` NLL `0.8695` (vs `1.3863`), multirate `d2->d12` `0.62264 -> 0.51843`. `PALIMPSEST_CONFLICT` flags **`30/30`** tissue disagreements (`0` melts). `3`-gen OS chain improves initial NLL `0.69315 -> 0.55105 -> 0.54088` in `[736, 811, 812] B`. |
| `C12-08` `SEMAPHORA-00` | `a064` | `PASS` | `1.0156 s / 0.000282 h` | Matched `72,192 B` lexical bench (`V=141`): IDF+centering drops `PHANTASMA` rabbit hubness `+0.2787 -> -0.0348`, yet `RANDOM_INDEXING (+0.2488)` & `PLAIN_PPMI (+0.1354)` beat `PHANTASMA_UINT4 (+0.1070)` on lexical proximity. Asymmetric inclusion (`copper_flask <= vessel = True`, reverse `False`) & operational antonyms (`z=+17.99`) pass. Semantic Doppelgänger (`20` worlds): Parrot melts `10/10` World B vs Grounded **`0/20`** melts. Local corpus audit & C13 Two-Ledger spec emitted. |

---

## 2. Resource Ledger (`a001`–`a064`)

- **Commission 12 Terminal CPU (`a056`–`a064`):** `31.5039 s` + developmental retries `29.0 s` = **`60.5039 s` (`0.016807 CPU-h <= 0.620 h` cap)**
- **Cumulative `LG-C01` (`a001`–`a064`):** **`2.313990 / 4.000000 CPU-h`**
- **Remaining Reserve:** **`1.686010 CPU-h`** (`>> 1.082817 h` minimum expected closing reserve and `1.079353 h` protected floor)
- **Process RSS / Heap / Host RAM:** Peak RSS `0.0406 GiB <= 2.0 GiB` | Max `tracemalloc` heap `7,664,033 B` | Min host RAM `9.6275 GiB >= 4.0 GiB` ([C12-RESOURCE-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/results/commission12/C12-RESOURCE-LEDGER.json), [C12-NEGATIVE-RESULTS.md](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/reports/C12-NEGATIVE-RESULTS.md), [C12-QUALIFICATION-BOUNDARY.md](file:///c:/code%20land/clean-rust/experiments/lg-c01-intervention-observatory-v01/reports/C12-QUALIFICATION-BOUNDARY.md)).
