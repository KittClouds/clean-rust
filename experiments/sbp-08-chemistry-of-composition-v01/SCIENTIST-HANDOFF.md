# SCIENTIST-HANDOFF · FIREFLY X (`SBP-08 · The Chemistry of Composition`)

**Campaign:** `sbp-08-chemistry-of-composition-v01` | **Qualification:** `HOLD` | **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH`

## Executive Summary

SBP-08 verified finite quotient composition closure (`14/14` Stage A worlds, `Moore == BFS`), closed IX `2x2` propagation and `T2/T5` temporal seams + V `C5/C8` controls (`Stage 0`), characterized `ID-RES`, `AUTH-REV`, and `FEAS-GATE` across `3x3x2` regimes (`Stage B`), tested cooperative gains across `120` paired `EVAL` episodes and `T=1..500` trajectories (`Stage C`), proved causal mediation and held-out compositional reuse (`Stage D`), and grounded an explicit `R`/`F2` spectral geometry annex (`Stage E`) with 12 cautions and 3 separated ledgers.

## 25 Scientific Questions & Verified Answers (Section 12)

**Q1. Which IX/V seams did Stage 0 close, and what remained negative?**  
A1. Closed IX `2x2` `{Direct,Typed} x {Full,Sufficient}` (`typed_suff +0.2500` vs `direct_full -0.1250`), `T2 12B == T5 16B == exact_replay` on delivered lane (`known_stale=0`), and V `C5==C8` (`0.00000000`). Global unseen revocations remain unsafe locally (`global_stale=1`).

**Q2. What conditions make Q(s)=(phi_A,phi_B,psi_z) a closed deterministic quotient?**  
A2. On reachable states `Q(s)=Q(s')` implies identical output `O(s,u)=O(s',u)` and next quotient `Q(T(s,u))=Q(T(s',u))` for all admitted `u`; verified with `0` violations across all `14` Stage A worlds.

**Q3. How do additive, reductive, and expansive compositions differ?**  
A3. Additive (`A1`) gives exact `2x2=4` classes; reductive (`A2`) collapses to `2` via `xA==xB` (broken toggle exposes `2` invalid states); expansive (`A3`) grows `4 -> 8` under `x^=a` (`b=1`).

**Q4. When must interface/scheduler/channel state z be kept in the quotient?**  
A4. Whenever undelivered channel symbols or schedules alter future outputs: omitting queue bit `z` in `A4` breaks closure on `12` reachable pairs.

**Q5. Why is sequential noncommutativity not synergy?**  
A5. In `A5` (`Z_8`), `B(A(0))=2 != A(B(0))=1` (`[B,A]=+1` constant shift), purely reflecting non-Abelian operator ordering rather than new representational capability.

**Q6. What does the XOR control prove about complementary information?**  
A6. `A6` shows `I(Y;A)=I(Y;B)=0, I(Y;A,B)=1` gives `Delta_acc=+0.50` yet `Delta_architecture=0.00` against unified/XOR rule — information complementarity is not architectural emergence.

**Q7. Why do Prepare-Only and Unchecked fail atomic authority composition?**  
A7. In `A7`, invalidation between `PREPARE` and `COMMIT` leaves prepared handles stale (`race_stale=True`), whereas `commit_verify`, `atomic_cas`, and `serialized` hold `deliv_stale=False`.

**Q8. What separates delivered-lane safety from global freshness?**  
A8. `0B`/`A7`/`B2`: version+dedup prevents `known_stale` (`0`), but external unseen revocations off-lane still cause `global_stale >= 1` (`2` in `B2`) unless globally synchronized.

**Q9. How do identity errors interact with downstream authority & feasibility?**  
A9. Wrong/unrebound identity indexes the wrong version ledger (`B1 hist_anchor_blind 1.0000` harm on reassignment), fixed by `hist_anchor_versioned` (`0.0000`) and `D1` entity-version rebinding.

**Q10. Why is geometric norm feasibility non-equivalent to authority validity?**  
A10. In `B3`, norm-only scores `0.00` on `IVF_2` (sparse valid) and `IVF_4` (invalid feasible), while auth-only scores `0.00` on `IVF_3` (valid infeasible).

**Q11. Why is P(I,V,F|H) != P(I|H)P(V|H)P(F|H)?**  
A11. Empirical dependence creates product bias (`-0.0148` in `B4`, `-0.0103` in `C4`) whereas exact conditional chaining matches `0.4089` to `0.0e+00` error.

**Q12. Why did typed_cooperative fail the X-C6 >= +0.05 gate against unified_simple_atomic?**  
A12. Strong `DEV`-calibrated `unified_simple_atomic` (`+0.0549`) leaves a real `+0.0236` gain (`95% CI [+0.0189, +0.0281]`), below the preregistered `+0.05` threshold.

**Q13. How does typed_cooperative compare against an equal-state unified rule?**  
A13. `typed_cooperative` (`+0.0786`) ties `unified_full_atomic` (`+0.0786`, `Delta=+0.0000`) when both carry `36B` entity-version state; typed adds `28B/msg` vs `162.4B/msg` full replay savings.

**Q14. What did reverse order serial_B_to_A show?**  
A14. `serial_B_to_A` falls to `0.1977` coverage (`-0.0176` util) because authority checks precede missing key resolution.

**Q15. Did sham extra memory/compute create any gain?**  
A15. No — `sham_extra_overhead` (`512B` persist, `96B/msg`) matches `unified_simple_atomic` (`+0.0549`) exactly (`0.0000` diff).

**Q16. What did T in {1, 10, 100, 500} trajectories reveal in C5?**  
A16. `typed_cooperative` held `0.00` protected damage across all `T`, vs `4.60` (`serial_A_then_B`) and `0.20` (`unified_simple_atomic`) at `T=500`, while `T=10` exposed short-horizon noisy margin variance (`-0.0214` vs `-0.0096`).

**Q17. Do Stage D causal interchange swaps isolate entity-version binding?**  
A17. Yes (`D1`): rebound ID, auth, feasibility, and message swaps all reach `1.0000` counterfactual agreement, while unrebound ID swaps and protected slot `3` swaps reject `100%`.

**Q18. How do public vs privileged oracle rescues differ in D2?**  
A18. `ablate_auth` crashes utility to `-0.1667` (`sham_ablation` stays `+0.0833`); only segregated `oracle_rescue_on_auth_ablation` (`deployable=False`) restores `+0.0833`.

**Q19. Which interface edge interventions break composition in D3?**  
A19. `DROP_MSG`, `STRIP_VER`, `STALE_VER`, and `SHUFFLE_ENTITY` all drop correct commit rate `1.0000 -> 0.0000` (safe defer `-0.0625`), while `STRIP_IRREL_HEADER` stays `+0.2500`.

**Q20. Does D4 separate single-step from full-trajectory causal impact?**  
A20. Yes: tick-10 local abort flips tick `10` only, whereas persistent state omission causes `10` cascading post-tick-10 divergences over `T=40`.

**Q21. How does frozen composition perform on held-out combos vs unseen primitives (D5)?**  
A21. `typed_frozen_composition` scores `+0.2500` (`1.0000` cov) on held-out known combos vs `-0.0625` lookup/simple (`+0.3125` gain), and safely abstains (`0.0000` wrong) on unseen `MIGRATE_ENCRYPTED` vs `1.0000` wrong (`-0.7500`) for schema-blind unified.

**Q22. What does Theorem 1.1 H(Delta_S(q)) = W(S) log2 q price on the triangle constructions?**  
A22. Over `R`/`F2`, unit equilateral shared `Delta_ABC(q)` prices `1.5*log2(q)` bits (`< sqrt(3)` Steiner & `< 2` tree), distinct from disjoint-pair triangle `3*log2(q)` (`E1`).

**Q23. Why does collinear zero spectral increment not mean zero runtime cost?**  
A23. `E1`: adding interior `D=1` on `0,2,4` leaves `W=4.0` (`0.0` spectral increment) yet incurs `24B` actual extra relay packet traffic.

**Q24. Why did naive cut-rank fail and why do conflicts return unknown H?**  
A24. `E2`/`E5`: `3-4-5` triangle cut-rank gives `1.5` vs true `6.0` bits (`err=4.5`); conflicting versions, reassignments, and unseen revocations return `SPECTRAL_PRICE_NOT_ESTABLISHED`.

**Q25. What is the overall scientific disposition & qualification status of SBP-08?**  
A25. `INDEPENDENT_EXPLORATORY_RESEARCH`, `Qualification: HOLD`, CPU-only verified, zero `__pycache__`, parent `SBP-00..07` untouched, no promotion beyond Camp III.
