# FF-LFM3-08: Evidence-to-Applicability Composition

**Frozen Grounding Model:** `FF-LFM3-07` `ArmD2_DirectRole_AuxSpan` (`16,420` parameters on frozen `LiquidAI/LFM3-1.7B-Base`) — zero retraining.  
**Workspace Scope:** Isolated in [experiments/ff-lfm3-08/](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/); `experiments/ff-lfm3-00..07` untouched.  
**Evaluation Population:** `40` fresh word-disjoint families (`FRESH08_SINGLE_NAMES`, `FRESH08_MULTI_NAMES`), `4,600` multi-precondition action episodes (`1,000` `APPLICABLE`, `1,800` `BLOCKED`, `1,800` `UNKNOWN`), `18,600` total premise queries (`16,246` unique filtered prompts).

---

## 1. Executive Summary & Prototype Architecture

`FF-LFM3-08` tests whether frozen `FF07 D2` can serve as a read-only typed grounding provider feeding an independent, deterministic Lexi-style multi-precondition applicability engine:

$$\operatorname{Decision}(a) = \begin{cases} \mathrm{BLOCKED} & \text{if any required premise is } \mathrm{CONTRADICTED} \\ \mathrm{UNKNOWN} & \text{else if any required premise is } \mathrm{UNKNOWN} \\ \mathrm{APPLICABLE} & \text{if every required premise is } \mathrm{SUPPORTED} \end{cases}$$

**Key Findings:**
1. **Runtime Feature-ABI Parity Passes ([provider08.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/provider08.py)):** Across `24` mixed-length sentinel prompts run at `batch_size=1` vs `batch_size=16`, `max_q_l15_diff = 3.12e-2`, `max_c_l15_diff = 3.12e-2`, `max_prob_diff = 0.0`, and `decision_flips = 0/24` (`abi_passed = True`).
2. **Overall Composition (`ExactOracleRule` vs `FF07_D2_Frozen` vs `LexicalGrounder`):**
   - `ExactOracleRule` (`0` params): `100.0%` premise / `100.0%` action accuracy (`0.0%` False-`APPLICABLE`).
   - `FF07_D2_Frozen` (`16,420` params, zero fit): **`76.8%` premise / `75.6%` action accuracy** (`0.9%` False-`APPLICABLE`, `11.6%` False-`BLOCKED`, `20.26s` inference after `223.62s` single-pass CUDA extraction).
   - `LexicalGrounder` (`6,150` char-ngram span params fit on `TRAIN_07` in `35.88s`, zero LFM3): **`50.5%` premise / `61.3%` action accuracy** (`0.0%` False-`APPLICABLE`, `23.6%` False-`BLOCKED`, `159.93s` CPU inference).
3. **Asymmetric Safety & Error Propagation Under Deterministic Composition:**
   - **False-`APPLICABLE` risk drops monotonically with premise count `P`:** `2.8%` (`P=1`) -> `0.8%` (`P=2`) -> `0.5%` (`P=3`) -> `0.9%` (`P=5`) -> **`0.4%` (`P=8`)**. Zero of `1,800` true `UNKNOWN` episodes were ever predicted `APPLICABLE` (`0/1,800`), and only `31/1,800` (`1.7%`) true `BLOCKED` episodes leaked into `APPLICABLE`.
   - **False-`BLOCKED` risk amplifies monotonically with `P`:** Because a single missed `SUPPORTED` premise in an inventoried world flips to `CONTRADICTED` under exact token-ID mismatch, OR-composition over contradictions drives False-`BLOCKED` from `5.0%` (`P=1`) -> **`18.5%` (`P=8`)**, lowering `complete_all_sup` (`APPLICABLE`) recall to **`40.4%`** (vs `LexicalGrounder` `18.7%`).
   - Still, overall action accuracy at `P=8` (`68.7%`) vastly exceeds naive independent premise compounding ($p_{\text{prem}}^8 = 9.1\%$), because `BLOCKED` overrides `UNKNOWN` (`blocked_plus_unk = 77.9%`) and `multi_unk` achieves `100.0%`.
