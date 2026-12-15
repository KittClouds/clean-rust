# Counterfactual Action Supervision Contract (`DV-WM-01D`)

## 1. Lawful Computational Action Inventory ($\mathcal{A}(h)$)
At any eligible candidate state $h$ (`admitted_post_bc1 == true`), the controller selects among eight explicit computational actions:

| Action | Responsibility | Additional Cost Accounted |
| :--- | :--- | :--- |
| **`A0`** | Stop additional acquisition (`ZeroDelta` / keep frozen base) | `0.0` incremental acquisition/retrieval ops |
| **`A1`** | Retrieve exact-surface witnesses (`AQ0`) | `exact_csr` postings examined + doc build |
| **`A2`** | Retrieve explicit alias/acronym witnesses (`AQ0 + AQ2`) | `exact_csr` + alias/surname buckets |
| **`A3`** | Examine competing / contradictory bindings (`AQ0 + AQ2 + AQ7`, `DD4` scope) | `DD4` buckets + `PhysicalOccurrenceGroup` + hypothesis scan |
| **`A4`** | Recruit bounded structural compatibility (`AQ3..AQ6` / bounded `L2` compatibility candidates) | Bounded shortlist construction + pairwise `C(x,w)` scoring |
| **`A5`** | Recruit learned contextual interpretation (`L4`) on acquired evidence | Compact `φ(x)` + `h` scoring (`additive` / `UV^T`) |
| **`A6`** | Recruit additional independent witness (avoiding duplicate/same-component echo) | Extra non-duplicate provenance scan |
| **`A7`** | Preserve or defer under contracted policy (`AT7` / abstention guard) | Abstention check & regime modulation (`G4`) |

## 2. Independent Forking & Supervision Vector
For every admissible target in `DA-ACQ` (`475` clean docs, 5-fold grouped OOF) and `DA-CAL` (`163` clean docs), each action $a \in \mathcal{A}(h)$ is independently forked without mutating other arms' state:
- **Pre-Action Features Only (`Strict No-Leak`):** Only frozen `DVRVGEN2` candidate logits/probabilities/margins/length/boundary/morphology, observable regime summary (`PrefixRegimeAccumulator` in Causal), and information *strictly available before action $a$ executes* may enter $h$. Never future action outputs, never gold labels, never `source_id`.
- **Outcome Vector:** Each action records $\mathbf{y}_a = (r_a, l_a, a_a, f_a, u_a)$ measured through complete downstream `BC1 + U4 + deferral` finalization:
  - $r_a$: FN rescued (`0 -> 1` verified TP),
  - $l_a$: TP lost (`1 -> 0`),
  - $a_a$: newly introduced verified FP (`0 -> 1` FP under applicable authority mask),
  - $f_a$: FP removed (`1 -> 0`),
  - $u_a$: unannotated / unknown-mask transition (accounted strictly separately under `Re-DocRED` partial annotation and `CRAFT` `0 K=4` rules),
  - plus $\Delta C_a$: measured postings examined, candidate pairs scored, and wall-clock microsecond increment.
- **Predeclared Utility Family:** $U_a(\lambda_d) = (r_a + f_a) - \lambda_d (l_a + a_a)$, evaluated across predeclared risk tolerances $\lambda_d \in \{1.0, 2.0, 3.0\}$ alongside uncollapsed raw $(r_a, l_a, a_a, f_a, u_a)$ and physical cost $\Delta C_a$ on the Pareto frontier.
