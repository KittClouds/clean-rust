# Proposed Next Expedition (`DESIGN_ONLY`)

**Proposed Candidate:** `FPI-00-0B2BIII-H1-CONTINUATION-V01` (`DESIGN_ONLY`, `execution_authorized: false`, `Qualification: HOLD`)  
**Supersedes Nothing Prior Without Owner GO.**

## 1. Scientific Rationale Derived From Camp III

Camp III (`FPI-00-0B2BIII-GAUGE-V02`) settled the `H0` portability picture completely:
- **Refuted:** `G01` Raw (`chance`), `G05`/`G06` Orthogonal Operator Alignment (`0.415` acc, `0.48–0.52` action err, `0.714/0.699` sample Gram non-isometry), `G07` GL (`cond > 3M`), `G08` Ridge (`15.8x/13.4x` reader mismatch).
- **Established (`Decision B + C + E + F`):** **`G09_Reader_Bridge`** and **`G10_Hybrid_Bridge`** achieve exact `H0` functional compilation across independently trained hosts within `P_max = 4.0`, while **`G10`** preserves `90.7%–93.1%` of gauge-aligned nullspace structure (`2.26–2.31` norm) at zero execution cost (`<= 2.98e-7` diff).

**The single sharpest open scientific question left by Camp III is therefore `III-H1`:**  
> Does preserving the `246`-dim gauge nullspace structure (`G10`) improve subsequent adaptive learning (`H1`) compared to discarding it (`G09`), or does the measured `~0.54` Frobenius update commutator render frozen cross-seed plastic continuation non-commutative regardless?

## 2. Proposed Bounded Scope (Subject to Explicit Owner Commission & GO)

1. Same-checkpoint `H1` baseline first (verify adaptive continuation vs native `P=0` equal-experience control on single frozen checkpoint).
2. Cross-seed `H1` head-to-head: `G09` vs `G10` vs `G05` vs native recipient vs exact sequential `GF(3)` Bayesian updater, strictly on `DEV_TUNE` (`54 DEV_CONFIRM` sealed).
3. Zero new neural weight training (`0` fits), CPU-only, independent verification & Gate 15 defects included.

*(Also preserve `III-H2`, `III-C`, `III-X`, and `I-CO` branches intact on the mountain.)*
