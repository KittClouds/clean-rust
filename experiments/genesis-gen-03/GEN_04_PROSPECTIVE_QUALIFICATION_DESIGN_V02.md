# GENESIS-GEN · `GEN-04` Independent Generalization Qualification Design (`V02`)

**Artifact ID:** `GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02`  
**Authority:** `DESIGN_ONLY` — **Awaiting Dual-Scientist Concurrence & Explicit Owner Authorization (`execution_authorized: false`)**  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Custody / Isolation:** `prospective_consumed: false` | `existing_sealed_material_preserved: true` | `no_tuning_from_prospective: true` | `no_operational_phoenix_or_kammi_edits: true` | `production_promotion_authorized: false`  
**Machine-Readable Lock & Dev Calibration Evidence:**
- Consolidated Design Lock JSON: [GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02.json)
- Dev-Only Power & Isolated Budget Calibration JSON: [gen04_dev_power_and_budget_calibration_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen04_dev_power_and_budget_calibration_v01.json)
- Prior Reconciliation & Authorship Records: [GEN_03_SCIENTIFIC_ERRATA_AND_RECONCILIATION_V01.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/GEN_03_SCIENTIFIC_ERRATA_AND_RECONCILIATION_V01.md)

---

## 1. Reconciled Frozen Contenders & Historical Errata

### A. Primary Bracket (`NAKED_LEXICAL_POS`) — Unchanged Contender Identities
| Contender | Semantic Configuration (`active_dof`) | `config_blake3` | `det_blake3_ord` |
|---|---|---|---|
| **`OPT-DEV-ORD`** | `M00_IDENTITY_INCUMBENT` (`0` DoF) | `21259249298dbe6b7cad054569d06243f1ea0e7727c58383e5de8f7da5272e20` | `eecb9af3db1af0d930f6a37d41bb29e242716bb97ad65ab85db3ff8fbcbff15f` |
| **`OPT-DEV-POOLED`** | `M01.3(l=0.25,a=0.25,b=0.25)+M04.1(q=0.85)+M06.2(f=0.10)` (`6` DoF) | `cd850caf13fe53fb3d43d825e496f9b0c4fe0090d4159d231714c0b375152d45` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` |
| **`OPT-GEN`** | `M01.3(l=0.25,a=0.10,b=0.25)+M04.1(q=0.85)+M05.2(w=6,b=0.85)+M06.2(f=0.10)` (`8` DoF) | `4e93ce8c128982cb0a29fe3d9b4e1d4a82ff06c13ec8cf3046ca8e5da2411311` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` |

