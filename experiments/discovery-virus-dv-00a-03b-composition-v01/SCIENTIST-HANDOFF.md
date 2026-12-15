# DV VII · `DV-00A.3b-C` Scientist Handoff (`The Composition of Competence`)

**Campaign:** `discovery-virus-dv-00a-03b-composition-v01`  
**Authorization:** `OWNER_GO__RESPONSIBILITY_SPECIFIC_RECOGNITION_COMPOSITION`  
**Qualification Status:** **`HOLD`** · **Authority Status:** **`proposed`** (`ai_only` review; zero automatic promotion or WM-01A continuation)  
**Terminal Disposition:** **`COMPOSED_COMPETENCE_VALIDATED__RECOGNITION_FRONTIER_BELOW_OBJECTIVES__HOLD`**  
**Execution Compliance:** Native Rust (`edition = "2021"`, `0` external dependencies), CPU-only single-threaded primary execution, bulk data on Drive D, zero production integration, zero new sensing architecture, zero approximate `A5`, zero pretrained parameters, zero `Atlas-Q` / protected-test / `LA-02` / `DV-BANKV2-00` access.

---

## 1. Executive Verdict

**Composing responsibility-specific heads (`P6` + `RF0+RF3` admission + `RF0+RF1` conditional typing + `U4` ontology support + `BC1` unary boundary policy) succeeds scientifically and physically, eliminating DV VI's single-head trade-off while remaining `HOLD` on inherited recognition objectives, `DEV_ORIGINAL` retention, and `Shortrun p50`:**

1. **Both Competence Gains Preserved Simultaneously:** On untouched non-WM **`DV7_NATURAL_FRESH`** (`1,284` docs: `450` CrossNER, `700` Few-NERD, `134` WNUT17; verified `0` overlap with `LA-02`, `DV-BANKV2-00`, `Atlas-Q`, and prior DV splits):
   - **`C11_COMPOSED_BC1`** (`RF0+RF3` admission + `RF0+RF1` typing + `BC1`, strict typed evaluation): **`Exact F1 = 0.4641`**, **`Joint F1 = 0.2662`**, **`Novel Recall = 44.44%`** — beating matched `C00` reference (`0.4262 / 0.2424`, 1,000-rep bootstrap 95% CI: `eF1 +0.0379 [+0.0302, +0.0460]`, `jF1 +0.0238 [+0.0122, +0.0350]`), `C01` (`RF1` only: `0.4262 / 0.2462`), and `C10` (`RF3` only: `0.4555 / 0.2564`, `jF1 +0.0098 [-0.0002, +0.0192]`).
   - On DV VI's `REGRESSION_FRESH_R_1500` regression panel (`1,500` docs), `C11_COMPOSED_BC1` achieves **`eF1 = 0.4581, jF1 = 0.2723`** — simultaneously surpassing DV VI's `AT21` (`0.4279 / 0.2580`) and `RF3`-only `RF5` (`0.4483 / 0.2161`).
   - Full `6`-channel **`DV7_FINAL_COMPOSED_U4_BC1_DEF`** (`U4` with `RF0+RF1` + ambiguity deferral `bp < 0.40`) lifts fresh `Precision` to **`0.5046`**, `Exact F1` to **`0.4692`**, and conditional typing accuracy to **`62.32%`**, while strict non-credit `Joint F1` is `0.2355` (`23/157` OOO TP/Pred on `AG_DEV_SELECT`, cutting `ooo_forced_into_supported_type` `100 -> 57` and deferring `326` uncertain spans).
