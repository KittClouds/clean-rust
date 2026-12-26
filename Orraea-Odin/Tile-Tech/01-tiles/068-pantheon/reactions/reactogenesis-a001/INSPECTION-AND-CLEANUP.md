# PANTHEON · REACTOGENESIS-a001 · Mandatory Inspection & Cleanup Receipt

**Campaign:** `pantheon-reactogenesis-a001`  
**Policy:** `AGENTS.md` Mandatory · Inspect & Clean Up  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. What Was Inspected

- **NEMESIS Source & Tests:** Read actual source of `nemesis/README.md`, `nemesis/src/{types,machine,arena}.odin`, `nemesis/cli/hunt.odin`, `nemesis/tests/nemesis_test.odin`; executed `odin test nemesis/tests` (`9/9` PASS in `8.39 ms`).
- **All 14 Frozen Donor Trees:** Inspected real `.odin` implementations of `walshveil`, `cap-frozen`, `kintsugi-fano`, `palindromia`, `qst-v3`, `jester_v2`, `synaptogenesis-frozen`, `janus`, `glasswing-tempest-a002`, `axon_tile`, `dendrite_axon`, `credit`, `cbwa-v2`, and `nemesis`; locked 90-file SHA-256 baseline prior to build.
- **REACTOGENESIS Source & Raw Outputs:** Audited `rg_types.odin`, `rg_nemesis.odin`, `rg_arenas.odin`, `main.odin`, `tests/rg_test.odin`, `oracles/verify_reactogenesis.py`, and every single discovered program expression `R*`.

## 2. Defects Discovered & Repaired

1. **First-Pass Memoryless Regime-Label Shortcuts (Adversarial Self-Review Catch!):** Initial `run1` revealed `RX4` (`1 - b`), `RX6` (`0 - b`), and `RX7` (`2 - b`) could be solved in 1 memoryless step without temporal integration because `b_t` separated regimes cleanly on tick 1. **Repaired:** Hardened all 7 arenas with realistic single-tick noise, identical marginal distributions across stable laws vs 5–8 tick transient decoys (`RX4`, `RX7`), and strong multi-organ / stateful 4-tick dwell `R0` baselines.
2. **Odin Reserved Keyword & Struct Alignment:** Renamed local variable `foreign -> other_sh`, fixed `Cap_Model` zero-init and `pal.Planes` explicit literal type, and packed `RG_Receipt_64` to exact zero-padding `64 B` (`#align(64)`).

## 3. Re-Run & Verification After Final State

- Clean build (`546,816 B`, SHA-256 `9df8a5ca28f1411222c8c9f55cae1a2d0943a73b0ada71a2a8342eaf792db52d`) with `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`.
- `odin test`: **4/4 PASS** (`276.6 ms`, `0` memory leaks, all 14 donors verified live).
- Dual-pass determinism: `run1 == run2` bit-exact (`ROOT = 0ffbde9428b0d481`, `cbwa_crystal_ok = true`, `144 B`).
- Independent Python Oracle (`verify_reactogenesis.py`): **ALL PASS** (`0` floats, `0` `do`, `8/8` bit-exact trace replays, `90/90` donor files unchanged `0/0/0`).

## 4. What Remains Unresolved (Honest Disclosure)

- 2D 3-step depth tax vs 1D `a - b` on `RX5`/`RX6` (RG-NR-01), negative static `R0` baselines and single-input 2D exploitation on `RX2`/`RX5` (RG-NR-02), and open-loop precomputed candidate scoring vs full closed-loop Top-64 organ re-evaluation (RG-NR-04). Review status is `ai_only_self_audit`; qualification remains **`HOLD`**.
