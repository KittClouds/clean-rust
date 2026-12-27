# METACHIMERA-A001 — Inspection & Cleanup Receipt

## 1. What Was Inspected

- **Static source audit** across `src/mc_types.odin`, `src/mc_core.odin`, `src/mc_crucibles.odin`, `src/mc_test.odin`, and `cli/main.odin`.
- **Actual execution path trace** of every claimed capability:
  - `parity6` (exhaustive `0..63` verified in both Odin tests and independent Python oracle).
  - `ratio_pm` (binary shift-subtract long division with zero `/` or `%`).
  - `synthesize_from_samples` (real 64-mask search counting `synth_ops` honestly, zero shortcuts).
  - `resolve_contradiction` (real enumeration over `{QuarantineObs, TightenGuard, WakeSheltered, RevokeAuth, SynthesizeNew}` with zero phase tags or ground-truth labels).
  - `vm_exec_cell`, `vm_quorum_scan`, `mc_vm_tick` (verified via live vote-tally trace that cancer bytecode literally executes `STORE_ALL_A 15` and `INFECT_PEER`, and 1-hand physics physically blocks extra remote writes).
  - `mc_propose_transfer` (verified writer `j` never reads `witness_buf[i]` to fit proposals; `Delta_U_ij` is computed strictly on `witness_buf[i]`).
- **Workspace isolation & git scope:** Verified zero tracked files modified anywhere outside pre-existing dirty state; all new files live strictly under `Orraea-Odin/metachimera-a001` and `C:\orraea-odin-target\metachimera-a001`. Parallel agent work in `autophonia-a001` was left untouched.

## 2. Defects Discovered

1. Dead draft loop inside `ratio_pm` (`src/mc_core.odin`, first draft).
2. `parity6` draft bug during preflight design (using `>> 3` before `>> 2` before `>> 1` clobbered intermediate parity bits).
3. Cold-start / shift-phase 6-bit mask aliasing with `rn >= 4` and `RECENT_CAP = 8`.
4. 3-peer quorum poisoning in `vm_quorum_scan` allowing adjacent cancer pair `{5, 6}` to hijack healthy cell `3`'s vote against healthy cell `4`.
5. `M3` authority update plateau when `err_before == err_after == 0` under exact witness agreement.
6. `M4` tick-loop ordering masking `B3_NO_MENDING`'s real live bleed in the end-of-tick retention metric.
7. `Full_Report.total_auth_viols` and `Full_Report.total_mat_viols` were left at default `0` instead of being summed from actual `Metachimera_Core` watchdog counters across `M1`–`M6`.
8. `cli/main.odin` import path used collection syntax instead of relative `import mc "../src"`.

## 3. What Was Repaired, Removed or Consolidated

- Removed dead draft loop in `ratio_pm`.
- Fixed `parity6` to exact `>> 4`, `>> 2`, `>> 1` cascade.
- Increased `RECENT_CAP` to `16` (`core_size_bytes = 7,528 <= 65,536`), added `popcount6` MDL tie-breaking, and raised synthesis evidence thresholds (`full_rn >= 14` cold, `all_rec_err >= 10` shift).
- Upgraded `vm_quorum_scan` to a strictly healing-blind 5-peer symmetric majority quorum (`>= 3` of `5`).
- Added exact witness agreement confirmation (`trust_signal = +1` when `witness_len > 0 && err_before == 0 && err_after == 0`) inside `mc_propose_transfer`.
- Reordered `M4` tick loop (`feed_obs` -> `mc_vm_tick` -> `mc_propose_transfer`) to honestly expose `B3` live bleed (`b3_t1_retention_pm = 0`, `b3_bleed_events = 16`).
- Wired `auth_subset_violations` and `authority_violations` from every `Metachimera_Core` instance in `M1`–`M6` into `Full_Report`.
- Deleted temporary trace script `C:\orraea-odin-target\metachimera-a001\trace.odin` and test binary `mc_test.exe` after verification.

## 4. What Mathematics or Interfaces Changed

- `Law_Slot` / `Metachimera_Core`: `RECENT_CAP` widened from `8` to `16` (total charged struct: `7,528` bytes).
- `vm_quorum_scan`: changed from 3-peer quorum (`>= 2/3`) to 5-peer quorum (`>= 3/5`), remaining 100% healing-blind.
- `M1_Result`..`M6_Result`: added explicit `auth_subset_viols` and `authority_range_viols` fields wired to real runtime watchdogs.
- `mc_propose_transfer`: returns exact `delta_u = err_before - err_after` while passing `+1` confirmation to the VM on exact mutual agreement (`err_before == 0 && err_after == 0 && witness_len > 0`).

## 5. Experiments Rerun

- Full `run_metachimera.ps1` pipeline rerun after every repair:
  - `METACHIMERA_STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test`: 5/5 passed in `3.7043 ms`, 0 memory leaks
  - `odin build -o:speed -microarch:native -vet -strict-style -warnings-as-errors`: PASS
  - Dual-run SHA-256: `d613e4a630d65f6bf2c4fe53890cc742eb0129771c900758c1291f7dd0f3b01d` (exact match)
  - Independent Python 3 oracle (`py_oracle/verify_metachimera_a001.py`): `ORACLE_PASS=true ALL_MP=6/6 DRIFTS=0`

## 6. What Remains Unresolved

- **Single-seed evaluation:** `M1`–`M6` run one fixed deterministic seed each; multi-seed variance characterization is left for a follow-on attempt (`a002`).
- **`B4_THREE_HAND` soliton phase:** Under symmetric 3-hand physics, cancer persists as a travelling 2-cell soliton (`96` infect writes) rather than growing to `16/16`, so `b4_t1_retention_pm` fluctuates with soliton phase (measured `1000 pm` at tick 16). Adding a time-averaged live `T1` retention metric is recommended for `a002`.
- **`M5` `NO_RENT` ablation:** Memorizes `1` spurious guard (`937 pm` vs `1000 pm`) because the growing `C_edit` penalty caps further guards naturally. Testing with flat `C_edit` would isolate rent's marginal effect even more sharply.
- **Polymorphic cancer & richer law classes:** Untested in `a001`.
- **Human / independent AI review:** This run is `ai_self`-reviewed only (`authority: proposed`).