2. **Exact-Equivalent Physical Acceleration (`0.0` Drift):** Separating `U_adm` (`15,343 + 10,465`) from `U_typ` (`15,343 + 9,315`, `0` key overlap) and compiling `OpenHashU64ToU32` + post-admission deferred `W_t`/`U4` execution gives **exact `0.0` `q`/`u` drift and `0` decision/span diffs** across all `13` workloads (`1210 == 1210` Shortrun outputs), cutting single-threaded CPU-only latencies up to `~2×` (e.g., `NL_HIGH_DENSITY`: `64.87 -> 36.72 ms`, `W7B_ENTITY_BEARING_ADVERSARIAL`: `70.65 -> 35.24 ms`, `W10`: `273.07 -> 134.30 ms`).
3. **Why Qualification Remains `HOLD`:**
   - **`DV7-G9 FAIL` (Recognition Frontier):** Simultaneous operating-point `P >= 0.80` AND `Novel R >= 0.60` is NOT met (`DV7_FINAL` achieves `P = 0.5046, NovR = 0.4336`; oracle PR sweep gives `max NovR at P >= 0.80 = 0.0030`, `max P at NovR >= 0.60 = 0.3298`).
   - **`DV7-G10 FAIL` (Retention):** Mixed `DEV_S32` replay achieves `DEV_ORIGINAL eF1 = 0.7403` (`< 0.9605`).
   - **`DV7-G11 FAIL on `p50`, PASS on original `p95`:** Single-threaded `W1_shortrun` `DV7_COMPOSED_FLAT_DEFERRED` measures **`p50 = 60.72 ms`** (`> 50 ms`, constrained by ~31 ms `tok + P6` proposer cost under `32.03%` CPU `PROVISIONAL_PARTIAL_ISOLATION`), **`p95 = 71.89 ms`** (**PASSES** inherited `<= 100 ms`).

---

## 2. Stage-by-Stage Audit & Deliverables Crosswalk

| Stage | Key Result | Artifact Link |
|---|---|---|
| **Contract** | Pre-execution frozen limits (`0` external crates, CPU-only single-thread, Drive D bulk data) | [DVVII-EXECUTION-CONTRACT.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/DVVII-EXECUTION-CONTRACT.md) |
| **C0** | All 7 DV VI discrepancies reconciled (`sha256::hex_bytes` bug fixed with FIPS 180-4 SHA-256s; true source `pi_p6`; `NC17` `4.45e-9 < 1e-4` vs `1e-12`; `R1` `5,181` vs `4,337`; `U4` panel drift; `R7` `1,407` vs `1,172`; `512 B` provenance + `R0.3`); parent `29/30` preserved | [PARENT-EVIDENCE-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/PARENT-EVIDENCE-RECONCILIATION.json) |
| **C1** | Head-specific binary ABI (`DV7CAP01`): `U_base=15,343`, `+RF3=10,465`, `+RF1=9,315` (`0` overlap), `OpenHashU64ToU32` + deferred `W_t`/`U4` | [HEAD-SPECIFIC-FEATURE-ABI.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/HEAD-SPECIFIC-FEATURE-ABI.md) |
| **C2** | Matched `AG_DEV_SELECT` 2×2 (`19,123` identical typed pos): `C00 jF1=0.2351` -> `C01 0.2408` -> `C10 0.2567` -> `C11 0.2608`; `Delta_inter(jF1) = -0.0016` (orthogonal); cohort shift audited | [COMPOSITION-FACTORIAL-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/COMPOSITION-FACTORIAL-ATLAS.md) |
| **C3** | `Small (10,822)` vs `Full (216,018)` × Uniform vs `GE6`: on `RF0+RF3`, `NG11_FULL_SOURCE_FAMILY` leads (`AP 0.4343, eF1 0.4596, jF1 0.2608`) ahead of `NG01_SMALL_SOURCE_FAMILY` (`0.4304 / 0.4456`) | [NEGATIVE-GEOMETRY-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/NEGATIVE-GEOMETRY-ATLAS.md) |
| **C4** | Occurrence-identity audit: on `REGRESSION_EXPOSED_L_1540` (`794` nested gold), `BC1` reaches `eF1 0.4503, jF1 0.2765` retaining **`209/794` nested gold (`+2 recovered, 0 lost` vs `BC0_MATCHED_RECALL` `207`)** vs `BC3` `207/794` | [BOUNDARY-PRESERVATION-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/BOUNDARY-PRESERVATION-RECEIPT.json) |
| **C5** | `U4(RF0+RF1)` beats `U4(RF0)` (`0.5364` vs `0.4811` oracle OOO AP); `OA10` lifts strict `jF1` (`0.2635 -> 0.2702`), while `OA11` deferral raises emitted P (`0.2865 -> 0.3246`) & lowers non-credit `jF1` (`0.2403`); `GM10` twins `72/72` & `24/24` (`AP=1.0`) | [ONTOLOGY-AND-DEFERRAL-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/ONTOLOGY-AND-DEFERRAL-ATLAS.md) |
| **C6** | Prospective freeze BEFORE fresh eval load: `.dv7cap` (`877,512 B` file, SHA-256 `4c5ae2d2d9e1cd5f...`), `u_base_sha256 = 28e9a7987f43...` | [FROZEN-GENERATION-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/FROZEN-GENERATION-MANIFEST.json) |
| **C7a** | Fresh `1,284` docs, regression `1,500`/`1,540`, 1,000-rep bootstrap CIs, retention (`0.7403`), & `3×5×30` benchmarks (`60.72 / 71.89 ms`) | [RECOGNITION-FRONTIER.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/RECOGNITION-FRONTIER.md) |
| **C7b** | Component byte ledger (`878,112 B` ledger serialized / `2,297,760 B` active runtime / `78,698,880 B` dev-only cache) | [STATE-EXPENDITURE-LEDGER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/STATE-EXPENDITURE-LEDGER.json) |
| **C8a** | `30/30` structured negative controls PASS (`all_30_pass: true`) | [NEGATIVE-CONTROL-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/NEGATIVE-CONTROL-RECEIPT.json) |
| **C8b** | Independent scalar parity (`max_q_diff = 0.0`, `0` span diffs), deterministic replay (`max_w_diff = 0.0`), FIPS SHA-256, permutation AP (`0.0872`) | [INDEPENDENT-VERIFICATION-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/INDEPENDENT-VERIFICATION-RECEIPT.json) |
| **C8c** | Gate disposition (`10/13` gates PASS, `DV7-G9/G10/G11` FAIL on `0.80/0.60`, `0.9605`, `p50<=50ms`; `HOLD`) | [GATE-DISPOSITION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/GATE-DISPOSITION.json) |

---

## 3. Recommended Next Gate (`Stop for Independent Review`)

1. **DV VII Review:** Submit this reproducible exploratory reference (`DV-00A.3b-C__DV7__V01`, SHA-256 `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a`) for independent Scientist 1 & Scientist 2 review.
2. **Owner / Engineering Handoff (Blocked Until Independent Review & Owner GO):**
   - `P6` proposer + tokenization currently consume `~31 ms` of the `60.72 ms` Shortrun `p50`, so breaking `p50 <= 50 ms` on single-threaded CPU without approximation requires proposer/tokenization profiling (`DV-EK-01`).
   - Releasing `WM-01A` (`Gate WA-G1`) or updating `DV-BANKV2-00` generation binding now has a verified, frozen `DV VII` artifact to bind upon owner authorization (do NOT auto-execute `WM-01A`).
