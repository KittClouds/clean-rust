# GEN-04 H1 statistical qualification v01

**Disposition: C — `H1_CONFIRMATORY_INFERENCE_NOT_QUALIFIED_AT_N120`; recommend descriptive GEN-04.**  
**Authority used:** isolated synthetic-only research under Owner GO.  
**Prospective data:** none consumed.  
**Canonical executable, original forecasts, and production:** not modified.  
**Candidate and criteria:** frozen before qualification in `FREEZE_RECEIPT.json` and `PREREGISTRATION.md`.

## Executive result

The paired stratified Welch–Satterthwaite candidate is substantially more informative than the current bounded SEBB reference at N=120, but it **fails the frozen qualification**. The principal failures are weak small-cell coverage evidence, false equivalence at the H1 margin in rare-event data, and failure to achieve the preregistered power floor consistently across pairing structures. It also misses a Type-I acceptance threshold in one N=600 diagnostic fixture. Since the candidate is a t approximation rather than a finite-sample distribution-free procedure, empirical performance on this finite synthetic family cannot repair those failures or justify arbitrary-distribution claims.

The current SEBB reference is conservative and passed the tested coverage/error checks, but it made no H1 superiority or MID calls at N=120, even at the historical developmental gain `+0.1765`. It is valid-looking but not useful at the original design under this qualification.

**Decision:** Do not retain H1 as a confirmatory endpoint at the original 120-world design on this evidence. Prepare the descriptive-H1/descriptive-H2 amendment in `CONSOLIDATED_AMENDMENT_PROPOSAL.md` for dual-scientist review. This is not prospective execution authorization.

## Population, unit, and inference

The frozen V02.1 lock specifies 120 independent world clusters, 20 per G1–G6 stratum, balanced N1–N3, and approximately eight queries per world. It does not specify target-mixture weights for N1–N3. The experiment froze the proposal `N1=N2=N3=1/3`, with `1/6` per G stratum and `1/18` for each crossed cell. This matches the balanced allocation but remains an amendment proposal; the canonical lock was not edited.

The unit of analysis is the world. Each world yields a paired bounded difference `D=POOLED-ORD` in `[-1,1]`. The 18 target-cell means receive fixed equal weights. Queries inside a world are not treated as independent replicates. N=120 is the primary design; N=300, 600, and 1,200 are diagnostic only.

The candidate estimates the fixed-weight paired mean and its variance from the 18 within-cell sample variances, then uses a Satterthwaite effective degrees of freedom and Student-t quantiles. That construction is an approximation based on the distribution of the weighted stratum means; it has no arbitrary-distribution finite-sample guarantee. This distinction is central at N=120, where each crossed cell contains only six or seven worlds. The comparator is the unmodified stratified empirical-Bernstein-Bennett (SEBB) implementation from `h2-power-v02/src/math.rs`, applied to the exact same paired differences with support width 2.

Superiority is `Delta>0`; H1 MID is `Delta>0.05`. Alpha `.05` is evaluated as the proposed H1-only confirmatory level, with `.025` sensitivity. A 95% two-sided interval uses `.025` in each tail. Equivalence is evaluated separately with TOST margin `[-.025,+.025]`; alpha `.05` corresponds to a 90% interval and alpha `.025` is the 95% sensitivity. Nonsignificance is never treated as equivalence.

