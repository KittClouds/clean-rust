# CHRONOSPINDLE a001 Hillclimb Log (Tag: Tempest)

Every intermediate iteration is archived verbatim alongside honest dispositions.

## `a001` Core Rungs

| Rung | Change | Outcome | Disposition |
| --- | --- | --- | --- |
| `iter1` (`results_cs_iter1.csv`) | Initial complete 4-wing Odin build (`10,240 B`, `float=do=bright=0`, `5/5` tests, `Cold-H` `0x00020500`, `ORACLE_VERNALIS=0/665`). | `12/19` rows green. Caught 3 root causes: (1) `cs_lut6_stream` `m1_budget=1500` over `4096` ticks never completed Phase 0 (only ~`1024` consecutive disambiguated pairs occur), leaving `lut_bits=0` in `10B`, `10C`, `W11`, `W13`, `W14`; (2) `cs_veil_sym_control_factor` reused reciprocal alternating `u, v` starting from `best_c`, accidentally scoring `32/32` on disjoint W1B; (3) Track-B test used equal-50/50 coin-vs-coin noise (`161/500`) instead of active `3-XOR` slot vs wrong sheltered candidate. | DIAGNOSED |
| `iter2` (`results_cs_iter2.csv`, final `CHRONOSPINDLE-A001-RESULTS.csv`) | (1) Stream `8192` ticks with `m1_budget=1024` (zero raw buffer); (2) switch `cs_veil_sym_control_factor` to true symmetric power iteration `v <- (K + K^T) v`; (3) test Track-B active `3-XOR` anti-ping-pong (`0/500`) AND preserve coin-vs-coin Type-I diagnostic (`161/500`) as separate `aux` field. | **`19/19` rows green (`all_gates_ok = true`)**, `100.00%` open-loop rollouts across `W2`, `W3`, `10B`, `10C`, `W4B`, `W6`, `W11`, `W14`. `W1B` `32/32` vs sym ctrl `1/32`. `W14` wake `8.56` mean ticks. `Trial 3` `16/16` (`0` Residual Censorship). | **ADOPTED (FINAL `a001`)** |

## `v2/` Beyond-Scope Exploratory Rungs (Isolated Directory)

| Rung | Experiment | Outcome | Disposition |
| --- | --- | --- | --- |
| `v2-iter1` | `V2-A` `3,840 B` lag-conditioned diff parity, `V2-B` seed-only unmasked `A_al` Chrysalis, `V2-C` `56 B` `GF(2)` unimodular untangler, `V2-D` double-window Vernalis guard. | `V2-A1/A2/A3`: `32/32` (`16,352/16,352`), `32/32`, `32/32`. `V2-C`: `32/32` (`252->32`), `32/32` bus acks. `V2-D`: `177->0/500` false wakes (`500/500` true wakes). `V2-B`: only `1/16` (`S=3, S=4`) because `M1c[bridge]` cancelled on opposite-sign overlaps. | PARTIAL (`V2-B` diagnosed) |
| `v2-iter2` | `V2-B` raw signed `A = K_cov + K_cov^T` row peak matching with `min_in > max_out`. | `V2-B` dropped to `0/16` because centered `K_cov` injects negative cross-terms and bridge nodes have `2x` diagonal. | **REJECTED / REVERTED** |
| `v2-iter3` | `V2-B` **Pure-Integer Uncentered Rank-1 Matching Pursuit** on `B = K_pair + K_pair^T` (`alpha = floor((u^T B_res u) / 9)`). | `V2-B`: **`S=3: 16/16` (`+16` vs `a001` `0/16`), `S=4: 13/16` (`+13` vs `a001` `0/16`)**. Post-MP `UWR` negative control stayed `0/16`. | **ADOPTED (`v2` final)** |
