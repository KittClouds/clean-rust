# COUNTEREXAMPLE LEDGER · `SBP-01`

Minimal failure instances isolating specific mathematical breakdowns under imperfect coordinates.

| ID | Regime / Candidate | Observed Failure | Minimal Mechanism Trigger |
|---|---|---|---|
| `CE-S1-01` | `4_coherence_gated_only` on `B1_coherent_irrelevant` | `acc = 0.5000`, `FAR = 1.0000` | `16` off-target distractors sharing one direction ($C \approx 0.96$) satisfy coherence threshold without query-address alignment. |
| `CE-S1-02` | `4_coherence_gated_only` on `B2_orthogonal_valid` | `acc = 0.5000` | `5` valid orthogonal vectors ($C = 1/\sqrt{5} \approx 0.44 < 0.45$) get suppressed despite high on-target cosine match. |
| `CE-S1-03` | `6_address_conditioned_cosine` on `B3_duplicate_vs_independent` | `acc = 0.5000`, `FAR = 1.0000` | `8` duplicate low-strength items (`0.34`) from `source_id = 0` sum above threshold unless collapsed per source. |
| `CE-S1-04` | Observationally equivalent pairs (`exp_a`) | `max_hidden_acc = 0.5000` while `public_belief_consistency = 1.0000` | Two worlds sharing identical noisy boundary streams have distinct hidden truths; ordinary learners must defer/abstain rather than guess. |
| `CE-S1-05` | Unweighted neural scorer in `exp_c` (initial build) | `correct_retrieval = 0.0000`, `false_split = 1.0000` | Online slot matching generates ~9:1 negative:positive pairs; unweighted BCE learns constant reject (`allocate everywhere`). |
| `CE-S1-06` | `5_sbp00_collision_guarded_slots` on `DEV_STANDARD` (`exp_c`) | `correct_retrieval = 0.1150`, `false_split = 0.8850` | Tight SBP-00 cosine threshold (`0.91`) shatters noisy revisits ($\sigma_{\text{id}}=0.11 \implies \mathbb{E}[\cos]\approx 0.91$) into redundant slots. |
| `CE-S1-07` | LRU Slot Eviction (`2_exact_public_key_dict`, `max_slots=6`) | `unrelated_preservation = 0.0786` (`C_FIXED6`) | Capacity $6 < 14$ with pure temporal LRU overwrites valid long-term anchors; fixed tensor superposition degrades more gently (`0.7536`). |
| `CE-S1-08` | `6_local_subtractive_replace` on `09_stale_obs` & `11_conflicting_evidence` (`exp_d`) | `72` false overwrites, `0.3125` conflict acc | Unguarded overwrite replaces newer true state with arriving `ts=3` stale packet and erases independent conflict via alternating writes. |
| `CE-S1-09` | `10_learned_full_plastic` on `09_stale_obs` & `10_corrupted_evidence` (`exp_d`) | Drops `0.9028 -> 0.7778` (stale), `0.9375 -> 0.8438` (corrupted) | Delayed feedback from stale/corrupted observations triggers false polarity-rule inversions (`polarity_sign_adapt *= -1`) when rule updates lack freshness gating. |
| `CE-S1-10` | `P4` `PairMatcher` sigmoid compression vs `P5` cosine deferral (`exp_e`) | `ambig_defer_acc`: `0.4867` (`P4`) vs `0.7000` (`P5` / cosine) | `pos_weight` neural scoring compresses colliding entity pairs near `sigmoid -> 1`, shrinking margin separation relative to raw cosine geometry. |
