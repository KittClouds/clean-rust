# Stage 0B.2B — Acquisition of an Operation (`DESIGN_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Authorization:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)
- **Core Distinction:** In Stage `0B.1` / `0B.2A`, queries ask for the current discrete label (`safe/risky/idle`) associated with an observed `(context, entity)` address. **Stage `0B.2B` tests whether online experience develops a reusable computational *operation* $f_\omega$ that computes answers for unseen query identities and unseen operand combinations where direct episodic lookup of support answers FAILS.**

---

## 1. Strict Separation: Zero-Retraining vs Offline-Trained New-ABI Experiments

Scientist 1 (`note_9ee822f456614344`) and Commission Section 3 mandate zero conflation between zero-shot `E2-T` transfer and offline meta-learning on a new interface:

| Sub-Experiment | Interface & Checkpoint Origin | Slow-Weight Retraining? | Purpose |
|---|---|---|---|
| **Track `0B.2B-Zero` (Strictly if `E2-T`-Embedded)** | Evaluates **frozen Stage `0B.1` checkpoints unchanged** on an `E2-T`-projected relational support/query encoding (only if an operation can be losslessly represented within `x(32)`, `8` address slots, and `3` output classes without altering weights). | **NONE (`0` gradient steps)** | Tests whether Stage `0B.1` weights already support compositional rule induction under `E2-T` without retraining. Likely severely limited by `0B.1`'s entity-binding objective (`baseline/null check`). |
| **Track `0B.2B-Meta` (Separate Offline-Trained `DEV_TRAIN` Instrument)** | Dedicated controlled rule-learning ABI (`E2-OP` / `Support-Query Operator Stream`) with fresh disjoint `DEV_TRAIN_0B2B` / `DEV_TUNE_0B2B` / `DEV_CONFIRM_0B2B` partitions. | **YES — ONLY under a separate future Owner authorization (`0B.2B_META_DEV`)** trained solely on held-in `DEV_TRAIN` operator families/instances. **NEVER mixed with Stage `0B.1` checkpoints or called "zero-retraining".** | Tests whether a PlasticCTM (`P_t`) meta-trained to learn *how* to configure an internal linear/nonlinear operator from feedback acquires reusable rule operators during an episode. |

---

## 2. Controlled Rule-Learning Instrument (`E2-OP` Design)

### 2.1 Episode Structure (`k_supp` Informative Support + Disjoint Query Phase)
Each episode independently draws a hidden latent transformation $\omega \sim \Omega_{\text{split}}$ **statistically independent of lexical word embeddings, entity names, and episode timestamps** (`0` lexical cues leak $\omega$):
1. **Support Phase (`t = 0 .. k_supp - 1`, `k_supp in {4, 8, 16, 24, 32}`):**
   - Learner observes tuple `(role_slot, operand_a, operand_b, rule_tag_unobserved)` -> outputs `3`-class prediction -> receives authoritative delayed or immediate feedback $y = f_\omega(a, b) \in \{0, 1, 2\}$.
   - Support phase covers only a **strict subset** of `(operand_a, operand_b)` pairs and uses support-only entity IDs `E_supp` (`4` identities).
2. **Query Phase (`t = k_supp .. k_supp + k_qry - 1`, `k_qry = 16`):**
   - **Zero feedback delivered during query phase** (clean operational freezing during scoring; `CI` transplant compatibility).
   - Evaluates **disjoint query identities `E_qry` (`E_qry intersect E_supp = empty`)** and **held-out operand combinations `(a', b') not in SupportPairs`**.
   - **Anti-Episodic-Lookup Guarantee:** Every valid query requires applying the inferred rule $f_\omega$ to new combinations/entities. Any model that merely retrieves `(a, b) -> y` from episodic `M_t` or nearest-key buffer gets at best chance accuracy (`~0.3333`) on unseen combinations (`B_episodic_lookup <= 0.35`, verified analytically in constructor sanity gate).

