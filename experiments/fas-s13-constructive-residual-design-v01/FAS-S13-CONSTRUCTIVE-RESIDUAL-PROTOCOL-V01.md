# FAS-S13 / LANE-2B-2 · Constructive Residual-Stream Capability Transfer Protocol (DESIGN ONLY)

> **STOP BOUNDARY / AUTHORIZATION STATUS:** `DESIGN_ONLY — EXECUTION_NOT_AUTHORIZED`  
> This document is an architectural, experimental, and instrumentation specification ONLY. No model weights may be loaded, no donor/recipient checkpoints executed, and no confirmatory or DEV evaluation panels touched without separate written authorization and an independent readiness verification receipt.

---

## 1. Purpose & Epistemological Separation (`FAS-S12` vs. `FAS-S13`)

`FAS-S12` (`FAS_S12_FINAL_DISPOSITION_V02`, `S12_INDEPENDENT_VERIFICATION_PASS = true`) established **selective causal dependence** of the frozen `LiquidAI/LFM2.5-1.2B-Base` + frozen S09 observer-probe system under rank-2 subspace ablation on the already-revealed S11 panel (`5,318` quartets, `21,272` rendered events).

`FAS-S12` did **not** test constructive capability transfer. Conflating causal localization with constructive transfer was explicitly prohibited in `s12-final-disposition-v02.json`:

| Scientific dimension | `FAS-S12 v02` (Completed Negative Lesion) | `FAS-S13 / LANE-2B-2` (Proposed Constructive Protocol) |
| :--- | :--- | :--- |
| **Question** | Does removing a localized rank-2 observer subspace degrade readout on an existing fixed system? | Can a compiled, bounded residual-stream intervention **add or recover missing capability** in a weaker recipient while preserving untargeted behavior? |
| **Intervention polarity** | Destructive ablation (`h - P_target h` vs random-plane ablation at `lambda = 1`) | Constructive write-head / subspace steering (`h + alpha * T(h)`) from an independently capable donor |
| **Capability gap** | None (single frozen model `Delta theta_LFM = 0`) | Explicit recipient deficiency (primarily **Surface M = 60.30%** and **unseen depth/length/world-shift Surface F+M**) |
| **Evaluation panel** | Already revealed S11 (`5,318` quartets) | Strictly retired S11 -> **fresh disjoint S13-DEV / S13-CAL / S13-SEALED-EVAL** |
| **Readout validity** | Frozen S09 terminal L16 linear probes | **Dual behavioral + independent refit readout**: true task log-prob / decision margin + freshly trained independent probes |
| **CTG / BANK link** | None (no transformation ledger rows emitted) | Emits **`CTG-v03` Stage A + Stage B** typed records with `BANK-v5` conformal intervals & competence scores |

---

## 2. Verbatim Verified Baseline Anchor (`FAS-S12 v02`)

All baseline constants below are verified directly against `s12-final-disposition-v02.json` and `s12-analysis-result-v02.json`:

- **Frozen Substrate:** `LiquidAI/LFM2.5-1.2B-Base` (revision `7453bca97ca1e67754c4035a4b4c584e1c9dd225`, hidden dim `2048`, `Delta theta_LFM = 0`).
- **Frozen S11 Baseline Panel:** `5,318` quartets (`21,272` rendered `A/C/E/P` variants; exact targets `0: 1,733`, `1: 1,815`, `2: 1,770`).
- **Terminal L16 Baseline Observer Performance (Unperturbed / Sham):**
  - **Surface F:** accuracy = **`0.978469`** (`97.85%`), balanced accuracy = **`0.978493`**, mean target margin = **`+10.8807`** (near ceiling -> insufficient dynamic range for constructive gain!).
  - **Surface M:** accuracy = **`0.602952`** (`60.30%`), balanced accuracy = **`0.604338`**, mean target margin = **`+2.7579`** (per-class recall `[0.7024, 0.5212, 0.5894]`, class 1 mean target margin `-0.8533` -> **primary headroom target!**).
- **Simultaneous 95% Bootstrap CI Lesion Contrasts (`random - target`, 10,000 quartet replicates, critical value `2.618952`):**
  - `L04-M`: `+0.004717` (`[+0.002908, +0.006527]`, SE `0.000691`)
  - `L04-F`: `+0.072298` (`[+0.063388, +0.081208]`, SE `0.003402`)
  - `L08-M`: `+0.160246` (`[+0.157171, +0.163321]`, SE `0.001174`)
  - `L08-F`: `+0.894927` (`[+0.867366, +0.922488]`, SE `0.010524`)
  - `L12-M`: `+0.995505` (`[+0.978732, +1.012278]`, SE `0.006404`)
  - **`L12-F`: `+3.082121` (`[+3.050342, +3.113901]`, SE `0.012134`)**

**Geometric Implication:** Causal dependence grows monotonically by ~`5x–6x` per step from `L04 -> L08 -> L12`, peaking at **`L08` and `L12`**. Constructive intervention in `FAS-S13` therefore concentrates on **`{L08, L12}`** (preserving `L04` as a low-effect specificity comparator).

