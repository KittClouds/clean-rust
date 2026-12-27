# TEN-TILE-DRIVE-A001 · Live 10-Donor Integration Test Drive

- **Campaign:** `ten-tile-drive-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review Kind:** `ai_only_self_audit`
- **Live Unmodified Donor Roster (10/10 directly imported, zero stubs, zero edits to frozen packages):**
  1. `glasswing-phoenix-a001` (`PHX_WingV3`, `49,256 B`)
  2. `phantomwing-a003` (`pw4_compile_6wire`, `pw4_run_phase_and_lag_world`)
  3. `mimesis` (`Mind`, `Box`, `Mask`, `meet`, `face`)
  4. `blastema-a002` (`live`, `tissue_step`, `Genome`, `Tissue` + `nemesis`)
  5. `symphonia` (`Entrainment`, `entrain_init`, `entrain_predict`, `entrain_observe`)
  6. `proteus-a002` (`pr2_run_episode_cpu`, 10-gene Echo Arena)
  7. `stem-cell-a004` (`run_g0_to_g4_and_g8_g9`, `Pool4` `M6_RETAIN_K`)
  8. `yggdrasil` (`Aegis_Tables`, `op_protect`, `op_recover`, `tmr_encode/decode`, `Ygg_Chain`)
  9. `eye_10_quantum_mind` (`eqm_run_tile`)
  10. `cbwa-v2` (`cond_state_init`, `cond_add_xor`, `xor_gaussian_sat`, `count_models_with`, `cond_bind_shared_origin`, `cond_mark_nuisance`, `projected_world_count`)
- **Hygiene & Verification:**
  - Wrapper `src/*.odin` static scan: `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test`: **4/4 PASS** (`15.79 s`, `0` memory leaks)
  - Body binary (9 live donors): `ten_tile_drive_body.exe` (`3,623.09 ms`, `det_ok = true`, `origin_root = 0x055007388630dd70`)
  - Eye binary (live `eye_10_quantum_mind`): `ten_tile_drive_qmind.exe` (`0.12 ms`, `det_ok = true`)
  - Independent Python Oracle: `TEN_TILE_DRIVE_A001_ORACLE_OK = true` (`body_sha256 = f698c980ae0c5deacf5e4444c8fbe4343d52c1460154bd80188164502f00d6ab`, `eye_sha256 = 5afe0166ca55c5167cf9b6e8cff917a82d5f6153870cb343403f01652c7cd740`)

---

## Track T1 · `Glasswing-V3` × `Phantomwing-A003` × `Mimesis` (`status = 1`)

- **Glasswing Phoenix V3 (`49,256 B`, 8 fresh seeds `801..808`, `A 1536t → B 1536t → A 256t`):**
  - Converged World A1: **`945 pm` (`94.5%`)** · Converged World B: **`978 pm` (`97.8%`)**
  - Return-to-World-A Resurrection (first `256` ticks): **Vault ON = `853 pm` vs. Vault OFF = `748 pm` (`+10.5 pp`)** · `15` CUSUM alarms · **`7/8` full-world Ash-to-Phoenix recalls**.
- **Phantomwing-A003 (`V3.1`):**
  - 6-wire bent function `((a|b)^(c&d))^(e&f)` (`0xe1111eee1eee1eee`): **exact `0`-error recovery** from 75% sparse observation in **`494` ops**, AND **exact `0`-error recovery under 1-bit poison** in **`1,688` ops**.
  - Phase-flip streaming parity (`16` worlds): **`V4 = 926 pm`** vs. cumulative Walsh baseline **`522 pm` (`+40.4 pp`)**.
- **Mimesis Cross-Mind Reverse-Engineering (blind `Box` pokes only, zero internal access):**
  - `Mimesis → Phantomwing-A003` compiled circuit: **`sure = true`, `0` mistakes** in `2,765` pokes (`kind = FORMULAS`, `face = 0xa950b283f34d68f4`).
  - `Mimesis → Glasswing-V3` live converged readout (`bank_n = 12`, `6 in → 2 out`): **`sure = 2/2`, `0` mistakes** in `2,864` pokes (`kind = FORMULAS`, `face = 0x8b840a4e291bd684`).

---

## Track T2 · `Symphonia` × `Blastema-A002` × `Proteus-A002` (`status = 1`)

- **Blastema-A002 × Symphonia (8 periodic multi-habitat lives `dwell = 16 / 48` + 8 aperiodic controls):**
  - Periodic accuracy: `Plain = 884 pm` | **`Stem Self (.MOVED) = 932 pm (+4.8 pp)`** | `Blastema × Symphonia = 885 pm` (`lock16 = 3/8`).
  - Aperiodic negative control: `Plain = 881 pm` | `Blastema × Symphonia = 881 pm` (**`0/8` false locks**).
  - *Key negative/cross-tile finding:* Blastema's `.MOVED` rate integrator beat Symphonia's rigid phase-locker by `+4.7 pp` because Blastema's noisy `SIGNS` transition pulses suffer 1–3 tick reaction-lag jitter that breaks phase-cell locking `5/8` of the time.
- **Proteus-A002 10-Gene Echo Arena (`8` habitats × `4` seeds × `256` ticks, `13,120,436` ops):**
  - **`Champ (OURO_Y + SOFT_COURT_ASYM + AIRLOCK_2T + DUAL_VERIFY + FRUGAL_PRIOR) = 716 pm`** (`387` docks, `1,478` morphs, `0` vetoes) vs. `A001 Incumbent = 686 pm (+3.0 pp)`, `A1_Cheap = 498 pm (+21.8 pp)`, `A5_Random = 377 pm (+33.9 pp)`.

---

## Track T3 · `Stem-Cell-A004` × `Yggdrasil` (`status = 1`)

- **Stem-Cell-A004 Full Reversible Morphogenesis Suite:**
  - `N = 8`: `M0_OPEN = 5/8` vs. **`M6_RETAIN_K = 8/8`** · `N = 16` (`8×32 = 256` nodes): `M0_OPEN = 8/16` vs. **`M6_RETAIN_K = 16/16`**.
  - Graded Cooperation (`G3`): irreversible `M3_A003_SELECT = 2/4` vs. **`M6_RETAIN_K = 3/4`** · Reversible cycle (`G1`): `26 → 25 → 35` (`form = 36, diss = 1, verified_cycle = true`).
  - Conservation: `max_lerr = 0`, `neg_clamps = 0`, `stress_ovf = 0`, `wave_leaks = 0`.
- **Yggdrasil AEGIS on Live `N = 8` Stem-Cell Membrane Topology Words (`64` trials/weight):**
  - `1-flip = 1,000 pm` · `2-flip = 1,000 pm` · **`3-flip root = 1,000 pm` vs. 48-bit `TMR = 0 pm`** · `5-flip` beyond-guarantee stress: `0 pm` with **`22/64` honest `FLAG_BEYOND_GUARANTEE` flags**.
  - Receipt lineage chain: **`192/192` links verified exact** (`ygg_chain_ok = true`, `root = 0x...`).

---

## Track T4 · `Quantum Mind Eye` × `CBWA-V2` (`status = 1`)

- **Live `eye_10_quantum_mind` (`0.12 ms`, `det_ok = true`):** `all_ok = true`, `4/4` mandatory verdicts (`.Contested` on Peres–Mermin, `.False` on causal drift, signaling, hidden history), `pm_lift = true`, `specker_nolift = true`, `pm_cf_dual = 0.999999`, `cliff2q = 4`, `cliff3q = 1`, `tab_pm = 25/25`, `tab_ghz = 25/25`, `betti1 = 2`, `lossy_refused = true`, `inf_refused = true`.
- **Live `cbwa-v2` Independent Cross-Audit:** 5 consistent Peres–Mermin rows/cols = **`16` exact models** (`2^(9-5)`); adding 6th contextual column (`XOR = 1`) collapses to **`0` models (`xor_sat = false`)** — exact cross-agreement with Quantum Mind Eye and independent Python enumeration. Provenance integrity: shared-origin deduplication **`4 → 2`**, nuisance existential projection **`2 → 2`**.
