# ONTOLOGY-AND-DEFERRAL-ATLAS · Stage C5 (`U4` Ontology Support × Ambiguity Deferral)

Selected on `AG_DEV_SELECT` (`U4(RF0)` oracle OOO AP = `0.4811`, `U4(RF0+RF1)` oracle OOO AP = `0.5364`, using `RF0+RF1`):

| Arm | U4 | Defer (`bp<0.40`) | Typed Pred | Joint TP | Deferred | Strict Joint P | Emitted Typed P | Joint F1 | OOO TP/Pred | Nominal Mis-typed | NonEnt FP Typed |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `OA00_U4_OFF__DEF_OFF` | Off | Off | 1649 | 441 | 0 | 0.2674 | 0.2674 | 0.2635 | 0/0 | 49 | 867 |
| `OA01_U4_OFF__DEF_ON` | Off | On | 1271 | 392 | 378 | 0.2377 | 0.3084 | 0.2342 | 0/0 | 44 | 632 |
| `OA10_U4_ON__DEF_OFF` | On | Off | 1515 | 434 | 0 | 0.2865 | 0.2865 | 0.2702 | 23/157 | 46 | 746 |
| `OA11_U4_ON__DEF_ON` | On | On | 1189 | 386 | 326 | 0.2548 | 0.3246 | 0.2403 | 23/157 | 42 | 558 |
