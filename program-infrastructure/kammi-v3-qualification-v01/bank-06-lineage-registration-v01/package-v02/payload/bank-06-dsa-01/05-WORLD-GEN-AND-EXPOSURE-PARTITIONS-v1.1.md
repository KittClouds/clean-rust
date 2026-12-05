# BANK-06 · Section 05 (v1.1): Context-Varying World Generation, `M6` Exposure & `P2a`/`P2b` Partition Design

**Key v1.1 Amendments:** `AMD-02` (`Twin-A` & `N=512` `Twin-B`), `AMD-03` (multi-regime `R1..R3` nontrivial policy trade-offs), `AMD-04` (`P4` shift-aware evaluator oracle), `AMD-08` (`P2a` invariance vs `P2b` sensitivity; `M6` reconciliation; `source_cluster_id != representation_variant_id`).

---

## 1. Context-Varying Regimes Enabling Nontrivial Action Selection (`AMD-03`)

To prevent any static rule (`AlwaysSearch` or `AlwaysPositiveFirst`) from dominating universally, world parameters vary systematically across three **publicly cued operational regimes** (`UNEXECUTED_DESIGN`):

| Regime Tag *(internal gen)* | Observable Public Context Signals in $S_t$ | Defect Risk $p_d$ | Optimal Behavior Under Tight Budget (`B = 1` action before `A8`) |
|---|---|---|---|
| **`R1_CleanTight`** | `same_revision`, `doc_length_tier == short`, `headers_total <= 4`, `uninformative_heading_count == 0`, low `provider_credal_width` | `0.04` *(low)* | **`A1_AcquirePositiveEvidence` -> `A8(Supp)`**: reaches `96.0%` VC (`4.0%` FC, $+0.510$ net utility in closed-form `ANALYTICAL_CALCULATION`), beating blind `A2_SearchDefeaters` which burns scarce budget (`32.8%` VC / `67.2%` starvation)! |
| **`R2_HighDefectOrAlias`** | `observed_revision_gap >= 2` OR `candidate_operation_count >= 2` OR `uninformative_heading_count >= 1` | `0.40` *(high)* | **`A2_SearchDefeaters` / `A3_ResolveIdentity`**: averts `40.0%` false closure ($-3.450$ naive `A1` utility) and yields $+0.350$ net utility at `0.0%` FC! |
| **`R3_BudgetTradeoff_Rich`** | Medium/long doc (`headers_total >= 8`), budget `B = 2..3`, mixed `table` & `cross_doc` cues | `0.20` *(mod)* | Multi-step sequencing **`A2 -> A1 -> A8`** or **`A2 -> A3 -> A8`** yields `100%` VC, `0%` FC on reachable paths (`ANALYTICAL_CALCULATION`). |

---

## 2. `M1`–`M6` Exposure Allocation & `M6` Reconciliation (`AMD-08`)

Per `AMD-08`, we resolve single `M6` (`M6_DelayedMultistepPayoff`) exposure cleanly:
- **Included Independently in `TRAIN`, `DEV`, and `P1_PARAM`:** Single mechanisms `{M1, M2, M3, M4, M5, M6}` all appear individually during `TRAIN`/`DEV` so `M6` multi-step delayed dependencies are learnable rather than conflated with novel mechanism failure.
- **`P3a_PureComposition`:** Tests **unseen combinations of seen mechanisms `{M1..M6}`** (e.g., `M1 + M2`, `M2 + M3`, `M4 + M6`), strictly ensuring zero individual primitive novelty.
- **`P3b_MechanismNovelty` (Labeled Separately):** Optional/explicit sub-panel introducing unseen composite coupling laws (e.g., cascading ternary interference where `A4` invalidates `A3`'s resolved alias), graded explicitly as **mechanism novelty**, never disguised as pure composition!

---

## 3. Split Architecture & `P2a` / `P2b` Separation (`AMD-08`, `AMD-02`)

| Split ID | Cluster Quota (`UNEXECUTED_DESIGN`) | Purpose & Transformation Rule |
|---|---|---|
| **`TRAIN` / `DEV`** | `1,024` / `256` independent `source_cluster_id` | Independent `{M1..M6}` primitives; CV hyperparameter & prior selection (`DEV` only). |
| **`P1_PARAM`** | `256` clusters (`>= 256` `Twin-A` byte-identical pairs) | Held-out generator seeds, tighter budgets, shifted defect rates, longer docs under canonical layout `V_can`. |
| **`P2a_PURE_REPR`** | `256` clusters paired to `P1` (`isomorphic_parent_cluster_id` recorded) + **`512` balanced `Twin-B` pairs** | Pure isomorphic symbol permutation (`op_id -> alias_k`, XML/YAML-equivalent key order, harmless neutral section relabeling) **preserving exact $P(o \mid X, a)$ and resource costs**. Verify `observable_representation_changed == true` (`alias_surface_tokens` actually differ -> prevents vacuous preprocessing invariance!). Tests **invariance** ($\Delta \le 0.005$) and **`Twin-B` AUC/TOST equivalence**! |
| **`P2b_PRES_SHIFT`** | `256` clusters paired to `P1` (`source_cluster_id` tracked separately from `representation_variant_id`) | Presentation shift preserving underlying documentary ground truth ($D^*$, $X_t$) while hiding defeater text inside **`uninformative headings` / nested markdown tables / filler noise**, genuinely reducing `A2` detection likelihood and increasing scan bytes! Tests **predictive sensitivity** (model MUST shift $\hat{P}(\text{FC})$ & $\hat{C}$ upward rather than remaining invariantly blind!). |
| **`P3a_COMP`** | `256` independent clusters | Pure unseen compositions `{M_i + M_j}` (`i != j in 1..6`); **zero** `source_cluster_id` or `canon_struct_hash` overlap with `TRAIN`/`DEV`/`P1`. |
| **`P3b_MECH_NOVELTY`** | `128` independent clusters | Unseen multi-operator coupling rules explicitly tagged as novelty test. |
| **`P4_SHIFT`** | `128` independent clusters | Adversarial OOD regime: correlated multi-channel blocking, false-retraction traps, shifted defect & omission likelihoods. Evaluated against BOTH `E_PubBayes_TrainSpec` AND evaluator-only `E_PubBayes_ShiftAware`. |
