# GEN-04 H2 Power Engineering v02 — preregistration

**Status:** development design; independent synthetic qualification not yet run.
**Authority:** synthetic-only research and experimental design. No prospective
consumption, contender tuning, canonical executable changes, or production
integration.

## Question and frozen quantities

Preserve `Delta_H2 = CVaR_0.20(GEN) - CVaR_0.20(POOLED)` for utilities in
`[0,1]`, with fractional mass at the quantile boundary. Preserve superiority
`H0: Delta <= 0`, MID `+0.03`, and equivalence interval `[-0.015,+0.015]`.
H1 remains the weighted mean difference `POOLED - ORD`, MID `+0.05`, and
equivalence interval `[-0.025,+0.025]`. This work is a separate candidate
generation and does not edit the canonical V02.1 executable or protocol lock.

## Population and sampling assumption for this design candidate

Use 18 cells: six G-axis strata crossed with three novelty tiers. The candidate
target weight is exactly `1/18` per cell. For each requested world total
`N in {120,300,600,900,1200}`, allocate `N/6` to every G stratum and distribute
each G total as evenly as possible among N1/N2/N3, rotating remainder cells so
the N-tier totals are also balanced. The weights are a provisional, explicit
research choice because the existing lock balances novelty tiers but does not
define their target mixture. It is not a silent amendment to the lock.

Assume independent world clusters within and across cells, sampled with
replacement from each cell's declared superpopulation. Each world contributes
one paired G/P observation; arbitrary dependence within that pair is permitted.
Queries within a world are never independent replicates. A finite fixed cohort
sampled without replacement would require a bound and frame-size declaration
matched to that design and is outside this candidate.

## Candidate procedure: paired stratified empirical-Bernstein variational IUT

Let `psi(x,t)=t-(t-x)_+/0.20`. Freeze development threshold `eta_G=eta_P=0.30`
before qualification. Define

`m(t)=E[psi(G,eta_G)-psi(P,t)]`.

Since `CVaR(G) >= E psi(G,eta_G)` and `CVaR(P)=sup_t E psi(P,t)`,
`inf_{t in [0,1]} m(t) <= Delta`. Under `Delta <= d`, at least one fixed
threshold has `m(t) <= d`. For each fixed threshold, apply the one-sided
stratified finite empirical Bernstein bound (SEBB) to the paired world-level
difference, then reject only when every threshold's lower test rejects.
This is an intersection-union test: under the composite null, rejection is a
subset of rejection at a fixed null-witness threshold, so the threshold
continuum incurs no Bonferroni/grid multiplicity penalty. Inverting the same
test gives a lower confidence bound. Reverse G/P and fix `eta_P=0.30` to obtain
the upper bound. Two one-sided bounds at `alpha/2` form the reported 95% H2 CI.

Continuous threshold certification is deterministic, not statistical
multiplicity correction. The empirical mean is affine between observed
opposite-arm utility knots; the biased within-cell variance is a convex
quadratic there; the support width `5*(eta+t)` is increasing. Partition each
piece at all observed knots and fixed `1/256` interval boundaries. On each
piece, lower-bound the mean by its endpoint minimum and upper-bound the SEBB
radius using the larger endpoint variance and right-end support width. The
minimum of these interval lower enclosures is a valid lower enclosure over the
whole continuum. Numerical guard inflation is applied to the radius and
subtracted from the reported lower enclosure. No finite threshold grid is
treated as if it were the continuum.

SEBB uses the published stratified finite empirical Bernstein theorem for
independent bounded sampling with replacement. Each cell has fixed weight
`1/18`; each cluster-level difference has support width `5*(eta+t)` for H2,
and width `2` for H1 differences in `[-1,1]`. The candidate uses the theorem's
biased within-cell sample variance. No cross-fit or betting extension is used.

## Multiplicity and claim handling

