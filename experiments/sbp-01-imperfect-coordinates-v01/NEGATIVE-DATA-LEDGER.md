# NEGATIVE-DATA LEDGER · `SBP-01`

Honest record of broken heuristics, unexpected negative trade-offs, and persistent ceilings across Expeditions A–E.

1. **Directional Coherence Alone Catastrophically Fails Both `B1` and `B2`/`B4` (`exp_b_coherence.py`)**:
   - `4_coherence_gated_only` scored **`0.5000` (`FAR=1.0000`) on `B1_coherent_irrelevant`** (admitting aligned off-query distractors), **`0.5000` on `B2_orthogonal_valid`** (suppressing legitimate orthogonal contributions whose vector sum has low alignment), **`0.5000` on `B3_duplicate_vs_independent`**, and **`0.5000` (`FRR=1.0000`) on `B4_N1024`** (degenerate total rejection!).
2. **Scalar Threshold & Adaptive Log-N Collapse at $N=1024$ (`exp_b_coherence.py`)**:
   - `2_adaptive_logN_threshold` fell from `0.9625` (`B4_N16`) to `0.9125` (`N64`) → `0.6125` (`N256`) → **`0.5125` (`N1024`, `FAR=0.9750`)**, and dropped `B2_orthogonal_valid` to `0.5700`.
   - `6_address_conditioned_cosine` solved `B1`, `B2`, and `B4_N1024` (`1.0000`) yet stayed at **`0.5000` on `B3_duplicate_vs_independent`** without provenance deduplication.
3. **Class Imbalance Starves Naive Learned Address Matching (`exp_c` Iteration 1)** & **SBP-00 Static Threshold Splits Noisy Keys (`exp_c`)**:
   - Unweighted BCE on online slot matching (`10%` positives vs `90%` negatives) caused `6_`, `7_`, `8_` in our first `exp_c` build to collapse to `0.0000` retrieval (`1.0000` false splits) until `pos_weight` balancing fixed retrieval to `0.9900–0.9917`.
   - Even with fixed noise (`sigma=0.11`), SBP-00's strict threshold `5_sbp00_collision_guarded_slots` (`>=0.91`) split noisy revisits (**`0.1150` retrieval, `0.8850` false split rate**).
4. **Ambiguous Logit Deferral Misses Tie Events When Sigmoid Saturates (`exp_c`)**:
   - In `exp_c`, `deferred_accuracy` remained **`0.0000`** on `7_` and `8_` even after switching to raw logit margin (`< 1.1`), because `pos_weight = ~9` shifted logits upward while `is_ambig` blended `(ent[0]+ent[1])/2` with `ent[1]` already sharing `role_0` and `cos=0.93` with `ent[0]`, creating crisp high confidence on one slot or uniform saturation above threshold. By contrast, uncalibrated pure cosine margin in `exp_e` (`-no_learned_matcher`, `P5`) achieved **`0.7000` ambiguity deferral accuracy**!
5. **Tight Fixed Memory Starves Exact & Sparse Dictionaries (`exp_c`, `max_slots=6` on `14` addrs)**:
   - Under LRU eviction (`max_slots=6`), `2_exact_public_key_dict` collapsed from `1.0000` → **`0.0786` preservation** (`0.0667` retrieval), while `7_` / `8_` dropped to `0.4155` / `0.4190`. Distributed `4_dense_tensor_binding` degraded gracefully (`0.7536`).
6. **Temporal Collapse Under Global Decay/Norm/Additive/Unguarded Plasticity (`exp_d`)**:
   - Over `13` regimes: `3_global_decay` (`0.5795`, lag `11.31`, `04_cyclic=0.1250`, `08_duplicate=0.3750`), `4_uniform_normalization` (`0.4829`, lag `12.83`), `5_additive_associative` (`0.4433`), and `6_local_subtractive_replace` (`72` false overwrites, `0.3125` on `11_conflicting_evidence`, `0.0` stale rejection).
   - **Unexpected Discovery (`exp_d` `10_learned_full_plastic`)**: Enabling delayed-feedback rule polarity plasticity raised `13_rule_change` (`0.4410 -> 0.7812`) **while degrading stationary corrupted/duplicate/stale streams**: `08_duplicate_obs` (`0.9062 -> 0.8125`), `09_stale_obs` (`0.9028 -> 0.7778`), `10_corrupted_evidence` (`0.9375 -> 0.8438`), because unfiltered delayed feedback from stale/corrupted observations induced false polarity flips!
7. **Unexpected Ablation Result on Stale-Guard vs Prototype Drift (`exp_e`)**:
   - In `exp_e` 3-seed integration, `-no_stale_guard` slightly beat `P4_Integrated_Hybrid` on average query accuracy (`0.8500` vs `0.8400`, wrong writes `10.33` vs `14.0`) because allowing `stale_packet` (`ts=0` carrying clean `ent[0]` signature) to participate in `sl["id_sig"]` averaging accidentally anchored the prototype vector slightly closer to true `ent[0]`, whereas `-global_decay` (`0.7250`), `-no_dual_polarity` (`0.8075`), and `-no_address_deferral` (`0.8117`, wrong writes `26.0`) all cleanly hurt `P4`.
