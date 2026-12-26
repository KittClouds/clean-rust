# `JANUS-A001` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live donors (read-only, untouched):** `palindromia/src`, `qst-v3/src`, `credit/src`.
- **Self-code (`janus/src/*.odin`, `cli/main.odin`, `oracles/verify_janus.py`):**
  - Verified `80/80` exact bijections (`j_rev(o, j_fwd(o, p)) == p`) in unit test.
  - Verified zero oracle leakage inside `JANUS_MITM`, `JANUS_GROW`, `JANUS_SHADOW`, and `NOISE_8VOTE`.
  - Verified zero floats, zero `do`, zero `/` or `%` operators in `src/*.odin`.
  - Verified `0` heap allocations inside hot loops (`mem.Tracking_Allocator`), `0` leaks, `0` bad frees (`J_Mitm_Table` allocated once at startup).

## Defects Discovered & Repaired
1. **Compile fix (`src/janus_experiments.odin`):** Removed leftover `row.solved_exact_inc(&row.repaired)` helper call in favor of `row.repaired += 1`.
2. **D2 Gauge Trap precision (`src/janus_experiments.odin`):** Replaced `j_fwd` (2-tick `E->O`, not self-inverse) with explicit single-tick involutions (`pal.evolve_planes(.HPP/.BBM, ..., 0, 1)` twice) and added unit-test proof of both involutions.
3. **JSON brace escaping (`cli/main.odin`):** Split `"    {"` into `fmt.sbprint(&b, "    {")` before `fmt.sbprintf` so Odin doesn't treat `{` as a format verb.

## Reruns Executed
- Full `build.ps1` rerun: `3/3` tests (`4.5456ms`), `run1 == run2` SHA-256 `a546fa2aa669c990129b8ac3f9c791396a1b2f71849ccf41b749d1bc0754e26a` (`4,557 B`), `FINAL_RECEIPT_ROOT=0xa5e23835058afd00`, `JANUS_ORACLE_OK=True` (`5/5`).

## Unresolved / Out-of-Scope
- Scaling to `L >= 6` or continuous/noisy inner organs (where bidirectional hash collision breaks) remains future work — possibly combining `JANUS` seam proposals with `SYNAPTOGENESIS`/`CAP` or `Fano` error coding.
- Frozen/donor trees untouched; zero git commits/pushes; outputs strictly under `C:\orraea-odin-target\janus\`.
