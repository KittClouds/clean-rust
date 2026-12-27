# TILEWIRES-A003 (TileWires V3) — Mandatory Inspection & Cleanup Receipt

**Campaign:** `tilewires-v3-v01` · **Attempt:** `tilewires-a003`  
**Audit Standard:** Repository `AGENTS.md` Mandatory Preflight, Post-Implementation, Cleanup & Adversarial Self-Review  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Preflight Inspection

- Read actual source code of `tilewires/src/tw_axon.odin`, `tilewires/src/tw_chip.odin`, `tilewires-a002/src/tw2_phase_drc.odin`, `tw2_ablations.odin`, `tw2_endpoints.odin`, `tilewires-a002/build.ps1`, `gmn-a001/src/gmn_types.odin`, and `gmn-a001/src/gmn_pool.odin` before writing any V3 code.
- Confirmed V2's exact inheritance pattern (embedding `tw.TileChip`, `Tw2_Ep_Head` at offset 0, `-collection:kitsune=...`, and strict `0/0/0/0/0` static hygiene) and verified all 5 donor trees untouched.

## 2. Post-Implementation & Adversarial Self-Review — Defects Found & Repaired

1. **Missing `gmn` import in `tw3_endpoints_ablations.odin` (Severity: Low — Compile Error):**
   - *Finding:* First compile caught missing `import gmn "../../gmn-a001/src"` for `gmn.GMN_MAX_1D_CELLS` in `tw3_ablate_goo_relay`.
   - *Repair:* Added import; compiled cleanly under `-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`.
2. **Additive vs Dirichlet flat-top drive bug in `tw3_goo_bus.odin` (Severity: High — Real GOOnomics Physics Bug!):**
   - *Finding:* First unit test run caught `test_goo_clad_stealth_zero_scar_and_exact_lerr0` producing `573` scars instead of `0`! Tracing `tw3_goo_bus.odin:174` revealed `p.u[tx_idx] += amp` was piling `252` on top of residual `u[tx_idx]` on ticks `t = 1..7`, pushing `u[tx_idx] > 400 >= theta_write = 256` and violating `MYCELIUM-SIGNAL-A001`'s `W_DIRICHLET_252` ceiling-clamp law!
   - *Repair:* Replaced additive injection with true Dirichlet ceiling clamping (`if p.u[tx_idx] < amp { delta := amp - p.u[tx_idx]; p.u[tx_idx] = amp; p.ledger.e_tx_in += u64(delta) }`), preserving exact `lerr == 0` energy billing AND bringing active stealth scars cleanly to **`0`** (`8/8` delivered, `scars = 0`, `lerr = 0`)!
3. **Tick-vs-Recv ordering in `Tw3_Holonomia_Ep` verification (Severity: Medium — Telemetry Race):**
   - *Finding:* In `tw3_run`, `on_tick` executes in Phase 1 before `on_recv` in Phase 3, so checking `last_readback == stored_word` after a run compared tick `T`'s readback against tick `T`'s newly arrived word.
   - *Repair:* Added explicit in-tick self-verification counters (`readback_matches`, `readback_mismatches`) inside `tw3_hol_ep_tick` at the exact moment Wilson-loop readback executes; verified **`37` camouflage ticks with `0` readback mismatches**.
4. **Honest `v3_root` & synchronous-hop documentation:**
   - Documented clearly in [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/tilewires-a003/NEGATIVE-RESULTS.md) that per-hop physical transit runs synchronously per emission while embedding physical latency/crater depth into `pkt.ref_count` and bus telemetry.

## 3. Cleanup & Final Verification

- Verified zero binaries, `.pdb`, `.obj`, or scratch artifacts inside `Orraea-Odin/tilewires-a003/`; all build outputs live strictly under `C:\orraea-odin-target\tilewires-a003\`.
- Verified `5/5` frozen donor trees (`tilewires`, `tilewires-a002`, `chiralia-a001`, `holonomia-a001`, `gmn-a001`) have `0` modified files.
- Re-ran complete `build-tilewires-a003.ps1` after all repairs:
  - Inherited V1 regression: **`3/3` PASS** (`928.8 µs`)
  - Inherited V2 regression: **`5/5` PASS** (`5.14 ms`)
  - V3 unit tests (`-vet -warnings-as-errors`): **`8/8` PASS** (`38.60 ms`, `0` leaks)
  - Source hygiene (`src/*.odin`): **`0` floats, `0` `do`, `0` `/`, `0` `%`, `0` allocs**
  - Dual-run SHA-256 identity: `3438ee011b06ff994eefc8623731615f4d84fbcdb924d0ed4e75e7ab2902874c` (`0.030–0.032 s/run`)
  - Independent Python oracle: **ALL CHECKS PASSED (`0` mismatches)**

## 4. Open / Unresolved Boundaries

1. True asynchronous multi-tick coupling of `CHIRALIA` detour latency (`+d`) and `GOO` relay latency directly into `tw.TileChip`'s delay pipe (`tilewires-a004`).
2. Adding a bit-packed `128 B` `Planes32` binary chiral bus option alongside `Wire_Grid64` for ultra-compact creature wiring.
3. Qualification remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