### B. Reconciled Four Corrections Before Seal
1. **`M05.2` Identity (`w=6, b=0.85` Retained):** Both `OPT-GEN` and `OPT-GEN+META` preserve `M05.2(w=6, b=0.85)` accepted in Round 4 (`74.20 us` in `EXP-3B`); the Round 5 null tie (`w=8, b=0.85`, `delta_J = 0.0000`) is separated cleanly in the replay ledger and excluded from terminal contenders.
2. **Metadata Bracket (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`) Ancestor & Complexity `DoF = 2 / 7 / 9`:**
   - Restored Ancestor **`OPT-DEV-ORD+META`**: `M06.1(HardFilter)` (**`2` DoF**, `4260a656555a007d94eba1bad3efe4a5e1f7ae222b585ae26d0097d949f46be2`, `GEN-02` R1 accept / R2 stop, `J = 0.898162`, `DirectDenseScratch p95 = 40.30 us`, `ORD=283,340 B`, `TX=693,888 B`, `G-E=1,137,519 B`).
   - Reconciled **`OPT-DEV-POOLED+META`**: `M01.3(0.25,0.25,0.50)+M04.1(0.85)+M06.1(HardFilter)` (**`7` DoF** = `3 + 2 + 2`, `e6cf2eea0d717d4874c5a31edf45f1bbafe09e845be6cb0e1c72af1aaedd2fdf`, correcting `6` in v1 draft).
   - Reconciled **`OPT-GEN+META`**: `M01.3(0.25,0.25,0.25)+M04.1(0.85)+M05.2(w=6,b=0.85)+M06.1(HardFilter)` (**`9` DoF** = `3 + 2 + 2 + 2`, `5084db045e32bdd970d4b97344e94f5992a604179eed7463e555814072afd414`, correcting `8` in v1 draft).
3. **Family Count (`34`) & `CVaR_0.20` Tail Mass (`m = 6.8`):** `ORD` (`16` families) $\cup$ `TX` (`18` families) totals **`34` families** (`m = 0.20 * 34 = 6.8`), reconciling the legacy key label `all_28_ord_tx_families` (whose JSON array already holds `34` rows) in [gen03_scientific_reconciliation_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/results/gen03_scientific_reconciliation_v01.json).
4. **Probe Segregation & Forecast Provenance:** `PROBE_M03_1_PLUS_M01_2` (`4` DoF, `22746544...`) remains an explicitly labeled developmental atlas probe only. All `GEN-05` forecasts MUST be verbatim scientist-authored and sealed computational predictors registered prior to unsealing (zero agent synthesis).

---

## 2. Qualification Tracks (`EXP-4A` & `EXP-4B`) and Dev-Only Power Findings

- **`EXP-4A` (Track 1 — Independent Procedural Worlds, Confirmatory):** Independently authored across axes `G1`–`G6` and novelty levels `N1` (instance), `N2` (unseen compositions), `N3` (mechanism boundary), keeping structural/sensitivity pairs inside independent world clusters (`~8` queries/world; zero repeated-template correlation). Preserve existing sealed material intact; commission a new versioned independent packet under separate custody if needed.
- **Dev-Only Clustered Power Findings (`800`/`400` MC replicates on intact dev families):**
  - **`H1` (`OPT-DEV-POOLED - OPT-DEV-ORD` completeness > `+0.05` at Holm $\alpha_1 = 0.025$):** Under observed `ORD U TX` variance (`+0.1765` gap), `48` clusters achieves `63.0%` power (underpowered), **`72` clusters achieves `86.1%` power** (`92.8%` at $\alpha = 0.05$), **`96` achieves `95.8%`**, **`120` achieves `98.5%`**.
  - **`H2` (`OPT-GEN - OPT-DEV-POOLED` `CVaR_0.20` utility):** Crucial sizing warning from dev calibration — on `ORD U TX`, the empirical gap is `+0.0228` (`0%` power to beat `+0.03`); on `G-E` (`+0.0442`), `72` clusters yields `59.3%` power to exceed `0.00` (`13.3%` to exceed `+0.03`), rising to **`76.3%` (`96` clusters)** and **`90.3%` (`120` clusters)** to exceed `0.00`, and `100%` when passive-regime tail transfer lifts gain to `+0.094`. **Design Lock Action Before Seal:** Dual concurrence should confirm either (a) raising Track 1 to **`96` (`16/axis`) or `120` (`20/axis`) world clusters**, and/or (b) separating statistical superiority (`> 0`) from the `+0.03` practical meaningfulness threshold.
- **`EXP-4B` (Track 2 — `60`-Slot Natural-Prose `G-F`, Separate Replication):** Bounded blinded two-annotator human adjudication ($\kappa \ge 0.70$, span IoU $\ge 0.75$) over anonymized pooled results across frozen lexical contenders + an independent **dense retriever** (pool-discovery instrument only, excluded from contender comparison) + source discovery; report `bpref`, pessimistic/optimistic unjudged bounds, complete payload delivery, and zero post-results pool edits.

---

## 3. Symmetric Execution, Budget Envelopes (`EXP-4C`), Inference (`EXP-4D`), Residual Atlas (`EXP-4E`) & `GEN-05`

- **Execution & Latency/Memory Contract (`H3`):** All contenders run under symmetric `DirectDenseScratch`, full-split `Sweep 0` warmup (`0` warm `DenseScratch` growth in `Sweeps 1..=11`, `0` packing heap allocations), full-op `GlobalAlloc` disclosure, dual `11`-sweep per-query & sweep interleaving, `index <= 2.0x` matched ancestor, and **dual latency reporting**: unchanged **`88.8 us` absolute gate** alongside **`<= 3.0x` same-corpus ancestor scale ratio**.
- **Pre-Calibrated `EXP-4C` Evidence-Budget Matrix (`4`-Way Delivery Partition Required Per Cell):**
  Evaluates every query into *(i)* feasible & acquired & complete (text + required payloads), *(ii)* feasible & acquired & incomplete (packing starvation), *(iii)* feasible & not acquired, *(iv)* `A2`/`A4` physically infeasible across:
  - **Primary:** `NOMINAL_FROZEN` (`24` items, `32,768 B`, `1,500` tok — `383/416` complete on dev, `8` attachment-starved).
  - **Coupled Diagnostic Bounds:** `LOOSE_COUPLED_V1` (`32, 65,536 B, 3,000` -> resolves `8/8` dev starvation), `TIGHT_COUPLED_V1` (`8, 8,192 B, 600` -> `17.31%` `A4` + `6.49%` starved).
  - **Isolated 1D Stress Probes (Disambiguating Byte vs Token vs Item Constraints):** `ISO_BYTES_16K` (`24, 16,384 B, 1,500`), `ISO_TOKENS_600` (`24, 32,768 B, 600`), `ISO_ITEMS_6` (`6, 32,768 B, 1,500`).
- **`EXP-4D` & `EXP-4E` & `GEN-05`:** Track-separated paired family resampling (`CVaR_0.20` recomputed per draw, intact sensitivity pairs, Holm-Bonferroni on Track 1 `H1`/`H2`, four-way outcome classification); strictly post-freeze `EXP-4E` classification into *Known*, *Unresolved* ($\mathcal{H}_o$ spans competing regions), *Inconsistent* ($\mathcal{H}_o = \varnothing$, distinguishing empty version space from novelty), and *Observability Boundary* (preserving the OOD mimicry caveat); verbatim `GEN-05` scientist & predictor lock prior to unsealing.
