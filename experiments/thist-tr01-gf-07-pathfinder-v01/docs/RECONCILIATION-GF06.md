# GF07 · §4 predecessor custody and reconciliation of GF06

Campaign `thist-tr01-gf-07-pathfinder-v01`. Written 2026-12-13. Review: AI only (Claude Opus 5.5), exploratory.
Nothing here changes a GF06 artifact. GF06 is read from its local branch and from its untracked result files.

## 1. Custody of the predecessor

| item | value | checked |
|---|---|---|
| branch | `thist-tr01-gf06-snapshot-2026-12-13` (local only) | `git rev-parse` |
| scientific commit | `28251d61069f8b2c39726ee7206e845612fb2647`, tree `f00efc680111360f3cbe76980d029a9f9e7cb6cc` | tree id recomputed by git |
| receipts commit (tip) | `f0a3a27779a8801ceecf2e558d26d30c49c64903`, tree `d268e49c2754ca27c12cd72173d7f531b6dfc8b4` | `git rev-parse` |
| preservation manifest | `manifests/PRESERVATION-MANIFEST.json`, SHA-256 `373b134bcb3455801fe042fe4fc5c5878ae73211fad6d30abd25b43c7ec16030` | recomputed from the branch blob |
| scientific handoff | `deliverables/TR01-GF06-SCIENTIFIC-HANDOFF-V01.md`, SHA-256 `8bac09187ccd3e652606ded55e411c852c5925f3ed9522081a9777ebd6acb59b` | recomputed from the branch blob |
| Library records | a001–a007, keys `research:run:thist-tr01-gf-06-warped-world-v01:a00N:<suffix>` (a001 `0a9ffbbe3306df2668f2`, a002 `e81ec1db41a5e96eb7b4`, a003 `397b4bc74f3baf12e0b7`, a004 `b25f9cf9227701025f6f`, a005 `242152fcc4a2cfdbf8cf`, a006 `05c2cc2db390eea2012f`, a007 `93aa8d4bf25166c7facb`) | from the GF06 registration receipt; verified when GF06 closed |

GF07 inherits GF06's code by copy only (`native/src/iv.rs`: GF06 `iv.rs` plus one provenance line). GF06's
own files are not modified.

## 2. Obligation 4.1 · the timing denominators

Source: GF06 `results/r05d.json` (15 workloads), definitions from GF06 `e_life.rs`. Derived table:
`results/s0/gf06-timing.json` (script `scripts/reconcile_gf06_timing.py`).

What each GF06 number measures:

- **build**: one-time construction per engine (for the immunity control, the initial rankings).
- **serve**: field mutation + journal + maintenance (immunity tests, cache upkeep) + repair + 8 rankings,
  summed over 40 edits. Mutation is not timed separately; it is inside serve for every engine.
- **lifecycle**: build + serve.
- full recomputation = the `stateless_front` engine (no state).

What the numbers say:

| comparison | range | scope |
|---|---|---|
| stateless / immunity control, serve | 4.10–6.69× | n = 100k, central and mixed load |
| immunity / lower-bound front cache, serve | 9.47–50.4× | n = 100k, central and mixed load |
| immunity / lower-bound front cache, lifecycle | 5.16–7.74× | same workloads |
| immunity / lower-bound front cache, serve, all 15 workloads | 0.22–61.9× | n = 100k remote with 32 wells: the cache is 4.5× slower (0.004 vs 0.001 ms per edit) |
| break-even edits, front-build cache vs immunity | −5.1 to 7.4 | negative = the cache build is cheaper than the immunity build |
| break-even edits, scan-build cache vs immunity | 4.5 to 18,541 | |

Reconciliation. The "9–50×" figure is a **serve** ratio (per-edit cost after construction) between the
immunity control and the lower-bound front cache, on the two n = 100k loads where edits reach the
rankings. It is not a lifecycle ratio, and it is not general: on remote loads the cache loses. The phrase
"per-edit caching cost" in later discussion inverted the meaning. Caches *reduce* per-edit serve cost; what
they cost is build time and memory (1.0–2.6 MB here). The defensible statement is: *over 40 edits,
lifecycle advantage 5–8× on central/mixed n = 100k loads; per-edit serve advantage 9–50× on those loads;
no advantage on remote loads, where immunity alone already serves almost every read*.

GF07 S2-5 re-measures with the immunity control and the stateless baseline mandatory, reports serve and
lifecycle separately, and counts reads by outcome (immune, repaired, recomputed).

## 3. Obligation 4.2 · the 444 refused spans

Script `scripts/origin_spans.py`, result `results/s0/origin-spans.json`.

- GF06 read GF02's hybrid document file (`h0scale-hybrid-docs.f32`), whose rows are
  direction × tanh(h/2): a Poincaré-ball embedding. Rows at radius 0 have no direction.
- The 444 rows GF06 refused are exactly the 444 rows with Poincaré radius 0, which are exactly the 444
  spans at depth 0 (identical sets).
- They are all heading-level-1 spans (lib_narrative 332, lib_structured_summary 68, open_research 27,
  kammi_library_spec 17).
- The canonical Gemma anchors for the same spans (`experiments/phoenix-hybrid-01/indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1`,
  SHA-256 `eeef4ae8…`) have no zero rows; every norm is in [0.99999997, 1.00000003]. Where the hybrid row
  has a direction it agrees with the canonical anchor (minimum cosine 0.9999999999999978), and
  |hybrid norm − tanh(h/2)| ≤ 1.9e-7.

Conclusion: the refusal was an artefact of reading the hybrid file, whose radial coordinate encodes depth,
as if it were the semantic vector. The 444 spans are valid structural occurrences with valid semantic
anchors. GF07 uses the canonical anchors for all 5,040 spans and admits all of them.

## 4. Obligation 4.3 · the numerical verifier contract and 1.22e-4 vs 2.0e-10

The GF06 verifier (`iv.rs`, carried into GF07 unchanged apart from a provenance line):

- interval arithmetic with outward rounding (`next_down` / `next_up`) after every correctly rounded
  +, −, ×, ÷ and √;
- no libm transcendental is trusted; `hypot` uses only exact power-of-two scaling;
- assumes the default rounding mode and no fused multiply-add contraction;
- treats θ (the angle) as an exact input. The angle itself is computed in f64 from an f32 dot product, so
  the certificate holds for the computed angle, not for the angle of the real-number vectors.

The 1.22e-4 figure is from GF06 `r05a` (frame coupling), word B(P = 0.999999) · B(tiny transverse) · B(−P)
on the GF03 Lorentz-frame construction:

- the certified value (96-bit interval) is 2.0e-10;
- both GF03 f64 paths, compiled and uncompiled, report 1.2207e-4 = 2^-13. Two paths agreeing is not
  evidence: both lose the same bits in the near-cancelling boosts;
- a second word gave compiled 0.0, uncompiled 1.22e-4, certified 1.73e-18.

Conclusion: the discrepancy concerns GF03's frame distances computed in f64. It does not touch the warped
route certificate used in GF06 and GF07, whose inputs are integer path lengths × one scale and bounded
angles. GF07 keeps the contract above and adds what the First Breath bound needs (§40 and
`docs/FB-BOUND.md`): f32 rotation error, lookup-table rounding, and f32 score accumulation. Any GF03
frame-distance figure must be quoted with its certified value, not the f64 value.
