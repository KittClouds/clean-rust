# METRIC-CONTRACT · `CLAUDIA-GF-A02`

**Prospective Lock (Prior to `OWNER:GO` Execution):**

1. **No Single Composite Score:** Capability, developmental potential, compositional potential, computational economics, extraction readiness, transplantation readiness, and qualification readiness (`HOLD`) remain separate axes.
2. **Primary Behavioral Metrics (`gf_abi` + `NC-A04` Tie Guard):** All scorers explicitly detect exact max-logit ties (`(row == row.max(-1, keepdim=True)).sum(-1) > 1`) and zero-filled outputs before `argmax`, refusing spurious index-0 credit. Metrics reported per split (`DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`, and prospective `DEV_FRESH`): `root_exact_all`, `cand_exact`, `fq_acc`, `clause_acc`, `legality_acc`, `perm_acc`, `fq_unknown_f1`, `q_conflict_f1`.
3. **Protected Facet Battery:** `B1` (`COMPLETE_ABSENT`, `INCOMPLETE_ABSENT`), `B2` (`in_domain`, `repeated_entity`, `undeclared_slot`), `B3` (`d1..d6` target & `GATED_REACH_UPSTREAM`), `B4` (`pair_exact`, `fq_flip_recovered`, `fq_unaffected_preserved`, `fq_cross_binding_interference`).
4. **Provisional Engineering Screen (`§12.2`, NOT Qualification):**
   - `DEV_IN root_exact_all` drop relative to matched native `E1` (`0.9922`): `<= 2.0 pp` (`-0.0200`).
   - `DEV_EXTRAP_DEPTH` & `DEV_EXTRAP_SIZE` `root_exact_all` drop relative to native `E1` (`1.0000`): `<= 1.0 pp` (`-0.0100`).
   - Per declared protected facet above: no regression > `2.0 pp`.
   - Zero new invalid/tied predictions (`NC-A04`) and zero information-firewall breaches (`NC-A05`).
   - Full disclosure of added adapter parameters, optimization updates, donor horizon `R_donor`, latency, and memory.
5. **Statistical Uncertainty & Power Rule:** Report paired family-cluster 95% bootstrap confidence intervals (`B=1000` over generator families) plus multi-seed distributions (`>= 5` seeds for `S2` random init; multi-seed for fitted adapters). If family CIs span the locked `-2.0 pp` / `-1.0 pp` margin, label the comparison **`UNCERTAIN_AT_CURRENT_N`** rather than claiming equivalence.
6. **Portability Disposition Taxonomy:** Strictly assign per-candidate labels (`NATIVE_EXACT`, `DIRECT_FROZEN`, `DETERMINISTIC_BRIDGE`, `LEARNED_BRIDGE`, `LOCAL_ADAPTATION`, `JOINT_DEVELOPMENT`, `LIMITED`, `BLOCKED`, `UNEXECUTED`).