The Welch/Satterthwaite approximation is the classical unequal-variance t approach, not an exact small-sample theorem for the discrete/skewed stress cases ([Welch 1947](https://www.dcscience.net/welch-1947.pdf)). The SEBB comparator follows the stratified bounded-mean construction used in the existing code; see Theorem 4.5 of the primary SEBB paper ([IJCAI 2021](https://www.ijcai.org/proceedings/2021/0011.pdf)).

## Qualification workload and integrity

The frozen suite contains six independently authored families: smooth continuous; skewed, tied, unequal marginal distributions; rare-event Bernoulli; heterogeneous cell effects; near-degenerate continuous; and deterministic zero variance. Each is evaluated with comonotone, independent, and countermonotone arm pairing, across true differences `-0.10, -0.04, -0.025, 0, +0.025, +0.04, +0.05, +0.06, +0.10, +0.1765`, at N=`120, 300, 600, 1,200`. There are 2,000 Monte Carlo replications per exact fixture, 720 generated fixtures, 1.44 million synthetic datasets, and 1,440 method-result rows. Both methods were evaluated on each generated paired dataset. A deterministic SplitMix64 seed namespace was fixed in the frozen source. No previously exposed H1 data fixture was reused.

Release execution took **27.246 seconds** on an AMD Ryzen 7 5800X3D (8 cores/16 threads, 31.9 GiB visible memory); output was JSON-parsed and contained all 1,440 expected rows. The sample-size grid generated 799.2 million paired world differences across all replications. Fifteen unit tests passed before freeze; smoke mode produced 16 rows from 100 replications per fixture. Exact source, executable, and output identities are indexed in `EVIDENCE_INDEX.md`.

## N=120 primary results

Rates below are averages over the 15 non-zero-variance family-by-pairing fixtures at that effect size, unless marked as a worst/minimum fixture. They are descriptive averages, not the acceptance rule; gates were applied per fixture.

| Endpoint / true gain | Welch alpha .05 | Welch alpha .025 | SEBB alpha .05 / .025 |
|---|---:|---:|---:|
| H1 superiority, `+0.06` | 60.06% | 53.39% | 0% / 0% |
| H1 superiority, `+0.10` | 74.05% | 70.20% | 0% / 0% |
| H1 superiority, `+0.1765` | 83.96% | 82.21% | 0% / 0% |
| MID (`Delta>.05`), `+0.06` | 19.86% | 16.73% | 0% / 0% |
| MID (`Delta>.05`), `+0.10` | 49.03% | 40.78% | 0% / 0% |
| MID (`Delta>.05`), `+0.1765` | 78.10% | 74.68% | 0% / 0% |

For Welch, the mean 95% interval width over the 18 null family/pairing fixtures was `0.7436`; SEBB's was `1.2591`. Across all N=120 fixtures, mean widths were `0.6505` and `1.2602`, respectively. Welch is much sharper, but its benefit is uneven: the frozen zero-variance rule returns `[-1,1]` when the estimated paired variance is numerically zero. This happened in the smooth and near-degenerate comonotone configurations, producing zero power even at large positive gains. The rule was deliberately frozen to avoid converting an unobserved-tail risk into a zero-width certainty claim.

### Error control, coverage, and equivalence

| N | Welch superiority Type-I max observed / max Wilson upper (.05) | MID false-call max observed / max Wilson upper (.05) | 95% coverage min observed / min Wilson lower | Welch preregistered gate failures: Type-I .05/.025; coverage; equivalence .05/.025 |
|---:|---:|---:|---:|---:|
| 120 | 5.65% / 6.75% | 5.35% / 6.42% | 92.65% / 91.42% | 0 / 0; 2; 2 / 0 |
| 300 | 5.85% / 6.97% | 5.60% / 6.70% | 92.95% / 91.74% | 0 / 0; 2; 3 / 2 |
| 600 | 6.45% / 7.61% | 5.95% / 7.07% | 92.30% / 91.05% | 1 / 1; 4; 3 / 2 |
| 1,200 | 5.70% / 6.80% | 5.90% / 7.02% | 93.55% / 92.39% | 0 / 0; 0; 2 / 2 |

At N=120, the two 95%-coverage gate failures were rare-event/comonotone at true `Delta=-0.10` (1,859/2,000 covered; Wilson lower `.9174`) and heterogeneous-cell/comonotone at `Delta=+0.06` (1,853/2,000; lower `.9142`). The point coverages exceed `.92`, but the pre-frozen confidence-bound requirement did not pass.

For equivalence at N=120, true `Delta=0` was recognized as equivalent in only **11.39%** of the tested fixture/replication average. Worse, at the equivalence boundaries, the rare-event/comonotone fixture falsely declared equivalence in 209/2,000 (`10.45%`, Wilson upper `.1187`) at `Delta=-.025`, and 206/2,000 (`10.30%`, upper `.1171`) at `Delta=+.025`. That fails the frozen equivalence error gate. Alpha `.025` sensitivity also fails the equivalence gate in diagnostic N=300, 600, and 1,200 fixtures.

The N=600 Type-I exception was the tied-skew/countermonotone null: 129/2,000 (`6.45%`, Wilson upper `.0761`) at alpha `.05`, and 75/2,000 (`3.75%`, upper `.0468`) at alpha `.025`. This is outside the N=120 primary design but fails the preregistered all-size stress gate.

MID false-call controls passed at all four totals. At N=120, the maximum observed MID false-call rates were `5.35%` at alpha `.05` (maximum Wilson upper `.0642`) and `3.00%` at alpha `.025` (upper `.0384`); the corresponding observed maxima at N=`300, 600, 1,200` were `5.60%, 5.95%, 5.90%` for alpha `.05`, all below the frozen upper-bound threshold.

SEBB covered the truth in all 2,000 replications of every tested fixture, made no H1 or MID rejection at N=120, and made no false equivalence call at N=120. This finite-sample behavior is consistent with its conservatism, not evidence of useful power.

### Per-fixture primary-design utility gates

The frozen gates required, for every eligible N=120 family/pairing fixture, superiority-power Wilson lower bound at least `.50` for `+0.10`, at least `.80` for `+0.1765`, and MID-power lower bound at least `.80` for `+0.1765`.

- Superiority at `+0.10`: **3/15 fixtures failed**. These were smooth/comonotone, near-degenerate/comonotone, and heterogeneous/countermonotone.
- Superiority at `+0.1765`: **3/15 failed**: smooth/comonotone and near-degenerate/comonotone (constant paired differences trigger the frozen fallback), plus heterogeneous/countermonotone.
- MID at `+0.1765`: **6/15 failed**. In addition to the two nonzero-variance comonotone cases, rare-event/independent, rare-event/countermonotone, heterogeneous/independent, and heterogeneous/countermonotone did not achieve the required lower-bound power.

The average powers in the preceding table do not rescue these failures: the design has to work across the declared pairings and population stresses, not just in a favorable average. At `+0.06`, H1 superiority is only a sensitivity result; MID power remains especially low because the true effect is only `.01` above its `+.05` boundary.

The following N=120 family view shows where performance comes from. Power entries average across that family's three pairing structures; they do not replace the per-pairing gates.

| Synthetic family | Mean 95% coverage | Minimum fixture coverage | Maximum superiority null rate | Mean superiority power `+0.10` | Mean superiority power `+0.1765` |
|---|---:|---:|---:|---:|---:|
| Smooth continuous | 96.88% | 94.25% | 5.40% | 64.07% | 66.67% |
| Skewed/tied unequal margins | 94.96% | 93.85% | 5.65% | 99.30% | 100.00% |
| Rare-event Bernoulli | 95.47% | 92.95% | 4.70% | 75.35% | 96.70% |
| Heterogeneous cell effects | 94.91% | 92.65% | 5.05% | 64.87% | 89.77% |
| Near-degenerate continuous | 96.75% | 93.80% | 4.95% | 66.67% | 66.67% |
| Deterministic zero variance | 100.00% | 100.00% | 0.00% | excluded from power gate | excluded from power gate |

## Larger-N diagnostic frontier

The larger totals were diagnostic and did not change the primary decision. For `+0.1765`, Welch average N=120 superiority power across the 15 eligible fixtures was `83.96%`, `86.54%`, `86.67%`, and `86.67%` at N=`120, 300, 600, 1,200`; the plateau is caused by the frozen fail-closed constant-difference cases. The SEBB reference averaged `0%`, `0.22%`, `92.82%`, and `99.99%` at those totals. Thus a much larger population can make the conservative reference useful for the historical large effect, but that does not qualify N=120 or establish adequate sensitivity at `+.06`/`+.10`. No population increase is recommended or authorized by this result.

## Acceptance decision and limitations

The Welch candidate passes the N=120 per-fixture superiority and MID Type-I thresholds, but fails required 95% coverage, equivalence error, and per-fixture power gates. Its Type-I stress gate also fails at N=600. The candidate therefore **does not meet the frozen qualification criteria**. In particular, an average power above 80% at the historical effect is not sufficient when some specified pairings have zero power and the MID test misses its target in 6 of 15 eligible fixtures.

SEBB is the defensible bounded reference but is unusably conservative at N=120: zero superiority/MID calls at every tested gain through `+.1765`. The Welch approximation is informative enough to retain as an exploratory diagnostic, but not qualified for confirmatory claims under the declared stress envelope. No empirical synthetic study can establish its validity for every arbitrary bounded population.

The proposed disposition is **Branch C**: amend GEN-04 to descriptive H1 and descriptive H2 at N=120 unless dual-scientist review identifies a separately justified and prospectively frozen procedure. Keep the H2 `CVaR_0.20` estimand exactly intact as descriptive; preserve all forecast commitments without opening, replacing, or adjudicating them here. The original confirmatory claims are not silently replaced by a different endpoint.

## Containment

The task modified only this isolated experiment package and its separate target directory. It did not access prospective inputs, unseal or alter GEN-05 forecasts, modify the canonical V02.1 executable/lock, tune contenders, change production, or authorize GEN-04 execution. Any next step requires dual-scientist review of this evidence and amendment, followed by separate Owner authorization for any prospective activity.
