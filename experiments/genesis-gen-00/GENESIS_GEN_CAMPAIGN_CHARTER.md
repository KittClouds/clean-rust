# GENESIS-GEN · White Whale III: Campaign Charter & Discovery-Rule Experiment Specification

**Campaign ID:** `GENESIS-GEN` (White Whale III)  
**Flight 00 Status:** `DUAL_SCIENTIST_CONCURRENCE_GENESIS_GEN_DESIGN_ONLY`  
**Target Design Disposition:** `GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW`  
**Authorization Boundary:** **DESIGN ONLY.** No QPS modification, no experiment execution, no confirmatory consumption, no production changes, and no scientific promotion are authorized by this charter.

---

## 1. Central Scientific Question

> **Research Question:** Can iterative selection of computational transformations for *transferable competence* (`OPT-GEN`) produce progressively stronger performance on genuinely novel environments than ordinary development-performance hill climbing (`OPT-DEV`)?

`GENESIS-GEN` treats **generalization itself** as the experimental dependent variable. It exists to test whether generalization can be systematically hill-climbed across controlled novelty tiers — **not to assume that it can**, and not to deliver a production Phoenix retrieval upgrade.

### Evaluated Organism (Frozen Ancestor)
- **Incumbent Substrate:** Frozen **naked `phoenix-lexical-qps` V2.01** (`QpsConfig::default()`, `LinearRankerV1::disabled()`), linked strictly via the standalone byte-identical extract `experiments/neon-standalone/crates/neon_lexical_substrate` so canonical `phoenix-native/crates/phoenix-lexical-qps` stays bit-for-bit untouched.
- **No Hybrid / Neural Rescue in Naked Arms:** Zero Gemma embeddings, zero WILD graph walkers, zero NLI adjudicators, zero neural query expansion, zero semantic embeddings, and zero hybrid RRF rescue are permitted inside any `GENESIS-GEN` naked-QPS experimental arm.
- **Role of Kammi Library:** Kammi Lab Library (`kammi-link` / `KammiV3`) may be used **only** for research discovery, provenance tracking, and experiment administration; it must **never** act as a hidden retrieval component, expansion dictionary, or fallback index of any evaluated retrieval arm.

---

## 2. Hard Campaign Boundaries (Non-Negotiable)

| Protected Asset / Boundary | Required Disposition | Verification Mechanism |
| :--- | :--- | :--- |
| Canonical `phoenix-native/crates/phoenix-lexical-qps` | Unmodified (`git HEAD 4daf48d04c9930255f2df05139f97343cc0c0f04`) | Pre/post SHA-256 check across `Cargo.toml` + all `14` `.rs` files in `src/` |
| Isolated Experimental Workspace | Strictly under `experiments/genesis-gen-00/` (`offline` Cargo path to `neon_lexical_substrate` only; zero dependency on `phoenix-native/`) | Workspace `Cargo.toml` audit (`no phoenix-* path deps`) |
| `QPS RevC` Gate C Disposition | Preserved as `NO-GO` (`DisabledIncumbentL0`; further RevC tuning unauthorized) | Retained unchanged in `experiments/phoenix-qps-revc-integration/` |
| Operational Phoenix & Kammi Library Services | Unmodified, uninterrupted (`127.0.0.1:4193`, `127.0.0.1:4196`, `fob01-operational`) | Zero writes or config changes to operational stores or daemons |
| Frozen Scientific Reference `fob01-p4/gen-0004-p4-c2` | Immutable reference (`403` docs, `5,182` spans; manifest `sha256: 9497d05c5c12d902b849492c350914c5c3395826cb8bd5e2a3664fbc033b923a`) | Read-only isolation; zero overlapping queries/docs in GENESIS-GEN |
| Operational Generation Store (`gen-0006-ops-c2`) | Independently advancing; excluded from GEN-00 benchmarks | Zero queries or corpus reads against operational live stores |
| Custody V02 & Protected Scientific Histories | Untouched (`128-JEV`, `R3`, `WITNESS`, `FF-UB`, `BEIR HELD_OUT`, `BEIR VAL`) | Fail-closed path/token blocklist at data loader & build time |
| `H1-QUAL-v04` Confirmatory Packet | Preserved `ON_HOLD_UNCONSUMED_72_QUERY_PACKET` | Zero access from GENESIS-GEN generators, validators, or evaluation |

