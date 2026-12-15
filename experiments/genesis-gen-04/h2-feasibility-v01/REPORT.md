# GEN-04 H2 Variational Inference Feasibility v01 — ORIGINAL REPORT (SUPERSEDED)

> **Use [`QUALIFICATION_RECONCILIATION.md`](QUALIFICATION_RECONCILIATION.md)
> as the controlling report.** This historical report predates the post-run
> fixture-identity audit. Three tied-tail rows below reused an already-exposed
> development population and are excluded from independent qualification;
> they were replaced by three preregistered fixtures with fresh seeds. The
> original raw JSON and this report are preserved unchanged apart from this
> warning. Reconciled denominators and corrected summaries are in the linked
> report.

**Disposition: B — `VALID_BUT_UNDERPOWERED`**  
**Authority used:** bounded, synthetic-only feasibility work  
**Prospective execution:** not performed or authorized  
**Canonical V02.1 / contenders / forecasts:** unchanged

## Decision

The two candidate procedures have finite-sample coverage arguments under the
locked 120-world, six-stratum design, and the independent synthetic run showed
no coverage failures. Neither is practically useful at 120 clusters: both
had **zero rejections in every positive alternative**, including a true H2
gain of `+0.0442`; their confidence intervals were nearly as wide as the
entire possible contrast range. The preregistered power and width gates all
failed.

Recommendation: **do not use the present H2 superiority/MID/equivalence
claim as a confirmatory gate at n=120 under the broad distribution-free
contract.** Keep the original `CVaR_0.20` endpoint intact and report H2
descriptively unless a future, separately reviewed amendment provides either
(a) a justified more informative sampling/distribution assumption, or (b) a
larger independent-cluster design with prospective power evidence. This
feasibility result is not an amendment and does not authorize GEN-04
execution.

## Frozen estimand and design

For GEN utility `G` and POOLED utility `P`, each bounded in `[0,1]`, the
unchanged estimand is

`Delta = CVaR_0.20(G) - CVaR_0.20(P)`,

where lower-tail fractional `CVaR_0.20(X)` is the mean of the lowest 20%
probability mass, including fractional mass at the boundary. The composite
superiority null remains `H0: Delta <= 0`; no paired-exchangeability null or
alternate endpoint was substituted. H2's MID remains `+0.03`, and its
equivalence interval remains `[-0.015,+0.015]`.

The protocol fixes 120 independent world clusters, 20 in each of G1–G6. The
only target weights directly determined by that design and the original
unweighted 120-world endpoint are `w_s=1/6`. The V02.1 lock calls N1–N3
balanced but does not specify separate population-mixture weights for those
novelty tiers. This study therefore preserves the original equal-world,
equal-axis mixture and does not invent a second weighting scheme. If a
different target population was intended, that weight vector must be frozen
before any prospective inference.

For conservative co-primary H1/H2 family control, H2 receives at most
`alpha_H2=0.025`, the Bonferroni worst case for the registered Holm family.
H2 two-sided intervals allocate `0.0125` to each tail. H2-A allocates its
`0.025` error over 2 arms x 6 strata. This is conservative relative to some
Holm realizations and does not alter the canonical Holm procedure.

## Procedures and validity argument

### H2-A — stratified marginal-CDF envelopes

