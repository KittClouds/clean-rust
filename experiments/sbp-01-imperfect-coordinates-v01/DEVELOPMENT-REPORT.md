# DEVELOPMENT REPORT · `SBP-01` (DISPOSITION 2 OF 3)

**Disposition:** `ITERATIVE_DEVELOPMENT_LOGGED_WITH_BOUNDARIES`

1. **Expedition 0 Audit (`SBP00-SOURCE-ATTRIBUTION-AUDIT.md`):** Traced SBP-00 inputs down to exact code lines (`exp_b_relational.py` clean `k_idx` / `EDGE_DISTRACTOR`, `exp_c` known `R`, `exp_e` hard-coded `sal=0.10` & `core_keys[0]`, `1.0/1e-4=10000.0` SNR convention) and repaired 64-bit Windows `ctypes` telemetry (`0x4000`, live RSS). Note `note_3e210a4dda3347cb` returned `-32003` (`private record`) and was respected without bypass.
2. **Development Iterations Completed:**
   - **Exp A:** Verified `1.0000` public belief consistency on `40` observationally equivalent hidden pairs (`max_hidden_acc=0.50`) and quantified the continuous $\sigma=0.05..0.60$ identifiability cliff.
   - **Exp B:** Refuted directional-coherence-only gating (`4_coherence_gated_only = 0.5000` on `B1`, `B2`, `B3`, `B4_N1024`) and established address + provenance + multifeature gating (`1.0000`).
   - **Exp C:** Diagnosed 9:1 negative-pair collapse (`0.0000 -> 0.9917` via `pos_weight`) and verified distributed tensor superiority under severe LRU eviction (`max_slots=6`: `0.7536` vs `0.0786`).
   - **Exp D:** Exposed the plasticity-corruption dilemma: delayed-feedback rule adaptation (`10_`) lifted `13_rule_change` (`0.4410 -> 0.7812`) while hurting stationary stale/corrupted streams (`09_stale_obs: 0.9028 -> 0.7778`).
   - **Exp E:** Isolated `-no_learned_matcher` vs `P4` vs `P5`, proving learned scorers must NOT replace deterministic cosine margins on ambiguity detection (`0.4867` vs `0.7000`) and belong cleanly as fallback alias bridges (`P5`).