---

## 3. Campaign Trajectory (Flight 00 vs. Post-00 Discovery Arms)

```
  [GEN-00: DESIGN NOW -> FUTURE OWNER-GATED BASELINE EXECUTION]
    Frozen Naked QPS V2.01 vs Standard BM25F vs Standard BM25
    Output: Reproducible Failure & Observability Atlas across G1..G6 and G-A..G-F
                        │
                        ▼  (Common Frozen Ancestor Anchor — Zero tuning during GEN-00)
          ┌─────────────┴─────────────┐
          ▼                           ▼
   [ARM OPT-DEV]               [ARM OPT-GEN]
   Select L0/L1/L2 steps by    Select L0/L1/L2 steps by
   ordinary DEV score          family-disjoint Transfer-DEV objective
          │                           │
          └─────────────┬─────────────┘
                        ▼
   [INDEPENDENT PROSPECTIVE EVALUATION (Single-Use Frozen G-D / G-E / G-F)]
```

**Strict GEN-00 Stop Rule:** `OPT-DEV` and `OPT-GEN` are **designed here cleanly so GEN-00 lays down the exact ancestor and split infrastructure**, but **neither optimization arm executes during GEN-00**.

---

## 4. Comparative Discovery-Rule Protocol (`OPT-DEV` vs. `OPT-GEN`, Prepared for Post-00)

The post-`GEN-00` comparison evaluates **complete discovery policies** (`OPT-DEV` vs `OPT-GEN` — encompassing partition exposure, objective/tail/regression rules, resource penalties, and complexity accounting). Observed performance differences between winning trajectories MUST be attributed to the **complete discovery policy** rather than solely to `TRANSFER_DEV` scoring, unless a subsequent controlled ablation isolates individual objective terms while holding split structure constant.

To ensure fair policy comparison, both future optimization arms MUST satisfy strict parity contracts:

### 4.1 Symmetry Invariants Across Arms
1. **Identical Frozen Ancestor:** Both arms branch from the identical `GEN-00`-calibrated `phoenix-lexical-qps` V2.01 commit/digest (`neon_lexical_substrate` snapshot).
2. **Identical Operator Vocabulary:** Candidate transformations span strictly the same predeclared library across levels `L0` (scoring geometry), `L1` (deterministic lexical representation), and `L2` (explicit structural computation), with zero hidden hand-authored `OPT-GEN`-only operators.
3. **Matched Supervision, Proposal, and Evaluation Parity:** At any shared ancestor step $t$ (including initial step $t=0$), the identical candidate proposal pool $\mathcal{P}_t$ is generated before either arm scores it. Once trajectories diverge, both arms maintain **matched training/development supervision volume**, **identical maximum selection rounds $T_{\max}$**, **identical candidate proposals per round $M$**, **matched evaluation opportunities**, **matched hyperparameter/tuning trial budgets**, and **identical candidate rejection/stopping criteria**.
4. **Retained Controls:** Both trajectories are co-evaluated at every checkpoint against unmodified **Frozen Naked QPS V2.01** and **Standard BM25F** (plus **Standard BM25** where field weighting differs).

### 4.2 Arm Selection Rules
- **`OPT-DEV` (Ordinary Development Discovery Policy):**
  Ranks candidates $c \in \mathcal{P}_t$ strictly by mean utility on **`ORDINARY_DEV`** (`G-A` / baseline `G-B` distributions), subject only to basic latency/crash safety bounds.
