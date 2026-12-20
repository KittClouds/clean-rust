# CAMP-IV-EXIT-REVIEW · FIREFLY I–XII Closeout Proposal

**Status:** Exploratory Closeout Review Prepared for Scientist 1 | **Qualification:** `HOLD` | **Auto-Promotion:** `FORBIDDEN`

## Evidence Stratification
- **Proved Conditional Math References:** `A1..A6` exact automata, `A3` `16/16` containment, `B1..B2` switched Lyapunov `tau*=5.0284`, `C3` KKT `lambda*=0.714286`, `D3` `Var(N)=p(1-p)sum k_j^2`, `E4` binary Bayes floor `0.50`.
- **Independently Reproducible Empirical Evidence (`120` paired eps/cell across `5` fresh families):** `Stage C/D/E/F` benchmarks, `F8` ablations, sensitivity sweeps (`0.5x`/`2.0x`), and Stage `0` reconciliations.
- **Failed Engineering Gates (Preserved):** `SBP-08 X-C6` (`+0.0236 < +0.05`) and **`SBP-10 Gate 6D` (`-5.20%` behind `fixed_plus_inquiry`)**.
- **Unresolved / Deferred Beyond Camp IV:** Net-profitable inquiry precision vs asymmetric `3.0` error, adaptive vs fixed crossover under sub-`1 KiB` ultra-tight caps, and online transformation plasticity (Camp V).

## 20 Camp IV Exit Questions & Verified Answers

**Q1. Which functional distinctions survive reorganization?**  
A1. Distinctions preserved explicitly by lossless bijection (`A1`, `8` behavioral classes across `4` modes) or retained side metadata (`A2`, `+1` bit); arbitrary lossy compressions (`01/10 -> sum=1`) destroy them irreversibly.

**Q2. Which organizational transitions are irreversible?**  
A2. Sum/parity merges (`A2`), capacity truncations dropping rare low-energy axes (`SBP-09 B5`), and unversioned authority wipes (`A3/A4`); expanding bytes afterwards recovers `0%` without external inquiry.

**Q3. Which authority distinctions must survive migration?**  
A3. `S subseteq D` conservative blocked sets (`16/16` in `A3`), `(entity, generation, scope)` monotonic versions, and intervening `MID_REVOKE` invalidations during rollback (`A4 safe_tx` `0` resurrections).

**Q4. What conditions define a viable organization?**  
A4. States inside the controlled invariant fixed point `V_inf` where an admissible action guarantees safety across intermediate transitions and worst-case allowed disturbances (`A5`: `V_inf=[0,1]` excludes doomed state `2`) while maintaining nonzero progress (`A6`).

**Q5. When do individually stable mechanisms become collectively unstable?**  
A5. Alternating `rho=0.5` modes yielding `rho(BA)=1.4571` (`B1`: `26.55` at `T=16`), dwell `< tau*=5.0284` (`B2`), strong positive coupling (`rho=1.20`, `B3`), and telemetry delays `delay=8` (`B4`).

**Q6. What regulates resource competition effectively?**  
A6. Explicit serialization (`EDF` `1.0000` worst-role in `bursty_rare_deadline`, `RR`/`Token` `1.0000` in `asymmetric_skew`, `C2`), avoiding both uncoordinated collision (`0.00` thru) and mutual deferral deadlock (`0.00`), while labeling overloaded `>100%` caps truthfully as infeasible.

**Q7. When does simple scheduling outperform elaborate coordination?**  
A7. Under stationary/skewed/feasible loads (`C2`: `round_robin` / `token_ring` matches `EDF` at `396-440 B` vs `1600 B`), or when delayed shadow prices oscillate (`0.7500` vs `0.9388` RR on bursts).

**Q8. Which representations establish genuine matched workload crossovers?**  
A8. `Stage 0B`: on ONE identical generator, `M0_sparse_exact` wins sparse (`s<=0.5`: `656-960 B`), crossing to `M1_compact_shared`/`FSP` when dense (`s=1.0, K=8`: `1120-1184 B` vs `1280 B`), and `M2_grouped_cow` wins under fault bursts.

