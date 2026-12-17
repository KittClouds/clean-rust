# GF-07 negative organ bank · V01

| Counterexample organ | Mechanism it falsifies | Banked control |
|---|---|---|
| Fragmentation/total-bytes | Maximum interval-run count alone predicts best storage | GF02 H-II-02 paired family: max runs 137/11; medians 41,888/40,880 bytes. |
| Star vs chain | Narrow-chain representation is universally smaller | GF02 star medians: chain 4,198,400 vs interval 81,920 bytes; three chain refusals. |
| Query energy vs direct scan | Fewer acquired coordinates guarantees faster query | GF04 exact scan 0.337 ms vs query-energy loop median 1.768 ms on measured workload. |
| Isotropic population | Progressive bounds always eliminate work | GF04 all nonzero STRESS queries refined all 64 boxes. |
| Query mismatch | Common factor can be used for arbitrary consumers | Fresh GF07 generation 1 refused factor and exactly fell back. |
| Distinct residual identity | Equal marginals permit cancellation | GF06 control refused identity mismatch; same residual was 0 vs marginal 30. |
| Cyclic input | GF06 DAG-specific loader silently accepts general graph | Fresh cycle fixture was rejected with `cycle in declared DAG`. |
| Capacity/refill | Anchored reserve remains complete under all updates | GF05R M=10 caused 22 refills; arbitrary future reacquisition remains open. |
| Selector proxy | Lower edit count necessarily reduces decision regret | GF05 selector had partial predictor improvement but material held-out error/regret. |
| Timing instability | Common-factor arithmetic has a stable speed advantage | GF06 historical 3/5 vs GF07 replay 0/5 stage-sum wins. |

Keep each control's source, seed/population, refusal semantics and exact arithmetic with the referenced receipts. These are falsification instruments, not negative findings about unobserved real populations.