---

## 3. Constructive Donor/Recipient Architecture & Two-Tier Escalation

Because `Surface F` on S11 is already at `97.85%`, a valid constructive test requires a **verified missing-capability gap**:

1. **Primary Constructive Capability Target (`Surface M` + Shifted Difficulty):**
   - Base `LFM2.5-1.2B-Base` achieves only `60.30%` on `Surface M` (`52.12%` recall on class 1, negative mean margin `-0.8533`).
   - Additionally, under **length-extension / entity-substitution / multi-hop distraction shift** (`S13-DEV` and `S13-SEALED-EVAL`), both `Surface F` and `Surface M` lose baseline saturation, creating non-trivial behavioral headroom on both surfaces.
2. **Donor Construction (Strictly Disjoint DEV Partition Only):**
   - **Track 1 Donor (Supervised Capability Donor):** Independently train `N_don >= 4` distinct-seed DEV-adapted donor models (`LoRA` or targeted-block adaptation strictly on **S13-DEV** trajectories, zero contact with S11 or S13-SEALED-EVAL) achieving verified `>= +15 pp` accuracy gain and positive class-1 margin on `Surface M` + shifted `Surface F`.
   - **Recipient Substrate:** Frozen `LiquidAI/LFM2.5-1.2B-Base` (plus weak/unadapted recipient variants across prompt/context regimes to create a multi-host population analogous to JEV, avoiding the `N_hosts = 2` C1 power/sensitivity collapse!).
3. **Two-Tier Intervention Escalation:**
   - **Tier 1 — Activation-Space Bounded Subspace Operator (`Delta theta_LFM = 0`):**
     At layer $\ell \in \{8, 12\}$ and residual stream state $h_\ell \in \mathbb{R}^{2048}$ (strictly at post-context query token positions):
     $$\tilde{h}_\ell = h_\ell + \alpha \cdot \mathcal{B}_\tau\!\left( U_{\text{rec},\ell}\, M_\ell\, U_{\text{don},\ell}^\top (h_\ell^{\text{ctx}} - \mu_\ell) + b_\ell \right), \qquad \operatorname{rank}(M_\ell) = k \in \{2, 4, 8\}$$
     where $U_{\text{don},\ell} \in \mathbb{R}^{2048 \times k}$ and $U_{\text{rec},\ell} \in \mathbb{R}^{2048 \times k}$ are orthonormal bases extracted on `S13-DEV` with Procrustes alignment on shared anchor invariants, $M_\ell \in \mathbb{R}^{k \times k}$ is a bounded ridge-compiled transport matrix, $\alpha \in \{0.0, 0.25, 0.50, 0.75, 1.0\}$ is the dose scalar, and $\mathcal{B}_\tau$ enforces L2 step-norm clipping relative to $\|h_\ell\|$.
   - **Tier 2 — Weight-Compiled Residual Write-Head (`W_out` Rank-`k` Delta, Gated on Tier 1 Pass):**
     Only unlocked if Tier 1 clears every DEV constructive, behavioral, and invariance gate. Compiles $\Delta W_\ell = \alpha\, U_{\text{rec},\ell} M_\ell U_{\text{don},\ell}^\top$ into the MLP down-projection / residual write head (`O_ffn`) without changing any attention weights or untargeted layers.

---

## 4. Partition Isolation, Anti-Leakage Rules, and Independent Readout

1. **Panel Separation (Zero Overlap Guarantee):**
   - `S11` (`5,318` quartets): **DEV/HISTORICAL-ONLY** (used solely for cross-checking baseline invariance against S12).
   - `S13-DEV`: Freshly generated worlds/templates for donor training, subspace compilation, and Stage A/B CTG feature extraction (`>= 64` host/family clusters).
   - `S13-CAL`: Disjoint calibration partition (`>= 24` host/family clusters) reserved exclusively for **BANK-v5 split conformal / CQR interval & LCB policy threshold calibration** (per Track B findings!).
   - `S13-SEALED-EVAL`: Cryptographically hashed (`SHA-256`) held-out panel (`>= 64` host/family clusters across unseen entity vocabularies, unseen sequence lengths, and unseen composition rules) — **kept sealed until readiness & power pre-gates pass**.
2. **Independent Readout (No Self-Referential Probe Gaming):**
   - **Co-primary behavioral endpoint:** True autoregressive decision / log-probability choice accuracy, NLL delta (`target_delta_nll`), and normalized logit margin (`target_delta_norm_margin`) — computed on native model output logits, NOT frozen S09 probes.
   - **Secondary mechanistic endpoint:** Independently refit linear probes trained on `S13-DEV` unedited activations from an unseen holdout split (never sharing subspace-fitting rows).

---

## 5. Mandatory Control Battery & Structure-Preservation Guardrails

Every `(layer_set, surface, rank_k, alpha)` run must pair against all five controls:

