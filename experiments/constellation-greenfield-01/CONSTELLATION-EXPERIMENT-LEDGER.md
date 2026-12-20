# CONSTELLATION · GREENFIELD I · CHRONOLOGICAL EXPERIMENT LEDGER

| Step | Script / Command | Result | Artifact |
|---|---|---|---|
| 1 | `python/c00_custody_and_populations.py` | Custody & population hashes pinned; unavailable `/mnt/data/` & live Plug recorded | `artifacts/c00_population_and_custody_manifest.json` |
| 2 | `python/cp_math_verification.py` | Initial dual sign bug caught at case 1 -> fixed -> **14/14 PASS** (`max gap 9.30e-16`) | `artifacts/cp_math_verification_results.json` |
| 3 | `python/stage_a_parity_and_structure.py` | Initial `depth_scale=1.0` vs `0.45` mismatch in `geometry.rs` discovered -> **0.0000 nDCG diff across all 4 pinned methods**; `C03/C04` AST+DAG + `C05` anchors | `artifacts/stage_a_parity_and_structure.json` |
| 4 | `python/stage_b_cooperation_observatory.py` | `H0-SCALE` `18/24` feasible (`QS15` 3-item Carathéodory witness); `GF2` `0/48 -> 48/48` -> `1.000` held-out; `C10` `R^2 = 0.3519` | `artifacts/stage_b_cooperation_observatory.json` |
| 5 | `python/stage_c_interaction_and_coupling.py` | `B7` (`0.6529`) > `B0 RRF-60` (`0.5990`) > `B1` (`0.4776`); `B6` overfits `H0-SCALE` (`0.6189`); SPD bounds verified | `artifacts/stage_c_and_e_results.json` |
| 6 | `cargo clippy --all-targets -- -D warnings` & `cargo test --release` | `0` Clippy warnings; `3/3` release tests pass; `constellation-harness` benchmark complete | `artifacts/stage_d_native_economics.json` |
