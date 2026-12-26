# Frozen Python Copies — Seeker, Uni, Fang of Victory, and Victy

- **Status:** `FROZEN_SNAPSHOT` (read-only Python mirrors; `attrib +R` applied to `seeker/`, `fang/`, `uni/`, `victy/`)
- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `frozen-python-seeker-uni-fang-victy-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Zero-float hygiene:** `float_hits=0`, `sibling_tile_imports=0`, stdlib only (no NumPy/SciPy/Torch/`random`)
- **Ocellus ABI slots used:** `0` (`Cold-H` ABI `0x00020500`)
- **Immutable Mother SHA-256:** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`
- **Matured `D_ESH` `Cold-H` Capsule SHA-256:** `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`

## Packages (Strictly Isolated, Mirroring Frozen Odin Sources)

- `seeker/` — Mirror of `Orraea-Odin/mallabor/src/` (`ml_types.py`, `ml_world.py`, `ml_embodiment.py`, `ml_seeker.py`, `ml_childhood.py`, `cold_h.py`).
- `uni/` — Mirror of `Orraea-Odin/uni/` (`uni_bus/bus.py`, isolated `tile_w0_spine`, `tile_w1_brood`, `tile_w2_jester`, `tile_w3_child`, `backplane/backplane.py`, `cold_h.py`).
- `fang/` — Mirror of `Orraea-Odin/fang-of-victory/` (`ml2_types.py`, `ml2_childhood.py`, `cold_h.py`, plus byte-exact copy of `cold-h-capsule/gen_0000.cold_H.bin` and `MANIFEST.active`).
- `victy/` — Mirror of `Orraea-Odin/victy/` (`victy_bus/bus.py`, isolated `tile_w0_spine`, `tile_w1_brood`, `tile_w2_jester`, `tile_w3_child`, `backplane/backplane.py`, `cold_h.py`).
- `parity/` — Read-only Odin ground-truth exporter (`export_fixtures.odin`), binary lockstep fixtures (`fixtures/`), Python verifier (`verify_parity.py`), and `attempts/a001/` receipts & manifests.

## How to Re-Verify Without Polluting Frozen Files

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\frozen-python\build-freeze.ps1"
```

Always run Python with `-I -B` so no `__pycache__` or `.pyc` files are written inside `frozen-python/`. Do **not** edit files inside `seeker/`, `fang/`, `uni/`, or `victy/`; any future experiment belongs in a new sibling directory.