**Q9. When does dependency concentration become harmful?**  
A9. When fault hazard `p` rises or common copies span large groups (`Var = p(1-p) sum k_j^2`: `13.44` shared vs `1.68` indep at `K=8, p=0.3`), creating tail `P(all)=p` vs `p^K` unless checksum-guarded/grouped.

**Q10. What recovery costs accompany increased redundancy?**  
A10. `SBP-09 E4` + `Stage D3/F`: `CRC` detect adds `16 B` (`0` silent), `trusted_ref_restore` adds `160 B` (`0.9729` cov, `0` stale), `TMR` adds `304 B` (`0.9812` cov), plus per-restore execution latency (`c_rec=0.06`).

**Q11. Which limitations are organizational?**  
A11. Burst contention misses (`no_sched: 160` misses in `F8`), sparse capacity overflows (`M0` on `dense`), common-mode single-copy blasts (`M1` on faults), and unisolated writes (`SBP-09 S2`).

**Q12. Which limitations require additional information?**  
A12. Indistinguishable public twins (`E4`: `0.50` floor), unseen off-lane revocations (`global_stale`: `1109-1142` in `F2`), and XI's conflict cliff (`E2`: reorg & `16 KiB` change nothing `0.0509 == 0.0509`).

**Q13. Can a mechanism distinguish the two?**  
A13. Partially via public-only telemetry (`E1`: `0.9781` across `8` categories, `0.0219` unknown deferral), without exposing evaluator latent labels.

**Q14. When should organization remain unchanged?**  
A14. Whenever one feasible static mode (like `M2_grouped_cow` at `2 KiB` peak) already absorbs regime variation cleanly, under stationary workloads, rapid oscillations (`dwell < C/g`), deceptive alarms, or tight overlap caps (`F4`: `592+768 > 1024 B`).

**Q15. When does adaptation produce measurable net benefit?**  
A15. `Stage E3`: when sparse->dense shift breaks fixed `M0` AND inquiry resolves ambiguity (`E11` `+0.0392` over `E00`, `+0.0117` synergy); otherwise NOT when `M2` is feasible (`Stage D` & `F2`).

**Q16. Does the benefit survive the strongest simple comparator?**  
A16. **NO on Principal Stage F (`Gate 6D = False`):** `fixed_plus_inquiry` (`M2_grouped_cow` + EDF + probe = `0.07375`) beats `CCOR_candidate` (`0.07759`) by `+5.20%` (`0` migrations!).

**Q17. Which failures remain unavoidable under the declared information contract?**  
A17. Unseen external off-lane revocations (`unseen_global_stale ~ 1109-1142` across `120` `T=500` episodes in `F2`) and Bayes error floor without paid external probes.

**Q18. Which prior FIREFLY findings remain independently supported?**  
A18. All Camp I–IV bounds (`Stage 0D`): VII `W07` thrash (`220.73` vs `84.87`) & `256/256` conservative conversion, X unified/typed parity, XI `compact_unified==FSP` parity, XI conflict-cliff non-organizational cause, and Fly cumulative vs local distinction.

**Q19. Which hypotheses failed or remain inconclusive?**  
A19. **Failed (`XII-R7` Gate `6D`)** and **bounded negative (`XII-R4`)**: dynamic `CCOR` switching did NOT clear net gain over `DEV`-selected `M2_grouped_cow + inquiry` under realistic migration/telemetry costs. Probe-precision threshold vs `3.0`-wrong risk remains open.

**Q20. What foundations are ready for future plasticity research?**  
A20. Frozen fixed-primitive contracts, dual-verified lossless/lossy migration invariants, `V_inf` viability guards, `2x2` org-vs-info factorial, and `5`-family cluster CIs — enabling future Camp V studies to isolate weight/transform changes cleanly without confounding organizational noise.
