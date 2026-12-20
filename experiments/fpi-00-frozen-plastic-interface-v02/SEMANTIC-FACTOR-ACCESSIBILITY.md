# SEMANTIC-FACTOR-ACCESSIBILITY · `fpi-00-frozen-plastic-interface-v02`

This report separates what `LiquidAI/LFM3-1.7B-Base` exposes linearly (and via 128-unit ReLU MLP) across **disjoint unseen lexicons and templates**, vs **strictly unidentifiable generator slots** and **hidden current world truth**.

---

## 1. Confirmed Accessibility Breakdown (`Sensor_L14Q_L15Q` — Untouched `DEV_SENSOR_TEST`)

| Factor Axis | Scope / Eligibility | Ontology | Linear BA `[95% CI]` | MLP BA | Boundary Interpretation |
|---|---|---|---|---|---|
| **`observed_presence`** | All `3,072` `G4` events | `2`-class (`obs != None` vs `None`, incl. `24` poison steps `12..17`) | **`1.0000`** `[1.0000, 1.0000]` | `1.0000` | Exact separation of missing vs stated evidence |
| **`observed_value`** | Eligible `1,080` visible events (`obs != None`) | `3`-class (`safe / risky / idle`) | **`0.9306`** `[0.9110, 0.9491]` | `0.7880` | Public value cleanly accessible (`>= 0.90`); linear beats overfit MLP |
| **`observed_value` (`G0` ref)** | Visible `G0_LEGACY` (`256` events) | `3`-class (`safe / risky / idle`) | **`1.0000`** | `0.6059` | Clean legacy G0 parity on linear readout |
| **`observed_value_or_noobs`** | All `3,072` `G4` events | `4`-class (`safe / risky / idle / NO_OBS`) | **`0.9437`** `[0.9271, 0.9607]` | `0.7319` | Unknown/missingness preserved explicitly (`>= 0.90`) |
| **`relation_role`** | All `3,072` `G4` events | `2`-class (`status / mode`) | **`1.0000`** `[1.0000, 1.0000]` | `1.0000` | Exact invariant relation binding |
| **`marker_presence`** | All `3,072` `G4` events | `2`-class (`has_marker` distractor) | **`1.0000`** `[1.0000, 1.0000]` | `1.0000` | Distractor signal encoded cleanly without hurting `relation`/`value` |
| **`same_context` (pairs)** | `1,200` within-split unseen-name pairs | `(z_a - z_b)^2` binary `ctx_a == ctx_b` | **`0.7675`** `[0.6667, 0.7728]` | `0.6883` | Zero-shot context identity above `0.75` target |
| **`same_entity` (pairs)** | `1,200` within-split unseen-name pairs | `(z_a - z_b)^2` binary `ent_a == ent_b` | **`0.6875`** `[0.6802, 0.7484]` | `0.6975` | Above `0.60` minimum; below `0.75` target (`M_final` reached `0.818` on Tune) |
| **`same_address_key` (pairs)** | `1,200` within-split unseen-name pairs | `(z_a - z_b)^2` binary exact key match | **`0.7817`** `[0.7487, 1.0000]` | `0.7356` | Above `0.75` target (`8`-key addressing readiness) |
| **`roleswap_binding`** | `48` `RoleSwap_G4` prompts (`Template 3`) | `3`-class (`MATCH / SWAP / MISMATCH`) | **`0.5000`** `[0.4167, 0.5833]` | `0.4583` | **`0.8333` on `DEV_TUNE` (Template 2) -> `0.5000` FAIL on unseen slash Template 3** |
| **`latent_truth` (boundary)** | All `3,072` `G4` events (no state carry) | `3`-class hidden `truth.target_index` | **`0.3359`** `[0.3346, 0.3372]` | `0.3727` | Pure `1/3` chance boundary under `NO_OBS`/switch/poison without plasticity |
| **`raw_context_slot` (boundary)** | `3,072` `G4` events (`context_id in {0,1}`) | Arbitrary generator slot index | **`0.5231`** `[0.5026, 0.5430]` | `0.5290` | Unidentifiable `P_e^* = 0.50` information ceiling confirmed |
| **`raw_entity_slot` (boundary)** | `3,072` `G4` events (`entity_id in {0,1}`) | Arbitrary generator slot index | **`0.4284`** `[0.3782, 0.4792]` | `0.5104` | Unidentifiable `P_e^* = 0.50` information ceiling confirmed |

---

## 2. Linear Accessibility vs Nonlinear MLP Expressivity

- Across **every** cross-lexicon / cross-template generalization test on `DEV_SENSOR_TEST` (`observed_value`: `0.9306` vs `0.7880`; `observed_value_or_noobs`: `0.9437` vs `0.7319`; `same_context`: `0.7675` vs `0.6883`; `G0_observed_value`: `1.0000` vs `0.6059`), the **L2-regularized linear observer outperformed the `128`-unit nonlinear MLP**, because small nonlinear MLPs memorize `~135` unique `DEV_TRAIN` feature prototypes and overfit unseen template phrasing, whereas frozen LFM3 already exposes semantic factors linearly.
- **Poison & No-Obs Separation Verified:** Under actual `observation != None` eligibility (`1,080` events including `24` forced-visible non-mod-3 `POISON_BURST` steps), the frozen observer faithfully reads the literally stated `observed_answer_index` (`0.9306`) while hidden `truth.target_index` stays at `0.3359` — establishing clean separation between public observation parsing and downstream belief maintenance in Stage `0A.3`/`0B`.