The candidate emits marginal one-sided p-values by inversion. The existing
H1/H2 Holm FWER procedure remains external and unchanged. Power gates use
`alpha=0.025`, the conservative first-step Holm cutoff, so they do not depend
on which co-primary p-value ranks first. This 0.025 is not a penalty over the
threshold continuum. H2 MID inference tests `Delta>0.03`; H1 MID tests the
registered `+0.05`. Equivalence is tested by two one-sided bounds at the
registered margins; an equivalence statement requires both directions and is
never inferred from failure to show superiority. Qualification reports each
marginal family separately and the Holm combination remains the protocol's
claim-level operation.

The H1 candidate is the scalar version of the same stratified SEBB applied to
paired world-level `POOLED-ORD` differences. H1 is evaluated independently;
it does not rely on a sign-flip assumption. Existing sign-flip results remain
preserved. Sign-flip exactness requires a randomization/exchangeability or
symmetry condition beyond a weak mean-null alone.

## Synthetic populations and fresh qualification

Primary H2 alternative families:

1. Smooth uniform: P is uniform on `[0.20,0.70]`; G is that law shifted by
   the declared Delta.
2. Near-atom/two-band: P has mass 0.20 uniform on `[0.20,0.22]` and mass 0.80
   uniform on `[0.64,0.66]`; G is the law shifted by Delta.
3. Unequal upper-tail variance: P uses the preceding two-band law; the G base
   uses the same lower 0.20 band and upper 0.80 band `[0.48,0.88]`, then shifts
   by Delta. Both base CVaR values are 0.21, despite unequal upper-tail shapes.

Pair each family with positive-quantile coupling, independent coupling, and
reverse-quantile coupling. Primary gains are `+0.0228`, `+0.0300` (MID
boundary diagnostic), `+0.0320`, and `+0.0442`. `+0.0228` is sensitivity only.
The main power gates are Wilson 95% lower bounds at least 0.80 for `+0.0442`
and 0.50 for `+0.0320`, in every primary family/coupling cell. The result at
`+0.0300` evaluates false-MID behavior; `+0.0228` is reported separately.

Null/stress families include continuous equal distributions; near-atom equal
distributions; tied-atom equal-CVaR unequal marginals; exact constants;
near-degenerate values; unequal marginal distributions and variances with
equal CVaR; and a strict negative effect `-0.032`. Each is tested with positive,
independent, and negative pairing where meaningful, and over all 18 cells.
Fresh seed namespace and population identities are disjoint from prior v01,
v02.2, and exposed development fixtures. H1 nulls include skewed paired
differences and cell-heterogeneous zero-weighted-mean populations. H1 and H2
confidence coverage, MID false-positive/power, and equivalence false-positive
rates are separate tables.

## Qualification gates and decision rule

- 95% Wilson upper limit for each marginal null rejection rate `<=0.08`;
  report raw rates and intervals, not just pass/fail.
- 95% Wilson lower limit for each nominal 95% interval coverage `>=0.90`.
- MID false-positive screen: Wilson upper `<=0.08` at the exact MID boundary
  and below; report power above the MID separately.
- Equivalence false-positive screen: Wilson upper `<=0.08` at both exact margin
  boundaries and at prespecified outside-margin points; report equivalence
  recognition at Delta 0 separately.
- Power gates above must hold in every primary family/coupling cell. Report
  all five world totals and costs; do not pool away a failing family.
- Select the smallest N passing every applicable validity and power gate.
  If none passes by 1,200, recommend the descriptive-H2 amendment while
  preserving the CVaR estimand and forecast adjudication.

Qualification will use a fixed 2,000 Monte Carlo repetitions per fixture and
world total unless the candidate fails a development smoke test. Any code or
criteria correction after the prequalification freeze creates a new candidate
generation and requires a new qualification namespace.

## Containment and deliverables

No forecast bodies, prospective workloads, contenders, protected panels,
canonical source, or production services are read, modified, or executed.
The output is an evidence package for dual-scientist review only. Owner GO for
synthetic work does not authorize GEN-04 prospective execution.
