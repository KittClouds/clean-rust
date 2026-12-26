# PANTHEON-R2-a001 (`yggdrasil × ferryman`)

**Geometrically calibrated Tree-Wasserstein & dynamic drift-governed exact Top-K search** — composing frozen `yggdrasil` and `ferryman` with zero edits to either donor (`0/20` files changed).

- **Direction 1 (`r2_calibrate.odin`):** maps `Zoom_Node` radii at `(depth, prefix)` directly onto `ferryman.Tide`'s `2^k + prefix` ball indices using shift/max integer edge weights (`zero / or %`).
- **Direction 2 (`r2_dynamic.odin`):** exact monotonic ancestor envelope expansion (`r2_expand_moved`), `O(depth * dim)` 2-adic ball routing (`r2_track_moves`), cheap 64-point clusterability probe (`r2_probe_clusterable`), and parallel `Tide || RENT + Resurrection` (`ISO_D_TIDE_RENT_PROBE`).
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Hygiene (`src/*.odin`):** `float=0`, `do=0`, `src_divmod=0`, `0` warm heap allocs across `10,000` hot calls, `0` leaks.
- **Outputs:** `C:\orraea-odin-target\pantheon\runs\r2-a001\`
