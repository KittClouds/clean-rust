# GF-03 resource frontier · v01

## Admission ceilings

| Resource | Guard | Observed | Interpretation |
|---|---:|---:|---|
| Fixture input file | 64 MiB maximum | Frozen fixtures were below the cap | Oversize input rejected before population allocation. |
| Objects per geometric fixture | 128 maximum | Largest geometry fixture n=128 | Larger geometry arms were refused by design, not measured. |
| Dense f64 distance matrix | 256 MiB maximum | n=128 matrix = 131,072 bytes | Dense matrix allocation is checked before construction. |
| Process working set | 256 MiB | Peak sampled 6,443,008 bytes | 50 ms samples; this is not a hard OS job-object limit or proof of an unsampled peak. |
| Build target | D: | Successful release build and guarded run | G: had 245,760 bytes free and is reserved by another campaign; it was left untouched. |

## Full lifecycle accounting

attempt04/geometry-metrics.tsv binds, per fixture: scalar and candidate matrix construction time; landmark index construction; query preparation and number of preparation calls; query time; bound checks; exact refinements; certified ranking mismatches; delivered bytes; authoritative, index and dense-matrix bytes; construction distortion; interval width; arithmetic error; MDS rank and minimum eigenvalue; ordinal mismatches; f32 collision count; external-query refinement and verifier scan counts; lifecycle rebuild time; overlapping-generation bytes and mismatches; and exact-matrix scan time.

attempt04/landmark-strategy.tsv records the same selection-specific acquisition costs for uniform, random, structural and decision-oriented landmarks. Median index size grew from 2,112 bytes on DEV to 16,448 on STRESS; median dense matrix bytes grew from 2,048 to 131,072. Those totals include the declared authoritative fixture representation in the corresponding metric receipt; they are not standalone universal storage ratios.

## Economics

Across all four strategies, exact-refinement counts were 307/576 on DEV, 712/2,144 on SELECT and 1,296/4,192 on STRESS. These reductions do not by themselves establish end-to-end speed: index construction, query preparation, bound checks, exact verification and delivery are separately measured. Ties can erase the reduction.

The external-query controls reported 35 exact refinements against 272 full-scan verifier calls. The measured SIMD path cost more time than scalar on these small cases. Reconstruction and overlapping-generation bytes/times are recorded per applicable fixture; they do not represent arbitrary concurrent production generations.

## Frontier decision

The evidence justifies a benchmark candidate for exact top-k acquisition on bounded static populations when repeated queries amortize construction and the interval bounds prune. Exact scalar evaluation remains the strongest general fallback. No geometric arm has demonstrated a workload-independent advantage.

Resource refusal above n=128 is a deliberate admission boundary. Before a higher scale, expand the cap only with a separately reviewed allocation plan, a proven per-arm bound and fresh resource receipts. No extrapolation from GF-02 structural mapping substitutes for geometric feasibility.