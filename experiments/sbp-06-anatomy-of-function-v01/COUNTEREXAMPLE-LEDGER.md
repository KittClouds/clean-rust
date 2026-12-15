# Counterexample & Negative-Result Ledger (`SBP-06`)

| ID | Phenomenon / Claim Tested | Measured Evidence |
|---|---|---|
| `S6-CE1` | Passive equivalence collapses under intervention (`C3-02`) | `A1`: `C_passive` has `2` classes, yet adding `COND_FLIP_X_IF_A` expands to `4` classes without probing `a` directly (witness `('COND_FLIP_X_IF_A', 'READ_X')`). |
| `S6-CE2` | Payload equality hides authority divergence & stale resurrection risk | `A2`: `44` reachable states collapse to `18` read-only classes and expand to `31` controlled classes; naive payload-only fails authority (`0` silent resurrections only when invalidation fence/epochs kept). |
| `S6-CE3` | Static-sufficient snapshot fails dynamic update closure (`C3-03`) | `A3`: `01 ~ 10` on `READ_SUM` (`3` classes), yet static sum representation suffers `0.25` closure error under `SHIFT_APP_0` unless `1`-bit `newest_bit` added (`4` classes, `0` errors). |
| `S6-CE4` | Unknowable distinction caps accuracy at `~0.50` (`C3-06`) | `A4`: `learned_nuisance_public = 0.4921`; `Stage C R3` `H2 = 0.5038` (vs `H4 Oracle = 1.0000`). Deferral gives `0.0` coverage and `None` cond risk. |
| `S6-CE5` | Full capability expansion eliminates compression savings (`C3-04`) | `A5`: `F5_full_universe` hits `+0.00%` (`193 B == 193 B`), failing the `20%` gate cleanly once all distinctions become required. |
| `S6-CE6` | Excellent reconstruction coexists with catastrophic capability loss | `B2`: `B2_ordinary_svd_r4` achieves `Recon Err = 0.1448` yet `Protected Err = 1.0000` on low-variance decisive `K_P`. |
| `S6-CE7` | Direct functional snapshot fails outside/rotated queries (`C3-05` challenge) | `B1_direct_snap_k2` scores `Prot Err = 0.0000`, yet `Outside Err = 1.0000` & `Rotated Err = 0.7071` (beaten by `B5_int8 = 0.0340`). |
| `S6-CE8` | High-rank snapshot loses functional economy vs Full `M` | `B1b_direct_snap_k16_highrank` consumes `5120 B` persistent vs `4096 B` Full `M` (`-25.0%` loss!). |
| `S6-CE9` | Indistinguishable matrix twins share identical `Y = M U` | Exact twin $M' = M + v w^\top$ ($w \perp U$) gives snapshot diff `1.33e-15` vs unprotected difference `17.1639`. |
| `S6-CE10` | Greedy 1-step feature selection fails multi-step intervention sufficiency | `Stage C R1`: `H3_1Step_Feature_Select_48B` stalls at `0.8019` (`closure_err = 0.2021`), beaten by `H2_Public_Quotient_36B` (`0.9990`). |