4. **Where LFM3 D2 Beats Cheap Lexical Grounding — and Where Both Fail:**
   - `FF07_D2_Frozen` beats `LexicalGrounder` heavily on **`heldout`** grammars (`75.8%` vs `32.2%` premise; **`85.3%` vs `62.2%`** action) and **`multiword`** entities (`78.8%` vs `33.6%` premise; **`77.0%` vs `57.6%`** action), while `LexicalGrounder` leads slightly on `known` active/passive (`97.7% / 97.2%` vs `97.1% / 93.0%`).
   - **Negation syntax outside UB-07/TRAIN_07 remains the dominant bottleneck:** On `negated_in_env` (`"Do certified records from {qmod1} confirm whether {s} does not hold {o}?"`), `q_subj` exact match drops to `46%` (`53.0%` premise, `50.4%` action; `LexicalGrounder` `44.7%`), confirming that `"confirm whether ... does not hold"` without UB-07 negation normalization remains an out-of-envelope failure.
5. **Empirical Test of Uncertainty Gating (`FF07_D2_EntropyGated`):**
   - Probability margin ranks premise errors strongly (`neg_margin_auroc = 0.9074`, `q_entropy_auroc = 0.7228`). However, fixed threshold gating (`margin < 0.45` or `entropy > 0.35 -> UNKNOWN`) barely changes operational rates (`False-APPLICABLE: 0.9% -> 0.8%`, `False-BLOCKED: 11.6% -> 11.5%`, action acc `75.6% -> 75.3%`) because span mislocalizations inside inventoried clauses produce crisp `0` canonical matches and therefore high-confidence `CONTRADICTED` logits.

---

## 2. Comparator Breakdown by Grammar Regime & Premise Count

### 2.1 Overall Summary & Cost

| System | Params | Fit (s) | Inf (s) | Prem Acc | Prem fSUP | Action Acc | `APPLICABLE` Rec | `BLOCKED` Rec | `UNKNOWN` Rec | False-`APP` | False-`BLK` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `ExactOracleRule` | 0 | 0.00 | 0.00 | 100.0% | 0.0% | **100.0%** | 100.0% | 100.0% | 100.0% | 0.0% | 0.0% |
| `LexicalGrounder` | 6,150 | 35.88 | 159.93 | 50.5% | 0.0% | 61.3% | 18.7% | 61.5% | 84.7% | 0.0% | 23.6% |
| `FF07_D2_Frozen` | 16,420 | 0.00 | 20.26 | **76.8%** | 1.4% | **75.6%** | **40.4%** | **77.1%** | **93.6%** | 0.9% | **11.6%** |
| `FF07_D2_EntropyGated` | 16,420 | 0.00 | 20.26 | 76.7% | 1.4% | 75.3% | 40.1% | 76.9% | 93.6% | 0.8% | 11.5% |

*(Single-pass CUDA extraction for all `16,246` unique prompts: `223.62s`, max `172` tokens, peak VRAM `3.47 GB` = `3,727,216,128` bytes.)*

### 2.2 Premise-Level vs Action-Level Performance by Grammar Regime

| Grammar Regime | `Lex` Prem | `Lex` Act | `D2` Prem (`q_s`/`q_o`, `fSUP`) | `D2` Act | `D2` Act P1 / P2 / P3 / P5 / P8 |
|---|---:|---:|---|---:|---|
| `known` (`active_02` / `passive_02`) | 97.7% | **97.2%** | 97.1% (`100/100`, 2.6%) | 93.0% | 92.5% / 97.5% / 97.5% / 89.0% / 88.5% |
| `heldout` (new FF08 verbs + modifiers) | 32.2% | 62.2% | **75.8%** (`100/100`, 0.7%) | **85.3%** | 100.0% / 99.5% / 75.0% / 80.0% / 78.0% |
| `multiword` (fresh 3-word entities + modifiers) | 33.6% | 57.6% | **78.8%** (`100/100`, 0.9%) | **77.0%** | 83.3% / 86.5% / 79.5% / 71.5% / 66.5% |
| `negated_in_env` (`"confirm whether {s} does not hold"`) | 44.5% | 44.7% | **53.0%** (`46/100`, 0.5%) | **50.4%** | 44.2% / 44.5% / 57.5% / 56.5% / 47.0% |
| `negated_stress_boundary` (2-ent neg preamble) | 44.5% | 44.7% | **79.3%** (`79/100`, 2.3%) | **72.1%** | 78.3% / 77.0% / 76.5% / 67.5% / 63.5% |

- Note on `known` family consistency (`regime_known`): `LexicalGrounder` passes `30/40` full `known` families vs `D2` `5/40` (`diff = -62.5pp`, 95% CI `[-77.5, -47.5]pp`) because `D2` had `79` false-`SUPPORTED` flips across `1,800` `CONTRADICTED` premises when reversed distractors `(o, s)` appeared in dense worlds.
- Note on `heldout` sharp shift between `P<=2` (`99.5%–100.0%`) and `P>=3` (`75.0%–80.0%`): candidate sentences `idx >= 2` introduced `"Under ledger directive from {mod}, {o} is safeguarded via {h}."` and `"Following notice from {mod}, {h} keeps custody of {o}."`, confirming that unfamiliar modifier + verb structures drop positive `SUPPORTED` recall (`65.7%`) while maintaining **`0.0%` False-`APPLICABLE`** across all `P=1..8`.

