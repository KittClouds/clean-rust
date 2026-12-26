# PREDECESSOR RECONCILIATION · `ophidian-articulus-v-a001`

## Custody Verification (`REC-01`)

- **Predecessor root:** `C:\code land\clean-rust\Orraea-Odin\ophidian-articulus-v-a001\` (0 mutations)
- **`ARTIFACT-MANIFEST.json`:** **19/19** exact byte-length and SHA-256 matches
- **Binary:** `ophidian_articulus_v_a001.exe` (`484,352` B, `ae10ebd507f4f427bcde65fff0421796bb63c5d92367389f11800d567f2b6fe`)
- **Frozen donor roots:** **59/59** files across 9 roots (`tilewires` 5, `tilewires-a002` 4, `cap-frozen` 4, `walshveil` 12, `liquid_transducer-a003` 4, `credit` 4, `janus` 3, `cbwa-v2` 19, `kitsune-fst` 4) — 0 mismatches
- **ORRÆNIX R02 records:** verified live via `website-agent.json`:
  - Library: `research:run:ophidian-articulus-v-a001:a001:e4519d855464d56e6a81` @ `r-lib-e4519d855464d56e6a810d459be53ca4a80f5ad8b0e00b15d9996400c1f145a7-0` (`50497b14...`)
  - Notebook: `research-run-ophidian-articulus-v-a001-soma-a001` @ `r-orraenix-596e0968...` (`6fa250c3...`)
  - Evidence Ledger: `evidence-ledger-ophidian-articulus-v-a001-soma` @ `r-room-47abcafd...`
  - Discovery Atlas: `discovery-atlas-ophidian-epistemic-viscosity-twin-dissociation` @ `r-room-d28165ce...`

## Historical Replay Check

- `run1/ophidian_results.json` (`n_lives=512`, `536,870,912` ticks) → `final_chain_root = 7849d5896e2e813a`. Replayed read-only → **EXACT MATCH** (`7849d5896e2e813a`, 5,283 ms).
- `run2/ophidian_results.json` (`n_lives=4096`, `4,294,967,296` ticks) → `final_chain_root = dac2ed80aae40440`. Replayed read-only with `--lives=4096` → **EXACT MATCH** (`dac2ed80aae40440`, 25,522 ms).
- **Archaeological note:** `run1` and `run2` inside `a001` target root used different `--lives` flags (512 vs 4096); CLI flag parsing required `--lives=4096` (with `=`), not `--lives 4096`.

## Identified Discrepancies Repaired in A002

1. **Reduced-model Stage C (`REC-02`):** `a001` used `cnt_a/cnt_b/cnt_ab[16]i8` tables instead of continuous live `Tw2_Walsh_Ep` + `Tw2_Cap_Ep`.
2. **Evaluator wire shortcut (`REC-03`):** `a001` Stage A set `got_x := ev.x_bit` when `wire_connected && emitted > 0`, and Stage C set `got_x := 0 if s.coop_severed else ev.x_bit`.
3. **Estimator scale mismatch (`REC-04`):** `CUM_MEAN` stored `1×` utility (`~[-10..+99]`), whereas `EMA_Q12` stored `16×` (`Q4`). Adding identical `ucb_bonus_q4` / `fresh` made exploration bonuses **16× stronger** on `CUM_MEAN`.
4. **Probe-window confound (`REC-05`):** `V3/V4` used 1-tick checks (`(t & 7) == 0`), while `V5/V6/V7` committed to `OP_PROBE_LEN = 8`-tick windows.
5. **Visitation-only discovery (`REC-07`):** `bloom_disc` recorded first execution of `REL_B`, not recognition or sustained adoption.
6. **Scheduled `tau=192` alignment (`REC-10`):** `V5_FIXED_VISC` used `tau=192` matching `H7_SEASONS` period `192`.
7. **Deferred causal replay (`REC-08`):** `S0..S6` matched-schedule replay was unexecuted in `a001`.
