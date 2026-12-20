# GEN-04 H1 statistical qualification v01 — pre-run freeze

**Status:** Candidate and decision criteria frozen before independent synthetic qualification.  
**Scope:** Synthetic-only inference research; no prospective data, forecast access/change, canonical executable edit, production integration, or automatic execution progression.  
**Primary design:** 120 independent world clusters.  
**Candidate:** Paired stratified Welch–Satterthwaite interval.  
**Reference:** Existing GEN-04 v02 H1 stratified empirical-Bernstein-Bennett bound (SEBB), used unchanged as a comparison implementation.

## Target population and estimand

The current v02.1 lock says the sample will be balanced across N1–N3, but does not give target-mixture weights. This candidate amendment resolves that omission as **N1=N2=N3=1/3**. The six G strata retain weights `1/6`; each of the 18 G-by-N cells therefore has target weight `1/18`. This is an explicit proposed target, not a modification of the canonical lock. It must be affirmed or replaced by the two scientists before any prospective inference.

For each independent world cluster, the paired difference is `D = POOLED - ORD`, with arm utilities in `[0,1]` and therefore `D` in `[-1,1]`. The unchanged H1 estimand is the `1/18`-weighted mean of the 18 cell-specific paired-world means. No query within a world is treated as an independent observation.

## Frozen candidate and comparator

For cell `h`, let `n_h`, `mean_h`, and `s_h^2` be its count, paired-difference mean, and unbiased sample variance. The estimate and variance are

`Delta_hat = sum_h w_h mean_h`,

`V_hat = sum_h w_h^2 s_h^2/n_h`,

`nu = V_hat^2 / sum_h [(w_h^2 s_h^2/n_h)^2/(n_h-1)]`,

with `w_h=1/18`. The one-sided bounds use Student-t critical values with `nu` degrees of freedom. The two-sided 95% interval uses `alpha=.025` in each tail. Positive superiority tests `Delta>0`; MID tests `Delta>0.05`. Equivalence uses TOST for margin `[-.025,+.025]`, at alpha `.05` (90% two-sided interval), with alpha `.025` sensitivity (95% interval). Nonsignificance is never interpreted as equivalence.

If estimated weighted variance is numerically zero, the candidate fails closed to `[-1,1]`; it makes no superiority, MID, or equivalence claim. Online per-cell centered moments and an explicit floating-point zero guard are frozen in the implementation.

This is a Welch–Satterthwaite approximation, not a finite-sample distribution-free theorem for arbitrary bounded, discrete, or skewed populations. Its inferential rationale is independent world clusters within fixed strata and a Studentized, approximately normal weighted sum of stratum means; qualification must stress-test that approximation at the actual small cell sizes (6/7 at N=120). Synthetic success cannot establish universal validity outside the tested family.

The SEBB comparator is the existing implementation at `../h2-power-v02/src/math.rs`, with support width 2 and equal cell weights. It is not edited. Both procedures receive identical generated paired world differences.

## Independent synthetic qualification design

The frozen qualification code uses a new deterministic seed namespace and six newly authored families: smooth continuous, skewed tied unequal marginals, rare-event Bernoulli, heterogeneous cell effects, near-degenerate continuous, and deterministic zero variance. Pairings are comonotone, independent, and countermonotone. Population alternatives and nulls are analytically parameterized at exact paired mean differences; all arm outcomes are bounded in `[0,1]`.

The full matrix is 6 families × 10 differences × 3 pairings × 4 cluster totals × 2,000 independent Monte Carlo replications per fixture. Differences are `-0.10, -0.04, -0.025, 0, +0.025, +0.04, +0.05, +0.06, +0.10, +0.1765`. Totals are `120, 300, 600, 1,200`; only 120 is the primary design. Larger totals are sensitivity diagnostics. Previously exposed H1 fixtures are not reused.

The results report empirical rejection rates and Wilson 95% intervals for H1 superiority at alpha `.05` and `.025`, MID at the same alphas, 95% interval coverage, equivalence at the same alphas, interval width, average estimate/standard error/degrees of freedom, and zero-variance fallback count. Every reported denominator is the number of independent synthetic datasets in that exact fixture, not the number of worlds or queries.

## Frozen acceptance criteria

The proposed Welch candidate is eligible for dual-scientist review only if all of the following hold on the independent synthetic qualification:

1. **Superiority type-I control:** for every tested family, pairing, and N, at every true `Delta<=0`, the Wilson 95% upper endpoint is at most `.075` at alpha `.05` and `.045` at alpha `.025`.
2. **MID error control:** for every tested family, pairing, and N, at every true `Delta<=.05`, the Wilson 95% upper endpoint of MID rejections is at most `.075` at alpha `.05` and `.045` at alpha `.025`.
3. **95% interval coverage:** for every tested family, pairing, N, and true difference, the Wilson 95% lower endpoint is at least `.92`.
4. **Primary-design utility:** at N=120, for every non-zero-variance family and pairing, superiority power at `+.1765` has Wilson lower endpoint at least `.80`; at `+.10`, Wilson lower endpoint at least `.50`. `+.06` is reported as sensitivity, with no minimum-power gate. Zero-variance family is a stress/validity case and excluded only from the power gate.
5. **MID utility:** at N=120, for every non-zero-variance family and pairing, MID power at `+.1765` has Wilson lower endpoint at least `.80`. MID power at `+.06` and `+.10` is reported separately without a gate.
6. **Equivalence:** at every true `|Delta|>=.025`, Wilson 95% upper endpoint for equivalence is at most `.075` at alpha `.05` and `.045` at alpha `.025`. Equivalence recognition power at `Delta=0` is reported but does not override the fixed superiority/MID conclusions.

All gates are per fixture, not averaged over favorable families. Failure of any required gate means this candidate is not qualified for the proposed confirmatory amendment. A qualification pass remains conditional on the stated stratified independent-world design and requires independent dual-scientist concurrence; it is not an execution grant.

## Candidate freeze and containment

The implementation and dependency lock are tested in development-only smoke mode before the independent qualification. Immediately before qualification, a freeze receipt records SHA-256 digests for this preregistration, all candidate source files, `Cargo.toml`, `Cargo.lock`, and the unchanged SEBB source. Qualification output is written beneath this experiment directory. The GEN-04 canonical executable, v02.1 lock, prospective data, GEN-05 forecasts, and production state are not read as data or modified by the run.

## Proposed consolidated amendment disposition

If and only if the candidate meets every acceptance criterion, submit a draft amendment for dual-scientist review: make H1 the sole confirmatory superiority/MID endpoint at alpha `.05` with alpha `.025` sensitivity, adopt the explicitly confirmed N1–N3 target weights, and retain H2 `CVaR_0.20` as descriptive with its original estimand and preserved forecasts. Do not consume prospective data or progress execution automatically. If the candidate fails, recommend an explicitly descriptive GEN-04 study, retaining both H1 and H2 as descriptive and preserving the original forecasts.