For every arm and G-axis stratum, a two-sided DKW band is formed with
per-band error `0.025/12`. At `n_s=20`, its common radius is
`epsilon = sqrt(log(2/(0.025/12))/(2*20)) = 0.4143`. The lower/upper CDF
bands are mixed using the frozen `1/6` weights, inverted to lower/upper
quantile envelopes, then integrated over probability `[0,0.20]`. The H2
contrast interval subtracts the opposite arm's bound. This is finite-sample,
distribution-free, handles atoms/ties, and ignores pair covariance. The
simultaneous DKW construction follows the distribution-free CDF bound of
[Massart (1990)](https://doi.org/10.1214/aop/1176990746).

### H2-B — paired RU variational IUT

Use the reward-form RU function

`psi(x,t) = t - (t-x)_+/0.20`, with `CVaR_0.20(X)=sup_(t in [0,1]) E[psi(X,t)]`.

This is the lower-tail reward-sign form of Rockafellar–Uryasev's expected
shortfall representation; see [Rockafellar & Uryasev (2000)](https://sites.math.washington.edu/~rtr/papers/rtr179-CVaR1.pdf).

The development population was fixed as Uniform `[0.20,0.70]` for both arms,
giving development-fixed thresholds `eta_G=eta_P=0.30`. No qualification
outcome selected or altered a threshold.

For fixed `eta_G`,

`Delta >= inf_tau E[psi(G,eta_G) - psi(P,tau)]`.

Thus a lower confidence bound above zero proves superiority; under
`Delta<=0`, at least one nuisance threshold has nonpositive mean. The
reverse construction, fixing `eta_P` and ranging over GEN thresholds, yields
an upper bound on `Delta`. At each of 41 points on a 40-interval grid, the
procedure applies stratified Hoeffding inference to the **paired
world-level** difference. The known per-cluster range width is bounded by
`5*(fixed_threshold + nuisance_threshold)`. A simultaneous union bound
covers the grid; since `psi` is 4-Lipschitz in its threshold, subtracting
`2/40=0.05` covers the continuum between grid points. This preserves cluster
dependence, the six frozen strata, and the equal target weights. It does not
assume continuity, uniqueness of the quantile, or absence of atoms.

One-sided H2 superiority uses `alpha=0.025`; the H2 two-sided interval uses
two one-sided bounds at `0.0125`. The MID is assessed against the adjusted
lower confidence bound, not the point estimate. Equivalence is asserted only
if the full H2-adjusted interval lies inside `[-0.015,+0.015]`; failure to
reject superiority is not treated as equivalence. H1/H2 co-primary control
is handled conservatively by the H2 allocation above. No cross-fit or
e-value extension was used: the fixed thresholds remove qualification-side
selection, and no additional adaptive argument was necessary.

The assumptions needed for the mathematical guarantee are explicit: world
clusters are independent within each frozen stratum, cluster-level outcomes
are in `[0,1]`, and the target mixture weights are the declared `1/6` values.
The procedure is valid conditional on those design assumptions; Monte Carlo
calibration is not itself a proof.

## Independent synthetic qualification

The candidate and acceptance gates were frozen in
[`PREREGISTRATION.md`](PREREGISTRATION.md) and
[`FREEZE_RECEIPT.md`](FREEZE_RECEIPT.md) before this run. Qualification used
32 fixtures x 1,000 replications = **32,000 independent synthetic datasets**;
each dataset contained 120 clusters (20 x 6 strata). The smoke stream used a
separate XOR seed mask and contributes no qualification observations.

Null fixtures covered continuous uniform outcomes with positive, negative,
and independent pairing; discrete equal-CVaR tied tails with unequal
marginals under all three pairings; near-atoms; constant and near-degenerate
populations; unequal marginal variances with equal CVaR under all three
pairings; heterogeneous stratum locations; and a strict `-0.032` negative
effect. Alternatives covered `+0.0228`, `+0.0320`, and `+0.0442`, under all
three pairings, for both continuous and unequal-variance families. Fixture
populations and RNG seeds are recorded in the frozen source and result JSON.

### Type-I and power

| Result | H2-A DKW | H2-B paired IUT |
|---|---:|---:|
| Null fixtures | 14 x 1,000 | 14 x 1,000 |
| Maximum observed null rejection rate | 0/1,000 | 0/1,000 |
| Worst per-fixture Wilson 95% interval | `[0, 0.003827]` | `[0, 0.003827]` |
| Positive alternatives | 18 x 1,000 | 18 x 1,000 |
| Rejections at `+0.0228` | 0/6,000 | 0/6,000 |
| Rejections at `+0.0320` | 0/6,000 | 0/6,000 |
| Rejections at `+0.0442` | 0/6,000 | 0/6,000 |
| Per-fixture Wilson 95% upper endpoint for zero power | `0.003827` | `0.003827` |

The table's alternative denominators pool the two population families and
three pairing modes at each gain. Each component fixture separately had
0/1,000 detections, so the frozen per-pairing power gates fail decisively.
The H2-B `+0.03` MID lower-bound criterion was met in 0/18,000 alternative
replications. Its adjusted equivalence interval was wholly inside the margin
in 0/32,000 replications; therefore **no equivalence claim is supported**.
H2-A's MID lower-bound criterion was met in 0/32,000 replications as well.

The predeclared gates required H2-B power Wilson lower bounds of at least
0.25 at `+0.032` and 0.50 at `+0.0442` for each continuous pairing direction.
All six relevant power estimates were zero, Wilson `[0,0.003827]`. H2-A
required mean interval width `<=0.20` and power lower bound `>=0.10` at
`+0.0442`; it failed both.

### Confidence bounds and coverage

Both procedures covered the known contrast in **1,000/1,000 replications in
every fixture**. The per-fixture Wilson 95% lower endpoint is `0.996173`.
That is consistent with the finite-sample constructions but not proof of
validity. H2-A's mean two-sided interval width across fixtures was `0.9765`
(null mean `0.9956`). H2-B's mean width was `1.6370` (null mean `1.7098`),
against a mathematically possible contrast range of `[-1,+1]`. The bounds
were safe but nearly uninformative. The frozen H2-B interval was not
intersected with the known `[-1,+1]` support; its maximum mean fixture width
was `2.0728`. Intersecting with that support could narrow reported width, but
cannot make its observed lower bounds cross zero or the `+0.03` MID, so it
would not change any superiority/MID decision in this run.

The empirical dynamic fractional-CVaR point estimate also showed the
expected boundary sensitivity: in the tied-tail equal-CVaR nulls, mean
`estimated_delta` ranged from approximately `-0.0294` to `-0.0337` despite a
true delta of zero. In the unequal-variance tied-tail nulls it ranged from
about `-0.02` to `-0.03`. This is additional negative evidence against using
the old smooth-influence approximation as a general replacement; it is not
evidence that the CVaR estimand itself should change.

### Cost and reproducibility

The optimized standalone harness completed the frozen 32,000-replication
qualification in **4.588 seconds** on the current machine, including
synthetic truth evaluation and JSON output. This is research-harness cost,
not a GEN-04 runtime measurement. Build target was
`D:\phoenix-target-overgraph\gen04-h2-feasibility-v01`; the canonical
`gen_04_qual` crate was neither linked nor rebuilt. Unit tests passed **5/5**.
The release binary, source, configuration, and preregistration hashes are in
`FREEZE_RECEIPT.md`; all fixture-level counts, Wilson intervals, widths, and
coverage are in [`results/h2_qualification_v01.json`](results/h2_qualification_v01.json).

## Negative evidence and boundaries

- The finite-sample validity candidate did not meet any preregistered power
  gate at 120 clusters, even at `+0.0442`.
- H2-A's marginal DKW envelopes are too wide with 20 worlds per stratum;
  pairing cannot help a procedure that discards it.
- H2-B keeps paired world-level differences but its range-based Hoeffding
  envelope is still too broad. The data dependence is preserved in the
  paired statistic, but the worst-case range bound does not harvest much
  covariance gain.
- The development-fixed GEN threshold makes the IUT especially conservative
  when a qualification population has a different lower quantile. That is
  valid and expected, but it compounds the power loss on atom/tie cases.
- Zero simulated false rejections do not establish exact Type-I error; the
  analytic concentration arguments provide the validity basis.
- These synthetic fixtures cannot establish calibration for the actual
  prospective generator or prove a future alternative procedure impossible.
- No protected/forecast/prospective input was read, no forecast or contender
  was changed, and no production or canonical inference code was modified.

## Final disposition

**`B — VALID_BUT_UNDERPOWERED`.** H2-A and H2-B are mathematically
conservative candidates under the declared bounded independent-cluster
design, but are not useful at `n=120`. Do not execute GEN-04 with a
confirmatory H2 superiority/MID/equivalence claim using these procedures.
Keep the exact `CVaR_0.20` endpoint as descriptive for now. A different
confirmatory path would require a separate prospective amendment and
independent review; no progression is automatic. Final GEN-04 execution
still requires dual-scientist concurrence and its separate exact Owner GO.
