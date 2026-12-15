# ROLE-BINDING-LOCALIZATION-ATLAS · `fpi-00-frozen-plastic-interface-v03` (`Expedition 01`)

Exposed diagnostic localization over the `v02` `RoleSwap_G4` corpus (`48` prompts per split across `DEV_TRAIN`, `DEV_TUNE`, `DEV_SENSOR_TEST`), preserving the original `0.5000` failure while separating 3-class correspondence from binary `MATCH vs SWAP`:

| Surface | 3-Class (`MATCH/SWAP/MISMATCH`) Tune → Test | Test Per-Class Recall `[M, S, Mis]` | Binary `MATCH vs SWAP` Tune → Test |
|---|---|---|---|
| `Sensor_L14Q_L15Q` | `0.8333 → 0.5000` | `[0.0, 1.0, 0.5]` | `0.7812 → 0.5000` |
| `Sensor_L14Q` | `0.8750 → 0.4583` | `[0.0, 1.0, 0.375]` | `0.7812 → 0.5000` |
| `Sensor_L15Q` | `0.7500 → 0.5417` | `[0.0, 0.9375, 0.6875]` | `0.6875 → 0.5000` |
| `Sensor_M_final` | `0.3542 → 0.4375` | `[0.75, 0.5625, 0.0]` | `0.5625 → 0.6875` |

**Localization Interpretation (Causal Hypotheses Only):** `Sensor_M_final` stays near `0.50` even on binary `MATCH vs SWAP`, while query-span `Sensor_L14Q` & `Sensor_L14Q_L15Q` score `0.833–0.875` on `DEV_TUNE` (prose Template 2) yet collapse to `0.5000` on `DEV_SENSOR_TEST` (slash Template 3, with `SWAP` vs `MATCH` binary also degrading sharply). Because `v02` `Template 3` confounded unseen slash syntax with unseen `Ivor/Juna/Kestrel` lexemes and excluded explicit `Observation`-span (`L14O`/`L15O`) features, Expeditions 02–05 test all candidate hypotheses cleanly on fresh orthogonal `DEV_R` counterfactuals.
