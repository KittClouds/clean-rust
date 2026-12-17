# Scientist handoff · GF-03 Geometric Atlas

## Decision requested

Review the bounded engineering evidence for all six Dive III camps. Current status is **scientific qualification HOLD**. The Owner authorized execution in chat; this handoff requests scientific review only. It does not request production admission or GF-04.

## Frozen scope and verification

- Source pins: exact architecture/foundational sources inherited from GF-02, the GF-02 scientist review/Structural Atlas, and exact Dive III expedition and mathematical amendment. See SOURCE-MANIFEST-GF03-V01.json.
- Fresh population: 27 frozen synthetic fixtures (9 DEV, 9 SELECT, 9 STRESS), maximum n=128; candidate evaluation followed freeze.
- Final Rust receipt: 27 fixtures, 108 certified top-5 queries, 0 mismatches, pass.
- Independent Python receipt: 892 checks, 0 failures; 18.94M triangle triples and landmark-bound comparisons, 81 top-k comparisons, 624 Dijkstra source checks, 15 curved-distance controls, 13 negative controls.
- Amendment controls: 83 passed, 0 failed; H1–H7 operational mapping caveat applies.
- Rust workspace: 44 tests passed; offline release build and guarded execution passed.
- Resource guard: 256 MiB working-set ceiling, peak sampled 6.44 MB at 50 ms intervals; geometry cap n=128 and matrix allocation cap 256 MiB.
- GF-02 read-only regression: 105 fixtures, 396,928 objects, 5,464,016 typed relations, 87,451,136 mapped bytes, 0 count mismatches.

## Findings to review

1. Sparse metric upper closure returned a concrete path 0→1→2 of length 5 contradicting a demanded lower bound of 6. A cross-component completion of 7 is explicitly a selected metric, not a graph path.
2. Landmark bounds preserved all tested top-k decisions. Exact-refinement ratios were 53.3%, 33.2% and 30.9% of the four-strategy full-scan counts on DEV, SELECT and STRESS, respectively. Tied star/equilateral controls sometimes required a full scan.
3. Ordinal rank, fixed-distance dimension and spectral truncation remain separate. The one random 64-point case needed rank 63 to preserve every adjacent ordering; that is fixture-specific.
4. Curved distance controls passed, while finite-precision coordinate collisions remain irreversible. SIMD was exact but slower than scalar in the tiny sample.
5. Structural restrictions and geometric distance paths remain distinct. Compatible interval intersection needs the same metric and generation; chart overlaps need global shortcut checks.

## Limits requiring explicit review

- Original scratch Python files were unavailable. Current control suites are new reproductions from the pinned exact amendment, not original-output recovery.
- The pinned amendment does not canonically state H1–H7; the mapped labels represent tested families only.
- No geometric arms exceeded n=128. The G: target was unavailable (245,760 bytes free and reserved), so build/runtime artifacts used D:.
- No full ORRÆNIX archive census, semantic encoder, sealed holdout, production integration or GF-04 execution was performed.
- The matrix validator does not enforce positive separation for distinct object IDs unless a separate gate does so; state results as pseudometric-safe where strict separation was not tested.

## Requested scientist response

Assess whether the bounded exact certificates are mathematically sound within their stated domains; whether the sample and economics justify any scoped admission candidate; and what additional evidence is required before changing HOLD. Preserve the exact versus unavailable distinctions above.