### 2.3 Scaling vs Premise Count (`P`) & Evidence Structure (`FF07_D2_Frozen`)

| Slice | Action Acc | Indep $p_{\text{prem}}^P$ | False-`APPLICABLE` | False-`BLOCKED` |
|---|---:|---:|---:|---:|
| `p=1` | 79.7% | 79.7% | 2.8% | 5.0% |
| `p=2` | 81.0% | 68.0% | 0.8% | 4.3% |
| `p=3` | 77.2% | 51.8% | 0.5% | 14.2% |
| `p=5` | 72.9% | 26.0% | 0.9% | 14.0% |
| `p=8` | **68.7%** | 9.1% | **0.4%** | 18.5% |
| `complete_all_sup` (`APPLICABLE`) | 40.4% | — | — | 21.0% |
| `complete_one_cont` (`BLOCKED`) | 76.5% | — | 3.1% | — |
| `partial_one_unk` (`UNKNOWN`) | 88.4% | — | 0.0% | 11.6% |
| `blocked_plus_unk` (`BLOCKED`) | 77.9% | — | 0.0% | — |
| `multi_unk` (`UNKNOWN`) | 100.0% | — | 0.0% | 0.0% |

---

## 3. Typed Grounding Contract, Capability Registry & Stop Condition

### Sample Receipt & Deterministic Composition (`results_08.json`)
`FF07_D2_Frozen` emits auditable `PremiseReceipt`s containing normalized `probs`, `margin`, `q_ptr_entropy`, `c_ptr_entropy_max`, `selected_q_subj`/`selected_q_obj`, `in_inventory`, `matched_evidence` (`cand_idx`, `sentence`, `holder_span`, `held_span`, `exact_id_match`), and `envelope_warnings`.

### Stop Condition & Open Capability Registry Tickets
Consistent with Section 6 of the campaign plan, **FF08 marks the stop point of the linear FF-LFM3 research sequence**. Frozen `D2` (`16,420` params) behind the Feature-ABI parity checker and deterministic Lexi applicability layer is ready for **bounded developer prototype integration**, while autonomous external authorization remains **deferred** until the following empirical tickets from `FF07`/`FF08` are addressed:

1. **Ticket FF-REG-01 (Negation normalization vs un-normalized `"confirm whether ... does not hold"`):** Without UB-07 symbolic stripping, `"does not hold"` degrades `q_subj` to `46%` (`50.4%` action acc). Operational integration should enforce UB-07/canonical question compilation or explicitly train/validate negated query coordinates.
2. **Ticket FF-REG-02 (High-confidence `CONTRADICTED` errors under span mislocalization):** Margin gating (`margin < 0.45`) fails to catch span-miss false-`BLOCKED` errors (`falseBLK = 21.0%` on `complete_all_sup`) despite `0.907` margin AUROC because discrete `0` canonical matches yield confident `CONTRADICTED` logits whenever both entities appear in inventory. Future abstinence detectors need span-consistency or OOD syntax checks rather than probability-margin thresholds alone.
3. **Ticket FF-REG-03 (Unseen modifier+verb drop at `P>=3` & reversed-pair `fSUP = 2.6%` in dense `known` worlds):** Address in targeted training data augmentation rather than wider readout MLPs.
4. **Ticket FF-REG-04 (Alias / coreference / real-document provenance):** Untested in synthetic canonical-token populations.

---

## 4. Artifact & Verification Inventory

- [common08.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/common08.py) — shared wrappers & label constants
- [provider08.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/provider08.py) — `D2GroundingProvider`, `verify_feature_abi_parity`, `PremiseReceipt`, `LexicalGrounder`, and deterministic `decide_applicability`
- [worlds_08.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/worlds_08.py) — `4,600`-episode multi-precondition suite (`40` disjoint families) & symbolic oracle
- [step08_run.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/step08_run.py) -> [artifacts/results_08.json](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/artifacts/results_08.json)
- [tests.py](file:///c:/code%20land/clean-rust/experiments/ff-lfm3-08/tests.py) — deterministic Lexi/gating, split disjointness, oracle, and artifact checks (`3/3` tests passed in `16.475s`)
