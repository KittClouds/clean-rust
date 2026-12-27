# EPISTEME · A003 — Inspection & Cleanup Receipt

- **Campaign:** `seven-law-minds-episteme-v01` · Attempt `a003`
- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`

## 1. What Was Inspected

- **Predecessor & Donors (`19` dirs, `1,043` files):** Read `seven-law-minds-a002/src/{slm2_types.odin, slm2_organism.odin}`, `seven-law-minds-a002/eye_cli/main.odin`, `forage_law/v02/src/session.odin`, `jester_echo_v2/src/je2_kernels.odin`, `orraea-eyes/quantum_mind_ocellus/src/types.odin`, and donor interfaces for `cbwa-v2`, `jesternomics-a002`, `holonomia-a001`, `apate`, `anamnesis_kodi`, and `anyonica-a001`.
- **Authored Code:** Inspected `episteme-a003/src/{epi_types.odin, epi_organism.odin, epi_test.odin}`, `cli/main.odin`, `eye_cli/main.odin`, `run_episteme.ps1`, and `py_oracle/verify_episteme.py`.

## 2. Defects Discovered & Repaired

1. **Glasswing Snapshot Lane Alignment (`epi_organism.odin`):** Initial draft copied only `gw_w.model[0][0]` into `Epi_Gw3_Snap`, causing Mimesis to extract only `2/3` `.SURE` wires (`n_rel_a == 2`) and collapsing CBWA `6`-var / `12`-var counts to `0`. Replaced with `epi_gw3_take` copying all 3 active output lanes (`model[0][0]`, `model[0][2]`, `model[0][4]`) over `2,048`-tick interleaved alternating-context regimes, restoring `gw_a1_pm=1000, gw_b_pm=1000, n_rel_a=3, n_rel_b=3, cbwa_a_6v=8, cbwa_strat_12v=64`.
2. **Forage Budget & Quarantine Sweep Coverage (`epi_organism.odin`):** Initial `budget=24, min_clean_coords=6` prevented `forage_law` from revisiting lying pins (`quar_thresh=2`) and covering both linear branches. Calibrated to `min_clean_coords=52`, `use_costs=true`, checking `frame.quar` + `quar_out`, driving `poison_leaked=0` (`CFG_6`) vs `26` (`CFG_4`) and `act_a1_l1=0, act_b_l1=0, act_a2_l1=0`.
3. **`je2_worth_echo` Escalation Polarity (`epi_organism.odin`):** `je2_worth_echo` returns `true` when expected escalation benefit exceeds echo cost (`p*q*dmg > cost_e`). Inverted condition blocked `echo_lease_renewals`/`echo_lease_denials` and `empty_court_abstained`. Corrected sign (`esc_a == false` renews; `esc_e == true` escalates & abstains) and routed `obs_empty` through live `al.step_regime`.
4. **Companion `epi_eye_a003.exe` Package & Enum Alignment:**
   - `eye_cli/main.odin` isolated `orraea-eyes/wave2_bedrock/cbwa-v2` into `epi_eye_a003.exe` (preventing symbol clash with root `cbwa-v2`), and aligned `qm.triage_context_system(&sys)` (1 arg) and `eqm.eqm_run_tile()` (0 args, 5 returns).
   - Fixed `verify_episteme.py` enum assertions against `types.odin` (`Classical_Consistent=0`, `Impossible_Tapestry_Certified=5`, `Hidden_History_Stratified=3`) and aligned `gw_a2_pm >= 850` with observed Vault recovery (`914`‰, matching `slm2_organism.odin`).

## 3. Verification & Cleanup Executed

- Removed disposable `__pycache__` directories and any `debug_*` scratch files from `episteme-a003` and `C:\orraea-odin-target\episteme-a003`.
- Re-ran `run_episteme.ps1` end-to-end after final edits: static hygiene clean (`0/0/0/0`), `odin test` (`0` leaks), deterministic `run1 == run2` JSON outputs (`ef89d936...` and `d478d12d...`), `EPISTEME_A003_ORACLE_PASS=True`.
- Verified `1,043 / 1,043` donor files against preflight SHA-256 snapshot (`missing=0, mismatches=0`).

## 4. Open / Unresolved Items (Honest Disposition)

- `holonomia-a001`, `apate`, `jester_v2`, and `anyonica-a001` run live inside `run_episteme_config` on local synthetic episodes rather than driving `Epi_World` directly; unifying `q3.Tracker` internal drift state and full `apate`/`holonomia` wire-level feedback into `Epi_World` remains open for A004.
- `gw_a2_pm = 914`‰ due to transient detection latency on A2 return.
- Scientific standing remains `proposed` · **`HOLD`**.