- **`OPT-GEN` (Transferable-Competence Discovery Policy):**
  Selects candidates strictly using **`TRANSFER_DEV`** (withheld construction families `G-D`, held-out compositions `G-C`, shifted `G-B` regimes, explicit matched-pair sensitivity/invariance stress, and zero access to `PROSPECTIVE_QUAL_FROZEN`) under the provisional objective $J_{\text{GEN\_v1}}(c)$ in Section 5.

---

## 5. Candidate `OPT-GEN` Selection Objective & Complexity Accounting Contract (`J_GEN_v1` — PROVISIONAL)

Let $\mathcal{F}_{\text{tx}}$ be the set of family clusters in `TRANSFER_DEV`, let $\Delta_f(c) = U_f(c) - U_f(\text{parent})$ be the normalized family improvement on primary utility $U_f$ (macro combination of ranking `nDCG@10` and fixed-budget `WitnessSetComplete@budget`), and let $\operatorname{CVaR}_{0.20}$ track lower-tail family stability.

### 5.1 Provisional Composite Objective (`J_GEN_v1`)
A candidate $c$ is **eligible** for selection only if it clears ALL hard **Eligibility Floors**:
1. **Familiar-Environment Non-Collapse (Parent-Relative AND Ancestor-Relative):**
   - **Parent-relative:** $\bar{U}_{\text{ord}}(c) - \bar{U}_{\text{ord}}(\text{parent}) \ge -0.020$ per selection step (prevents single-step gap shrinkage via familiar regression).
   - **Ancestor-relative (cumulative drift cap):** $\bar{U}_{\text{ord}}(c) - \bar{U}_{\text{ord}}(\text{QPS\_V201\_ANCESTOR}) \ge -0.030$ across the entire evolutionary trajectory (prevents monotonic creep below the original frozen ancestor).
2. **Matched-Pair Sensitivity & Invariance Integrity:** Zero net collapse on minimal-pair polarity/reversal sensitivity or irrelevant-distractor invariance checks beyond $\tau_{\text{pair}} = -0.030$.
3. **Resource Ceilings:** Relative query latency ratio `p95(c) / p95(QPS_V201) <= 3.0x` and index RAM overhead `<= 2.0x`.
4. **Zero Crash / Determinism Failure:** Bit-exact repeatability across repeated seeded runs (`0` non-deterministic tie flips).

Among eligible candidates, `OPT-GEN` maximizes:
$$J_{\text{GEN\_v1}}(c) = w_1 \cdot \underbrace{\frac{1}{|\mathcal{F}_{\text{tx}}|}\sum_{f \in \mathcal{F}_{\text{tx}}} \Delta_f(c)}_{\text{Macro transfer gain}} + w_2 \cdot \underbrace{\operatorname{CVaR}_{0.20}\bigl(\{U_f(c)\}_{f \in \mathcal{F}_{\text{tx}}}\bigr)}_{\text{Lower-tail family utility}} - w_3 \cdot \underbrace{\frac{1}{|\mathcal{F}_{\text{tx}}|}\sum_{f \in \mathcal{F}_{\text{tx}}} \max\bigl(0, -\Delta_f(c)\bigr)}_{\text{Regression severity}} - w_4 \cdot R_{\text{res}}(c) - w_5 \cdot C_{\text{spec}}(c)$$

**Provisional Normalization & Starting Weights (`v1.0`, Explicitly Unfrozen Until Pre-Optimization Lock):**
Because `GEN-00` has not yet measured empirical cross-family scales of $U_f$, latency ratios $R_{\text{res}}$, and $C_{\text{spec}}$, all scalar normalizations and weights below remain **provisional** and MUST be finalized and frozen in a pre-`OPT-GEN` commitment receipt **before** any optimization run begins (any subsequent weight/normalization change requires a new selection-rule version ID `J_GEN_v2`):
- $w_1 = 1.00$ (macro transfer-dev utility gain)
- $w_2 = 0.50$ (mean utility of worst `20%` of transfer-dev families)
- $w_3 = 1.50$ (asymmetric regression penalty on per-family losses)
- $w_4 = 0.10$ (normalized runtime `p95` + peak RSS memory penalty relative to QPS V2.01 baseline)
- $w_5 = 0.05$ (mechanism specialization & complexity penalty; zero automatic reward for empty simplicity when $w_1 \Delta$ is larger)
- **Tie-Breaking:** Higher lower-tail `CVaR_0.20` -> lower regression severity -> lower `C_spec` -> deterministic lexical ID.

