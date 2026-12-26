# INSPECTION AND CLEANUP · `ophidian-articulus-v-a002`

## What Was Inspected (Preflight & Post-Implementation)

- Read full `a002` commission specification (64,798 chars), all `a001` source files (`op_types.odin`, `op_anatomy.odin`, `op_eden.odin`, `op_organism.odin`, `op_tournament.odin`, `cli/main.odin`), `ARTIFACT-MANIFEST.json`, `CUSTODY-BASELINE.json`, `WORKBENCH-RECEIPT-OPHIDIAN-V-A001.json`, live R02/Rooms records, `tilewires/src/{tw_axon,tw_chip}.odin`, `tilewires-a002/src/{tw2_endpoints,tw2_phase_drc,tw2_ablations}.odin`, `cap-frozen/src/{cap_types,cap_kernels}.odin`, and `hephaestus/src/{h_dispatch,h_types,h_cpu_ref}.odin`.
- Verified `a001` manifest (`19/19 OK`), donor custody (`59/59 OK`), and live R02 readback of predecessor records.
- Replayed frozen `ophidian_articulus_v_a001.exe` read-only at both `n_lives=512` (`7849d5896e2e813a`) and `n_lives=4096` (`dac2ed80aae40440`).

## Defects Discovered & Repaired

1. **`a001` Stage C reduced-model & `ev.x_bit` shortcut:** Built `Live_Body` executing real `Tw2_Walsh_Ep` (`wv.fwht_column`) + `Tw2_Cap_Ep` (`cap.cap_pred`/`cap_observe_online`) + `chip.pipes[0]` CRC32 delay queue across uninterrupted 4,096-tick lifetimes. Sender reads only its own `walsh_ep.samples`; receiver decodes only CRC-verified delivered packets.
2. **`a001` `CUM_MEAN` 1× vs `EMA_Q12` 16× scale mismatch:** Unified both onto exact `S = 16` (`Q4`) with zero-division exact half-away-from-zero rounding (`max_abs_err = 0` vs Python oracle).
3. **`a001` asymmetric probe windows (1t vs 8t):** Built shared probe executor across `L ∈ {1, 8, 32}` for `V1..V8`.
4. **`a001` `bloom_disc` visitation-only metric:** Added 3-stage `T_v` / `T_r` / `T_a` + sustained dwell (64t) + 7 outcome classifications + right-censored RMST latencies.
5. **Pointer-safety bug caught pre-run in `live_body_copy`:** Copying `Live_Body` by value would leave `chip.tiles[i].user` pointing to source struct; added `live_body_copy` rebinding both endpoint pointers (verified by `T10_SHAM == T0_NONE` on `N1`).
6. **Hygiene regex false positive on import paths:** Updated `build.ps1` to strip double-quoted literals before checking `/`; final `src/*.odin` scan reported `float_hits=0 do_hits=0 div_hits=0 mod_hits=0`.
7. **`a001` `run1` vs `run2` CLI flag note:** Discovered `run1` used `n_lives=512` and `run2` used `n_lives=4096` (flag requires `--lives=N`, not `--lives N`).
8. **Static `V5` `tau=192` resonance:** Verified via dev sweep across `E1(257)+E2+E3+E7`; `tau=256` beat `tau=192` on both `R1` and `N1`.

## Adversarial Self-Review & Unresolved Limitations

- **`tw2_ep_walsh` 1-bin emission limit:** Documented bounded adapter (`samples[last_idx]` packed by sender node 0 after real `wv.fwht_column` + CRC verify).
- **`Tw2_Cap_Ep` 1-shot overwrite variance:** Preserved honestly as real donor behavior (explains both `+59,026` jump on clean `H7` and `-39,653` loss on corrupted `H1`).
- **`H8R_EXILE_RECON` custody limit:** Authored in same workspace (not external enclave); frozen strictly via `CANDIDATE-FREEZE.json` before `--with-h8r` execution.
- **`G0` GPU backend:** `NOT_APPLICABLE_WITH_JUSTIFICATION` (no compatible shader kernel in `hephaestus/src/`).
- **Qualification:** **`HOLD`** · `ai_only_self_audit`.
- **Disposable files:** Scratch extraction under artifact directory only; zero clutter inside `ophidian-articulus-v-a002/` or donor roots.
