# HEPH-MYCELIUM-SPAGHETTI-A001 · Inspection & Cleanup Receipt

- **Preflight inspection:** Audited `heph-spaghetti-fano-a006/src/sf6_cpu_ref.odin` and `RESULTS.md`; preserved `heph-spaghetti-fano-a006` and all frozen donors untouched.
- **Static hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` on `src/*.odin`; compiled with `-o:speed -vet-unused -vet-shadowing -strict-style`.
- **Causality & anti-leakage checks:** `H5` white-noise accuracy stayed `11.8%–12.2%` across all 20 arms; frozen cold gel (`A4_0W_FROZEN_GEL`) matched isolated (`A1_ISOLATED_0W`) identically with `0.0` mycelial deliveries and `0` carving; provenance tag `gtag` propagates strictly when nonzero integer flux `fm > 0` crosses an edge.
- **Independent verification:** Dual-pass determinism `det_ok=true`, `neg_clamps=0`, `HMS1_ORACLE_OK=True`.
- **Unresolved / open:** Typed/multi-channel mycelium (e.g., separate lag vs law channels) to eliminate the `H6` lag-overwrite penalty remains unexplored.
