# GEN-04 H2 variational-inference feasibility — reconciled record

**Disposition: B — `VALID_BUT_UNDERPOWERED`**  
**Authority used:** bounded synthetic-only statistical research  
**Prospective execution:** none; not authorized by this result  
**Canonical V02.1, contenders, forecasts, and production:** unchanged

This is the controlling report. `REPORT.md` is the original v01 report and is
superseded only where it describes qualification fixture inclusion or
aggregate results. Original raw files remain immutable.

## Decision

H2-A and H2-B have conservative finite-sample coverage arguments under the
declared design assumptions, and the synthetic qualification showed no false
superiority calls. Both procedures are unusably conservative at 120 world
clusters: neither rejected in any positive alternative, including a true
`+0.0442` CVaR gain. Keep the original `CVaR_0.20` estimand unchanged, but do
not use H2 superiority, MID, or equivalence as a confirmatory gate at this
sample size under the tested distribution-free procedures. H2 should remain
descriptive unless a separately reviewed amendment establishes a useful,
justified procedure/design. This is not authority to execute GEN-04.

## Estimand, design, and multiplicity

For GEN utility `G` and POOLED utility `P`, each in `[0,1]`, the unchanged
estimand is

`Delta = CVaR_0.20(G) - CVaR_0.20(P)`,

where `CVaR_0.20(X) = (1/0.20) integral_0^0.20 Q_X(u) du`, including
fractional mass at a quantile atom. The superiority null is the composite
`H0: Delta <= 0`; the MID remains `+0.03`, and equivalence remains
`[-0.015,+0.015]`.

The design has 120 independent world clusters, 20 in each of six G-axis
strata, weighted equally (`1/6`). The V02.1 lock does not state target mixture
weights for novelty tiers N1–N3; no extra weights were invented. If the
intended target mixture differs, it must be specified before prospective
inference. H2 receives at most `alpha=0.025`, a conservative Bonferroni bound
for the H1/H2 Holm family. No query-level pseudo-replication is used.

## Candidate procedures and justification

