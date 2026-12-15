# CAMP III · Portability Charter

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Authorization:** `BOUNDED_COMPREHENSIVE_CROSS_SEED_H0_PORTABILITY_ATLAS_ONLY`  
**Qualification:** `HOLD`  
**Inherited Charter Note:** `note_4ec2d19b884e43a6` (superseding `note_3bff3cd7251b41ec`, `DESIGN_ONLY`)

## 1. Scientific Mission

Camp III establishes a mathematical, geometric, functional, and economic account of what must remain invariant when acquired computation ($P \in \mathbb{R}^{16 \times 16}$) moves between independently trained neural hosts (`K_M11_s20261204_u300` and `K_M11_s20261205_u300`), and what can change without destroying immediate H0 execution.

## 2. Hard Scope Boundaries

- **Zero neural fits & zero checkpoint edits:** Both frozen checkpoints retain exact preflight file and parameter SHA-256 hashes.
- **CPU-only discipline:** `CUDA_VISIBLE_DEVICES=-1`, max `2` CPU threads, `BelowNormal` priority (`0x4000`), `1,800.0` CPU-s ceiling (actual total including Gate 15 verifier: `50.6407` CPU-s), `2,048 MiB` min available RAM floor (observed min `6,630.31 MiB` during main eval, `7,604.12 MiB` during verifier), `2,048 MiB` incremental RSS cap (max `158.66 MiB`).
- **Sealed confirmation firewall:** All `54` `DEV_CONFIRM` rules remain strictly unmaterialized and untouched (`0` overlap with `Pop A`, `Pop B`, or `Pop C`).
- **H0 horizon only:** Tests immediate post-support execution equivalence without further plastic learning (`III-H1`), retraction (`III-H2`), multi-context coexistence (`III-C`), or cross-architecture width changes (`III-X`).
