# EPISTEME · A003 — Negative Results & Scientific Boundaries

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`

## 1. Empirical Negative Results & Ablation Failures

1. **Forage Quarantine Ablation (`CFG_4_ABLATE_FORAGE_QUAR`):**
   Disabling `use_forage_quar` leaked **`26`** poisoned readings straight into `ACT-LAW`, collapsing unseen linear accuracy (`act_a1_l1: 0 -> 357`, `act_b_l1: 0 -> 292`, `act_a2_l1: 0 -> 357`), halving awakened A2 laws (`2 -> 1`), and preventing valid CREDIT graph construction (`built_ok = false`, `post_real_ok = false`).
2. **Baseline Budget Insufficiency (`CFG_0_A002_BASELINE`):**
   Under fixed budget `64` without `jesternomics-a002` shock budget escalation (`88`), `forage_spent` capped at `64`, leaving ACT-LAW with insufficient coverage across branches (`act_a1_l1 = 357`, `act_a2_l1 = 357`), even with `poison_leaked = 0`.
3. **Empty Court Ablation (`CFG_5_ABLATE_EMPTY_COURT`):**
   Without Jester-Echo-V2 Empty Court escalation, the organism failed to abstain on curved nonlinear world `EMPTY_COURT` (`x0^2 + 7*x1 + 19`), locking `empty_false_locks = 1` despite all 6 hypothesis-bank laws being false.
4. **Single-Placement Percept CBWA Limitation (`CFG_1_CBWA_PERCEPT_ONLY`):**
   Placing CBWA solely at Percept deduplicated sensor origins (`cbwa_percept_w = 4`) while leaving Court unverified (`cbwa_a_6v = 0`, `cbwa_strat_12v = 0`), failing `overall_pass`.
5. **Glasswing Vault Resurrection Recovery Window (`gw_a2_pm = 914`‰):**
   Even with Vault ON, abrupt Regime B -> A2 return still loses `~22 / 256` transient detection ticks before Vault restores the prior model (`234 / 256 = 914‰`), below `950‰` though above the `850‰` gate.

## 2. Scope & Coupling Qualifications (Red-Marker Review)

- **Decoupled Telemetry vs. Causal Loop:** `holonomia-a001` (`z256_localize_single_edge_forgery`), `apate` (`ap.track`), `jester_v2` (`jv2_question_value_eval`), and `anyonica-a001` (`ising_braid`) execute their live donor kernels within `run_episteme_config`, but operate on self-contained synthetic test episodes rather than gating the main `Epi_World` probe stream end-to-end. Only `jn2_shock_episode` directly alters an upstream parameter (`base_budget: 64 -> 88`), and `fl`/`al`/`phx`/`mim`/`cbwa`/`cl`/`ak`/`qm`/`eqm` form the primary causal pipeline.
- **Unannounced `qst-v3` Detector & `je2_worth_echo` Calibration:** In `epi_organism.odin`, `qst_detected_shift_tick = 32` is detected online by comparing `y_now` against `epi_world_eval_bin3(.REGIME_A, tick & 7)` alongside live `q3.step(&qst_tr, &qst_ch, u64(y_now))`, rather than extracting an internal change flag from `q3.Tracker`. Likewise, `je2_worth_echo` evaluates calibrated break-even arguments (`p=1, q=9/10, dmg=0 vs 800, cost_e=1`) alongside live `rc_fe` and `l1_e > 100` Empty-Court refusals.
- **Anamnesis History Inference Scope:** `hist_a=1, hist_b=2` are inferred from live Mimesis parity cosets (`par_a != par_b` via `mim.answer(ma)` and `mim.answer(mb)`) accompanied by live `ak.chain_init()` / `ak.state_init(&st_ak, 2)` initialization, which handles two distinct cosets cleanly but does not generalize automatically to `k > 2` arbitrary hidden regimes without full Anamnesis sequence indexing.
