# GEN-04 H2 Variational Inference Feasibility v01

**Status:** synthetic development / qualification only  
**Canonical V02.1:** unchanged and not imported by this harness  
**Prospective inputs:** prohibited and not read  
**Population unit:** one independent world cluster; no query-level pseudo-replication

## Frozen question and estimand

Let `G` be GEN utility and `P` be POOLED utility, each in `[0,1]`. Preserve the
registered lower-tail fractional endpoint

`CVaR_0.20(X) = (1/0.20) integral_0^0.20 Q_X(u) du`,

and `Delta = CVaR_0.20(G) - CVaR_0.20(P)`. The superiority null is the full
composite `H0: Delta <= 0`; no paired-exchangeability null is substituted.
The H2 MID is `+0.03`; the H2 equivalence margin is `+/-0.015`. The nominal
co-primary H1/H2 family is controlled conservatively by assigning H2 at most
`alpha_H2=0.025` (Bonferroni worst case for Holm). This does not change the
canonical Holm procedure; it is a conservative feasibility candidate.

The only design-consistent population weights recoverable from the V02.1 lock
are six equally weighted G-axis strata (`20/120` each). The harness uses
`w_s=1/6`. Novelty tiers are balanced in the design but have no explicit target
mixture weights in the lock; they are not silently treated as a second set of
post-strata. Any intended non-equal target mixture requires an explicit
protocol clarification before prospective inference.

## Candidate thresholds and procedures

Thresholds are frozen from an independent development calibration population:
both development arms are uniform on `[0.20,0.70]`, whose 0.20-quantile is
`0.30`. Thus `eta_G=eta_P=0.30`. Qualification seeds/populations are distinct.

For reward utility, define `psi(x,t)=t-(t-x)_+/0.20`; then
`CVaR_0.20(X)=sup_{t in [0,1]} E[psi(X,t)]`, including distributions with
atoms. This is the reward-sign form of Rockafellar-Uryasev.

**H2-A: stratified DKW envelope.** For each arm and each of six strata, form a
two-sided DKW CDF band with per-band error `alpha_H2/(2*6)`. Mix the lower and
upper CDFs using `w_s=1/6`, invert the bands to quantile envelopes, and
integrate each envelope over `[0,0.20]`. Subtract the Pooled upper CVaR bound
from the GEN lower bound for the one-sided superiority bound; also report the
paired-arm-free two-sided contrast interval. This is finite-sample valid,
distribution-free, tie-safe, and deliberately ignores pairing.

**H2-B: paired variational IUT.** With the development-fixed GEN threshold,
`Delta >= inf_{tau in [0,1]} E[psi(G,eta_G)-psi(P,tau)]`. For each threshold
grid point, use stratified weighted Hoeffding inference on the paired
world-level difference. The known range width is bounded by `5*(eta_G+tau)`.
Use a Bonferroni simultaneous band over all grid points and a deterministic
Lipschitz correction: `psi` is 4-Lipschitz in its threshold, so a grid with
`M=40` equal intervals incurs at most `2/M` between adjacent grid values.
Reject only if the resulting continuous-threshold lower bound is positive.
This is an intersection-union test: under `Delta<=0`, the fixed GEN RU value
is no greater than GEN CVaR, and the Pooled supremum is Pooled CVaR, so at
least one nuisance-threshold mean is nonpositive. No threshold is estimated
from qualification outcomes.

The reverse construction uses fixed `eta_P` and a continuum of GEN thresholds
to form an upper bound. For the H2 two-sided interval, allocate `0.0125` to
each tail; for the one-sided superiority decision use `0.025`. The same
conservative H2 allocation is used for the H2 MID lower bound. Equivalence is
reported only when the full family-adjusted interval lies strictly inside
`[-0.015,+0.015]`; nonsignificance is never called equivalence.

## Independent qualification population and gates

The qualification is fully synthetic and uses fixed, recorded seeds separate
from development. There are 14 null fixtures (including one strict negative
null) and 18 alternative fixtures,
each with 1,000 independent replications of the 120-world, six-stratum design.
Every replicate has 20 independent clusters per stratum and equal `1/6`
stratum weights. Paired generators cover shared-quantile positive, reversed
quantile negative, and independent pairing. The fixtures cover continuous
uniform, discrete tied atoms with unequal margins, narrow continuous
near-atoms, constant and near-degenerate cases, unequal marginal variances
with equal lower CVaR, and heterogeneous stratum locations. Alternatives use
exact GEN location shifts `+0.0228`, `+0.0320`, and `+0.0442` without clipping.
The strict negative null has an exact `-0.032` GEN shift.

Previously exposed wild-bootstrap failures are development context only; they
are not qualification fixtures. The candidate source and this file must be
hashed before `--qualify` is run. No edits are allowed after the freeze; a
repair would require a new version and independent qualification seeds.

The development smoke stream applies seed XOR mask `0x534d4f4b455f3031` to
each fixture seed. Qualification uses the unmodified per-fixture seeds in
source, so no smoke replicate is reused in the independent qualification.

Predeclared acceptance gates for H2-B:

1. Every equal-CVaR/negative-null one-sided Type-I Wilson 95% upper bound is
   at most `0.08` (a screening tolerance, not proof of validity).
2. Every primary-family 97.5% interval-coverage Wilson 95% lower bound is at
   least `0.90`.
3. For each pairing direction on the continuous alternatives, power's Wilson
   95% lower bound is at least `0.25` at `+0.032` and `0.50` at `+0.0442`.
   `+0.0228` is reported as sensitivity, not a pass gate.
4. H2-A coverage is reported as an exact-theorem diagnostic; practical-use
   requires the mean two-sided interval width to be at most `0.20` and the
   one-sided superiority power's Wilson lower bound to be at least `0.10` on
   the primary `+0.0442` continuous alternative. Width is reported by fixture.

These are feasibility gates only. Passing does not qualify a prospective run.
Final GEN-04 execution still requires independent dual-scientist concurrence
and a separate exact Owner GO.

## Containment and provenance

The harness is a new standalone crate under this directory. It does not link
`gen_04_qual`, read forecast or prospective manifests, alter V02.1, modify any
forecast/contender, or integrate into production. It reads/writes only its own
synthetic fixture outputs. All output rows include denominators, Wilson
intervals, bound coverage, interval widths, and elapsed runtime. The final
report must preserve negative evidence and explicitly select decision A, B,
or C.