### 5.2 Mechanism Specificity & Complexity Accounting Contract (`C_spec`)
Source-code LOC is **explicitly rejected** as a specialization measure (concise regexes or opaque lookup tables hide domain-specific overfitting). `C_spec` counts observable structural state strictly under four normalized terms:
$$C_{\text{spec}}(c) = \frac{\log_2(1 + N_{\text{params}})}{10} + \frac{N_{\text{domain\_rules}}}{20} + \frac{\log_2(1 + B_{\text{lookup}})}{20} + \frac{N_{\text{branches}}}{25}$$
1. **$N_{\text{params}}$ (Tunable Scalar Parameters):** Total tunable weights, exponents, floors, decay constants, or thresholds beyond QPS V2.01's `13` config scalars.
2. **$N_{\text{domain\_rules}}$ (Domain / Token-Specific Rules):** Hardcoded phrase tables, stopword/cue lists, domain predicates, or pattern exceptions specialized to vocabulary items.
3. **$B_{\text{lookup}}$ (Auxiliary Index / Lookup Footprint Bytes):** Extra auxiliary tables, dictionaries, or precomputed graph/guard bytes held in index RAM beyond standard inverted postings.
4. **$N_{\text{branches}}$ (Scoring/Acquisition Conditional Branches):** Distinct `if`/`match` decision forks added inside index query execution (excluding static config validation).

---

## 6. Separation of Novelty Tier vs. Exposure Status & Prospective Isolation

`GENESIS-GEN` strictly separates **what kind of novelty an environment represents** (`novelty_tier: G-A..G-F`) from **whether a specific packet is contaminated by prior human/optimizer exposure** (`exposure_status`):

| Exposure Status | Meaning & Design Eligibility | Ineligibility / Retirement Trigger |
| :--- | :--- | :--- |
| **`OPEN_DEV`** | Openly inspected development packets (`G-A`, baseline `G-B`) used to calibrate `GEN-00` and score `OPT-DEV` | Already exposed; permanently ineligible for prospective qualification |
| **`GEN_00_DIAGNOSTIC_EXPOSED`** | Diagnostic packets across `G-A..G-D` plus **dedicated `GEN-00`-only diagnostic `G-E` and `G-F` packets** read during `GEN-00` baseline failure attribution | Any baseline packet seen by mechanism designers becomes **permanently ineligible** to qualify mechanisms influenced by that evidence |
| **`EXPOSED_FOR_SELECTION`** | `TRANSFER_DEV` packets (`G-B/C/D`) once queried during `OPT-GEN` selection | Permanently ineligible for prospective qualification |
| **`PROSPECTIVE_QUAL_FROZEN`** | Fresh, disjoint **qualifying** `G-D`, `G-E`, and `G-F` packets held blind/unopened during `GEN-00` and all optimization | Single-use confirmatory evaluation evaluating **Frozen Naked QPS V2.01**, **`OPT-DEV` winner**, and **`OPT-GEN` winner** (plus `BM25F_FULL` / `BM25_SINGLE`) on identical fresh inputs -> immediately becomes **`RETIRED_CONSUMED`** |

- **Strict Distinction of `GEN-00` vs. Prospective `G-E`/`G-F`:** `GEN-00` diagnostic packets at `G-E` and `G-F` MUST be generated/sourced from **distinct** environments, documents, and queries from the reserved `PROSPECTIVE_QUAL_FROZEN` `G-E` and `G-F` packets.
- **Single-Use Retirement:** Every `PROSPECTIVE_QUAL_FROZEN` packet executes **once** per comparison milestone under frozen SHA-256 digests and pre-committed predictions, then transitions immediately to `RETIRED_CONSUMED`.