**H2-A — simultaneous stratified DKW envelopes.** For each arm and stratum,
two-sided DKW CDF bands use per-band error `0.025/(2*6)`. At 20 clusters per
stratum, `epsilon = sqrt(log(2/(0.025/12))/(2*20)) = 0.4143`. The six lower
and upper CDF bands are mixed with the frozen `1/6` weights; the resulting
quantile envelopes are integrated over `[0,0.20]`, and opposite-arm bounds
form the contrast interval. Bonferroni gives simultaneous marginal coverage;
the construction is distribution-free and tie-safe, but discards pairing.
The DKW result is Massart's finite-sample inequality
([primary reference](https://doi.org/10.1214/aop/1176990746)).

**H2-B — paired Rockafellar–Uryasev variational IUT.** In reward form,
`psi(x,t) = t - (t-x)_+/0.20` and
`CVaR_0.20(X) = sup_(t in [0,1]) E[psi(X,t)]`, including atoms
([Rockafellar–Uryasev primary paper](https://sites.math.washington.edu/~rtr/papers/rtr179-CVaR1.pdf)).
The GEN threshold is frozen at `eta_G=0.30` from an independent development
population (both arms Uniform `[0.20,0.70]`). Then

`Delta >= inf_tau E[psi(G,eta_G) - psi(P,tau)]`.

At 41 points on a 40-interval threshold grid, inference uses paired
world-level differences and stratified weighted Hoeffding bounds. The
per-cluster range width is bounded by `5*(eta_G+tau)`. A simultaneous union
bound covers the grid; the 4-Lipschitz threshold dependence adds a continuous
domain correction `2/40 = 0.05`. The reverse construction fixes
`eta_P=0.30` and ranges over GEN thresholds to form the upper confidence
bound. Superiority and the MID use the adjusted one-sided lower bound;
two-sided H2 intervals allocate `0.0125` per tail. Equivalence is reported
only if the entire adjusted interval lies inside the margin. Nonsignificance
is not interpreted as equivalence. No cross-fit or e-value extension was
used.

The analytic validity arguments require independent world clusters within
each stratum, cluster utilities bounded in `[0,1]`, and the declared target
weights. Synthetic calibration is a stress test, not the mathematical proof.

## Qualification integrity and population

The original v01 qualification JSON had 32 fixtures. A post-run identity
audit found that its three `null_tied_atoms_{positive,negative,independent}`
fixtures reused the exact discrete population already exposed in the V02.2
wild-bootstrap development audit: `G={0.05(.15),0.65(.85)}` and
`P={0.10(.10),0.30(.10),0.80(.80)}`. Those original rows are preserved
unchanged but excluded from independent qualification. Their exclusion did
not depend on outcomes.

After identifying the overlap, and before the replacement run, a supplement
froze a new tie-null population and seeds. Thus the replacement is
pre-specified relative to its own execution, but post-run relative to the
original qualification; it is a targeted supplemental replacement, not a
wholly untouched qualification suite. It uses `G={0.12(.14),0.68(.86)}` and
`P={0.16(.08),0.3733333333333333(.12),0.75(.80)}`; both population lower-tail
CVaRs are exactly `0.288`. It replaces only the three excluded pairing
fixtures, with positive/shared-quantile, negative/reversed-quantile, and
independent pairing. Seeds are `0xA7041001`–`0xA7041003`; each has 1,000
replications. The exact v01 candidate functions were reused without change.

The corrected synthesis contains 29 eligible original fixtures (11 nulls and
18 alternatives) plus 3 targeted replacement null fixtures: **32 fixtures x
1,000 = 32,000 synthetic datasets**, each containing 120 clusters. The 18
alternative fixtures and their `+0.0228`, `+0.032`, and `+0.0442` effect
sizes remain the original pre-frozen qualification. The three tie-null rows
are reported separately as supplemental replacement evidence. Previously
exposed tied-tail rows are development evidence only, not part of any
qualification denominator. Seeds are distinct from both development smoke
streams.

## Reconciled results

| Measure | H2-A DKW | H2-B paired IUT |
|---|---:|---:|
| Null fixtures | 11 original + 3 supplemental, 1,000 each | 11 original + 3 supplemental, 1,000 each |
| Maximum null rejections | 0/1,000 per fixture | 0/1,000 per fixture |
| Per-fixture Wilson 95% interval at 0/1,000 | `[0, 0.003827]` | `[0, 0.003827]` |
| Empirical coverage | 1,000/1,000 in every fixture | 1,000/1,000 in every fixture |
| Per-fixture Wilson 95% coverage interval | `[0.996173, 1]` | `[0.996173, 1]` |
| Power at `+0.0228` | 0/6,000 | 0/6,000 |
| Power at `+0.032` | 0/6,000 | 0/6,000 |
| Power at `+0.0442` | 0/6,000 | 0/6,000 |
| Mean interval width, all valid fixtures | 0.9784 | 1.6411 |
| Mean interval width, null fixtures | 1.0000 | 1.7190 |
| Mean interval width, continuous `+0.0442` fixtures | 0.8727 | 1.4045 |

The power denominators pool six **original pre-frozen** fixtures per gain
(two population families x
three pairing patterns); each constituent fixture separately had zero
rejections and Wilson interval `[0,0.003827]`. The 95% Wilson intervals above
are per fixture, not a pooled Type-I claim across heterogeneous populations.
The 11 eligible original null fixtures and 3 supplemental tie-null fixtures
each had zero rejections. All 32,000 original-plus-supplemental replications
covered the known contrast under both procedures; each fixture's interval is
`[0.996173,1]`. This is consistent with, but does not prove, the analytic
guarantee. The three supplemental fixtures strengthen the targeted tie
diagnostic but are not represented as a fully independent holdout.

Neither procedure's adjusted lower bound exceeded the `+0.03` MID in any of
the 32,000 valid replications. H2-B asserted equivalence in 0/32,000. Thus
the run supports neither an MID claim nor equivalence. The largest planned
gain still produced no superiority calls. H2-B widths were not intersected
with the known contrast support `[-1,+1]`; even the mean width on the
continuous `+0.0442` fixtures was 1.4045.

## Cost and reproducibility

The original 32-fixture qualification took 4.588 seconds; the three-fixture
replacement took 0.292 seconds. Combined synthetic qualification compute was
about 4.880 seconds on the current machine. This is harness cost, not
prospective or production latency. The standalone crate tests passed 5/5;
the replacement runner's smoke path completed before its freeze.

Raw outputs are retained separately:

- Original, unmodified result: `results/h2_qualification_v01.json`
  (SHA-256 `423E2C3EA62FA523FD4768CCC0CD468635F236D026E19D46029310F7B2A489E2`).
- Fresh replacement result: `results/tied_atom_replacement_qualification.json`
  (SHA-256 `E43C5002974413AACD1D72B249B423F97729061FD80F4CBF9FE4A5EEC77D0D5B`).
- Replacement population/gates: `QUALIFICATION_REPLACEMENT_PREREGISTRATION.md`.
- Pre-run executable and input freeze: `QUALIFICATION_REPLACEMENT_FREEZE.md`.
- Candidate formulas and original pre-run freeze: `PREREGISTRATION.md` and
  `FREEZE_RECEIPT.md`.

The runner and candidate source hashes are in the replacement freeze. The
canonical `stats_lock.rs` SHA-256 remained
`17D0FA92048487C50078C8509605C5B8ECD115AE7D60CC442949B81D66FA626F`;
the V02.2 wild-bootstrap source remained
`C7803E78E0541FEF5D1B67EBACC18D25A024FB711EBE55E1E4A8E67722865848`.
No prospective inputs, forecast, contender, protected panel, production
service, or canonical executable was consumed or changed.

## Explicit limitations and disposition

- Zero observed Type-I errors do not establish exact Type-I error; the
  concentration arguments, not simulation, are the validity basis.
- Both methods are too conservative for the registered effect sizes at
  `n=120`; all preregistered power gates fail.
- The dynamic empirical fractional-CVaR point estimate showed boundary bias
  in tied-tail development and replacement fixtures. This is negative
  evidence about that estimator at small samples, not a reason to change the
  estimand.
- This synthetic exercise does not calibrate the actual prospective generator
  and does not prove all possible methods are impossible.
- The tie-null replacement was selected after the original run's integrity
  audit, although its population, seeds, runner, and unchanged decision gates
  were frozen before its own execution; interpret its three results as
  targeted supplemental evidence.
- Novelty-tier target weights remain unspecified by the lock and require
  resolution before any prospective claim.

**Final branch: B — `VALID_BUT_UNDERPOWERED`.** Preserve `CVaR_0.20`, but
recommend an explicit reviewed protocol amendment making H2 descriptive at
the present design unless a justified, independently qualified, useful
procedure or larger-cluster design is proposed. H1, forecast adjudication,
and all other protocol components are unaffected. No automatic progression;
future execution still requires dual-scientist concurrence and separate
exact Owner GO.
