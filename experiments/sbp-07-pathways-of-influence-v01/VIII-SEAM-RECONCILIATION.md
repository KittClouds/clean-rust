# FIREFLY VIII Seam Reconciliation (`SBP-07 Stage 0A & 0B`)

Historical `SBP-06` artifacts remain completely unmodified (`STAGE-A2-AUTHORITY-TRANSITIONS.json` SHA-256 = `34e8b7b707caf62db25a237de75e48d36a22af81f14bf6522770b01fcfa3f47b`).

## 0A. Authority Epoch Saturation Fix
- **Reproduced in `SBP-06` (`44` states / `396` edges):** `16` epoch-2 `REISSUE` transitions, of which **`4`** moved `SUP_EVICT`/`RETRACTED` at `epoch=2` back to `CURRENT` with epoch still `2` (`min(2, ep + 1)` clamping defect).
- **Repaired in `SBP-07`:** Rejecting `REISSUE` at epoch ceiling (`REJECT_EPOCH_EXHAUSTED`) over `44` reachable states eliminates ALL invalid epoch-2 commits (`0`) and preserves `0` silent stale resurrections (`read_classes = 18`, `full_classes = 43`, independent trace = `True`). **Stage D is cleanly UNLOCKED.**

## 0B. Comparator Repairs
- Direct bit-packed arithmetic parity uses `1 B` persistent (`0 B` LUT) vs `3 B` table-backed.
- Equipping `H0` replay with equivalent quotient decoding raises accuracy from raw `0.8250` to `1.0000` (matching `H1 = 1.0000` without false `H2` dominance).
