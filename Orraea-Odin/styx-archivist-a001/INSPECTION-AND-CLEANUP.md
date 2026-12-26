# STYX-ARCHIVIST-A001 · Inspection & Cleanup Receipt

- **Preflight inspection:** Audited actual source APIs of `ntt`, `ferryman`, `entropia`, `anamnesis_kodi`, and `hepar`; imported all five packages directly with zero local substitutes and zero modifications to any donor tree.
- **Static hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` on `src/*.odin`; compiled with `-o:speed -vet-unused -vet-shadowing -strict-style`.
- **Defects discovered & repaired:**
  1. Added `-collection:kitsune=.../kitsune-fst/src` for `hepar`'s transitive import.
  2. Replaced fixed `[3]string` indexing with `#partial switch hpr.Hpr_Tier(t)` in `cli/main.odin` (since `Hpr_Tier` has 5 enum variants).
  3. Replaced arbitrary 64-bit word with a genuine `ak.lattice_forward(0x0503, 2)` vault state so `ak.op_fiber` exercises real `OK_UNIQUE_ORIGIN` and `REFUSED_FIBER_OPEN (d=2)`.
- **Verification:** `elapsed=6.67 ms`, `det_ok=true`, `origin_root=0xb4aed3de9d3a6661`, `STYX_ARCHIVIST_A001_ORACLE_OK=True`.
