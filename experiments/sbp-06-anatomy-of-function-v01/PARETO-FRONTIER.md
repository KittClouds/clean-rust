# Resource & Functional Pareto Frontier (`SBP-06`)

## Exact Finite Quotient Frontier (`Stage A5` vs Scoped Packed Baseline)
- `F1_parity` (`N=2`, `1` bit min state): `9 B` all-in vs `65 B` packed (`+86.15%`, `passes_20pct = True`).
- `F5_full_universe` (`N=16`, `4` bits min state): `193 B` all-in vs `193 B` packed (`+0.00%`, `passes_20pct = False` — zero gain once full universe distinguishes every state).

## Linear Geometry Frontier (`Stage B`, `d=32`, `R1_lowvar_decisive`)
- Scoped protected axis Winner: `B1_direct_snap_k2` (`528 B` pers, `656 B` peak, `+87.1%` vs `4,096 B` Full `M`, `Prot Err = 0.0000`).
- Generalist Rotation / Outside Winner: `B5_int8_quantized` (`1,152 B` pers, `1,408 B` peak, `Outside Err = 0.0340`, `Rotated Err = 0.0341`).
- High-Rank Economy Counterexample (`B1b_direct_snap_k16_highrank`): `5120 B` exceeds `Full M` (`4,096 B`)!

## Public State Discovery Frontier (`Stage C`, `R1_Public_MultiStep_2of6`)
- Winner: `H2_Public_Quotient_36B` (`36 B` pers, `96 B` peak, `+87.5%` reduction vs `288 B` `H0_Full_Public_History_288B`, `Eval Acc = 0.9990` vs `H0 = 0.6496` and `H3 = 0.8019`).