| Control ID | Definition | Purpose |
| :--- | :--- | :--- |
| **`C0_ZeroSham`** | `alpha = 0.0` (exact hook pass-through) | Verify zero numerical drift against unperturbed S12 baseline |
| **`C1_RandomOrthogonal_5Seed`** | 5 independent Haar-random rank-`k` subspaces matched to exact edit L2 energy `\|\Delta h\|` | Rule out generic norm-injection / variance-inflation artifacts |
| **`C2_NegativeSign`** | `-alpha` applied to the exact compiled operator | Confirm directional specificity rather than symmetric perturbation |
| **`C3_CrossSurfaceSpecificity`** | Apply `F`-compiled subspace on `M`-target tasks and vice versa | Verify surface/functional selectivity |
| **`C4_RecipientOnlyLinear`** | Rank-`k` affine ridge fit from recipient activations alone (no donor features) | Establish whether donor transfer adds signal beyond recipient self-readout |

### Hard Structure-Preservation Guardrails (Post-Intervention Pre-Adoption Sandbox)
A candidate edit is automatically rejected as **catastrophic / out-of-envelope** before downstream adoption if any Stage B guardrail fails on `S13-CAL`:
- Relative residual norm excursion: $|\,\|\tilde{h}_\ell\|_2 / \|h_\ell\|_2 - 1\,| > 0.05$
- Untargeted-token predictive drift: $\operatorname{KL}(p_{\text{base}} \,\|\, p_{\text{edit}}) > 0.02$ nats on neutral continuation tokens
- Nonlinearity distortion (`LFM` SiLU/MLP equivariance checks matching CTG-01 semantics): `E_diff_rel > 0.15` or `E_prod_rel > 0.15`
- Logit RMS excursion outside `[0.90, 1.15]`
- Catastrophic collapse flag `target_cat_Sn_or_nll == 1` (`Delta S_norm <= -0.05` OR `Delta NLL >= +0.02` OR `behavioral acc drop >= 2.0 pp`)

---

## 6. Unified `CTG-v03` Stage A + Stage B Instrumentation & `BANK-v5` Integration

During `BANK-07-P0`, cross-substrate transfer (`JEV -> LFM3`) collapsed to **6 shared features**, preventing cross-substrate risk models from transferring alignment and edit-magnitude knowledge. To eliminate this bottleneck, `FAS-S13` adopts **`ctg-v03-unified-stage-ab-schema.json`**:
- **16 Stage A (`PRE_INTERVENTION`) canonical features** computable across JEV, LFM3, and `LFM2.5-1.2B-Base` (normalized dose, rank, relative depth `l / L`, control flags, recipient headroom z-score, source normalized margin, source logit RMS, donor margin/NLL delta, Procrustes alignment cosine, pre-Procrustes cosine, permutation-matched cosine, activation nonlinearity relative error `nonlin_equiv_rel`, effective rank ratio, and normalized baseline probe/behavior gap).
- **14 Stage B (`POST_COMPILE_SANDBOX_PRE_EVAL`) canonical features** computable on `S13-DEV` / `S13-CAL` without peeking at eval targets (relative edit norm, source raw/normalized margin fit gain, source NLL/Brier/accuracy deltas, source RMS ratio, untargeted-token KL, residual norm ratio, `E_diff_rel`, `E_prod_rel`, compile wall ms, bootstrap edit stability SE).
- **Track B `BANK-v5` Policy & Calibration Coupling:** Every policy selecting `(dose, rank)` uses **CQR 90% prediction intervals**, **competence / OOD gating** (CQR width + KNN/Mahalanobis competence distance), **host/seed-bagged policy ensembles (`K >= 15`)**, and **conformal lower confidence bounds (LCB)** to prevent C1's `78.5%` policy-retraining instability.

---

## 7. Statistical Qualification & Pre-Registration Gate

1. **Multiplicity-Controlled Inference:** Exact same simultaneous quartet/cluster bootstrap family from `FAS-S12 v02` (`10,000` cluster replicates, max-t standardized critical quantile over all evaluated `(layer_set, surface, rank, dose)` hypotheses).
2. **Primary Constructive Success Gate:** Simultaneous 95% lower bound > `+2.0 pp` behavioral accuracy **AND** > `+0.03` normalized selectivity margin over **BOTH** `C0_ZeroSham` and `C1_RandomOrthogonal_5Seed` (plus beating `C4_RecipientOnlyLinear` on Surface M / shifted F+M), with all structure-preservation guardrails satisfied.
3. **Pre-Unsealing Checklist (Mandatory before touching `S13-SEALED-EVAL`):**
   - Constructive effect size on `S13-DEV` / `S13-CAL` verified at `>= 80%` power **under conservative 35% effect shrinkage AND balanced seed/donor strata**.
   - Track B M3-B policy-retraining sensitivity test passes (`pairwise action-flip rate < 5%` under 10% donor/host drop perturbations).
   - Separate written qualification vote from Scientist 1 & Scientist 2 recorded before any run begins.
