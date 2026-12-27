# HOLONOMIA-A001 — Confirmation Results

**Campaign:** `holonomia-v01` · **Attempt:** `holonomia-a001`  
**Disposition:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Deterministic Artifact:** `C:\orraea-odin-target\holonomia-a001\holonomia_a001_run1.json` == `run2.json`  
**Dual-Run SHA-256:** `1d7310c3d994db90d230667c1fe1ddda9f2e3c15ca1cf90adf365b21368ce23c` (`0.031–0.047 s/run`)  
**Odin Unit Tests:** `8/8 PASS` (`21.19 ms`, `0` memory leaks)  
**Source Hygiene (`src/*.odin`):** `files=4`, `float_hits=0`, `do_hits=0`, `alloc_hits=0`  
**Independent Python $SU(2)$ $Q_8$ Witness:** `q8_su2_closure = 64/64`, `q8_commutator_ij = -1`

---

## Six-Crucible Scoreboard

| Crucible | Metric | Measured Result |
| --- | --- | --- |
| **1. Zero-Key Self-Camouflage** (`1,000` full-grid ticks on `2,048 B`) | `16` flux bytes & `2` flat torus bytes intact | **`1,000 / 1,000`** flux ticks, **`1,000 / 1,000`** torus ticks |
| | Physical RAM mutated per tick | **`996,047 ppm` (`99.605%`, theoretical `255/256 = 99.609%`)** |
| | Byte uniformity across `2,048,000` samples (`exp = 8,000`) | Tightly uniform: **`[7,755 .. 8,217]`** |
| **2. Spanning-Tree Zero-Leak Proof** (`128` trials) | All `1,023 / 1,023` spanning-tree edges gauge-fixed to `0` | **`128 / 128`** (`100.0%`) |
| | All `18 B` secrets intact after zeroing spanning tree | **`128 / 128`** (`100.0%`) |
| **3. Dead-Crater Stokes Readout** (`256` trials, `6×6` crater) | Exact perimeter-only recovery after wiping all `60` interior edges | **`256 / 256`** (`100.0%`) |
| | Honest Stokes nullspace (distinct same-sum interiors identical on rim) | **`256 / 256`** (confirmed exact boundary) |
| **4. Non-Abelian $Q_8$ Gauge Physics** (`500` scrambles) | Conjugacy-class invariance (`{+i,-i}`, `{+j,-j}`) | **`500 / 500`** (`100.0%`) |
| | North-vs-South route discrimination around `Q8_PI` flux | **`500 / 500`** (`100.0%`) |
| | Two-flux circling order sensitivity (`[loop_i, loop_j] = -1`) | **`500 / 500`** (`100.0%`) |
| **5. Instant Curvature Syndrome** (`500` trials each) | Single-edge forgery pinpointed (`r, c, orientation, delta`) | **`500 / 500` ($\mathbb{Z}_{256}$)**, **`500 / 500` ($Q_8$)** |
| | Honest boundaries: `32`-edge torus logical string & vertex-star flip | **`0 / 500`** local curvature (exact toric code `d = 32` & gauge equivalence!) |
| **6. Multi-Tile $Q_8$ Frame Sync** (`256` trials, `1,024` tiles) | Path-independent frame agreement in flat region | **`256 / 256`** (`100.0%`) |
| | Single miscalibrated link detected & pinpointed | **`256 / 256`** (`100.0%`) |