### 2.2 Hierarchical Taxonomy of Rule Generalization (`DEV_CONFIRM_0B2B`)
Three strictly partitioned evaluation strata (zero shared $\omega$ instances across train/confirm):
1. **`STRATUM_1_NEW_INSTANCE` (Seen Operator Family, Unseen Rule Parameter $\omega$):**
   - Example family `F1_MODULAR_AFFINE`: $f_{\omega}(x_1, x_2) = (w_1 x_1 + w_2 x_2 + b) \bmod 3$ over discrete `Z_3`-encoded public attributes, with parameter triple $(w_1, w_2, b)$ held out between `DEV_TRAIN` and `DEV_CONFIRM` (`e.g.` train on `20` triples, confirm on `7` disjoint triples).
   - Example family `F2_PERM_CONJ`: $f_{\omega}(a, b) = \pi_\omega(\text{role}(a) \oplus \text{state}(b))$ with held-out permutations $\pi_\omega \in S_3$.
2. **`STRATUM_2_UNSEEN_COMPOSITION` (Trained Primitives, Novel Compositional Ordering):**
   - Individual primitive rules $g_\alpha$ and $h_\beta$ appear separately (or in fixed order $g \circ h$) during `DEV_TRAIN`; `DEV_CONFIRM` evaluates **unseen compositions $h_\beta \circ g_\alpha$** and **multi-role swapped bindings**.
3. **`STRATUM_3_NOVEL_FAMILY` (Genuinely Unfamiliar Rule Family):**
   - Rule family completely withheld from `DEV_TRAIN` (e.g., train on modular affine + `S_3` permutation rules; confirm on **Majority / Parity / Conditional Threshold Multiplexing** `F3_COND_MUX`: `if attr(a) == c_omega then rot(attr(b), d1) else rot(attr(b), d2)` where no affine modulo-3 formula can match).
   - Explicitly separates in-family parametric meta-inference (`Stratum 1`) from compositional synthesis (`Stratum 2`) and true out-of-family operation acquisition (`Stratum 3`).

---

## 3. Balanced Reference & Architecture Roster for Stage `0B.2B`

Every baseline lives under the identical public `E2-OP` observation/feedback stream (no privileged rule tags):
1. **`Oracle_Prior_PublicHypSolver_Omega` (Exact Declared-Family Hypothesis Filter):** Enumerates the exact declared public hypothesis family $\Omega_{\text{decl}}$ over support feedback consistency ($P(\omega \mid H_{\le t}) \propto \mathbb{I}[\forall s \in H_t, f_\omega(x_s) = y_s] \cdot \pi(\omega)$) and outputs posterior-marginalized probabilities. *(Note: establishes attainable Bayesian performance under $\Omega_{\text{decl}}$, NOT claimed as a universal information-theoretic bound over arbitrary hypotheses.)*
2. **`Stateless_NoSupport` & `Support_Frozen_RandomInit`:** Reference lower bounds (`P(y)` uniform or support-free feature classifier) verifying query non-triviality (`~0.333`).
3. **`Episodic_Lookup_Memory` (Direct Key-Value Retriever):** Exact `Stage 0A.3-T` / `0B.1` episodic associative memory without operator inference — proves episodic answer retrieval cannot exceed chance on disjoint query combinations (`<= 0.36`).
4. **`Online_Linear_Delta` (`B6b`-style Key-Delta / Logistic SGD on Support Features):** Conventional online parameter adaptation over fixed feature basis.
5. **`R0_Plain_GRU` & `R1_Addressable_Fixed_GRU`:** Ordinary fixed-weight recurrent and slot-addressed recurrent learners.
6. **`CMM_Ctrl_T4` & `CMM_MatchedFixedP_T4`:** Matched parameter/memory slow-content + fixed-transform controls (`Stage 0B.1` reconciled census).
7. **`PlasticCTM_FastP_T4` (`Native` vs `CI-01 ZeroP` vs `Freeze-P post-support`):** Fast-weight operator learner tested for whether online `P_t` actually synthesizes the latent rule $f_\omega$ across support steps and preserves it cleanly into zero-feedback queries.
