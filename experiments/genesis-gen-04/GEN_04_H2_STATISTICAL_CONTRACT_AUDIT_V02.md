# GEN-04 H2 Statistical Contract Audit V02

**Disposition:** `STATISTICAL_CONTRACT_REVIEW_REQUIRED`  
**Audit scope:** Isolated, deterministic synthetic calibration of one proposed H2 inference replacement.  
**Authority boundary:** `prospective_consumed: false`; no benchmark, sealed/custody, protected, or prospective input was read or executed. The canonical V02.1 `stats_lock.rs` remains the default implementation and was not edited.

## Decision

Do **not** adopt the V02.2 studentized Mammen wild-multiplier candidate as the registered H2 test. It passed the continuous equal-CVaR fixtures but failed the predeclared calibration screen on both discrete/tied-tail fixtures. The implementation is retained as a rejected diagnostic, not wired into the default GEN-04 runner.

This audit does not qualify the V02.1 sign-flip test for the registered composite null `H0: Δ_CVaR20 <= 0`. It also does not establish that every possible wild/bootstrap or other procedure fails. The H2 contract remains unresolved; no prospective claim is unlocked by this result.

## Candidate and calibration contract

Candidate: paired studentized Mammen wild multipliers applied to paired influence values for the dynamic fractional lower-tail `CVaR_0.20` contrast. Each synthetic fixture used 120 paired clusters, 999 multiplier draws per test, and 1,000 null replicates. The fixtures were deterministic and generated inside the audit executable; the development vectors passed to its API are not used to generate the six fixture populations.

Calibration rule: nominal one-sided `α = 0.05`; a fixture passes only when the upper endpoint of its 95% Wilson interval for empirical rejection is at most `0.08`. This is a screening tolerance, not a proof of exact size control.

Fixture populations are generated from fixed seeds in the diagnostic source. The H2 pairs are constructed to have equal population lower-tail ES20: continuous uniform margins are independent or coupled by shared `U` / `1-U`; the discrete pair uses `A={0.05 (0.15), 0.65 (0.85)}` and `B={0.10 (0.10), 0.30 (0.10), 0.80 (0.80)}`; the volatile-mixture fixture compares that same `A` with constant `B=0.20`. Both discrete margins have lower-tail ES20 `0.20`; the tied fixture places the target mass boundary exactly at the quantile cutoff. H1 compares Bernoulli `{0,1}` with equal mass against `{0,0.5,1}` with probabilities `{0.25,0.50,0.25}`; both means are `0.5` while the paired marginal shapes differ.

| Synthetic null fixture | Rejections / 1,000 | Rate | Wilson 95% CI | Screen |
|---|---:|---:|---:|---|
| H1 equal-mean Bernoulli vs tri-point, nonexchangeable | 39 | 0.039 | [0.028659, 0.052869] | Pass |
| H2 equal-CVaR uniform margins, independent | 32 | 0.032 | [0.022757, 0.044825] | Pass |
| H2 equal-CVaR uniform margins, positively paired | 31 | 0.031 | [0.021924, 0.043665] | Pass |
| H2 equal-CVaR uniform margins, negatively paired | 37 | 0.037 | [0.026961, 0.050582] | Pass |
| H2 equal-CVaR discrete tied tails | 127 | 0.127 | [0.107780, 0.149075] | **Fail** |
| H2 equal-CVaR volatile mixture vs constant | 87 | 0.087 | [0.071074, 0.106086] | **Fail** |

The two H2 failures are well outside the screen: the tied-tail null rejected in 12.7% of replicates, and the volatile-mixture null in 8.7%. Passing the H1 mean fixture or the continuous H2 fixtures does not repair those failures for an H2 endpoint whose observed values can be discrete or tied.

## Interpretation and next decision

The candidate's single influence-value representation is not sufficient for the registered distributional range. In particular, CVaR's quantile/tail boundary behavior needs explicit treatment when probability mass lands at or around the cutoff. The empirical failures are the decisive evidence here; this report does not claim a general theorem that wild bootstrap inference for expected shortfall is invalid.

The expected-shortfall asymptotics literature provides useful theory but does not automatically validate this implementation: the cited treatment states continuity and strict increase at the target quantile as its standing assumption. A separate matched-pair resampling paper concerns paired mean-type statistics, not this CVaR contrast. Any next candidate therefore needs a derivation for the registered H2 estimand and calibration over the actual tie/atom cases, not an analogy to a neighboring method.

Next permitted design choices are: (a) derive and calibrate tie-aware/directional inference for the same CVaR estimand; (b) propose a conservative finite-sample procedure and quantify its power; or (c) ask the scientists and owner to amend the estimand/null claim. None may be silently substituted into the frozen contract. A protocol amendment requires the stipulated dual-scientist concurrence; any future prospective execution still requires its separate exact Owner GO and all custody gates.

## Reproducibility and artifacts

- Diagnostic source: `crates/gen_04_qual/src/stats_lock_v02_2.rs` — SHA-256 `c7803e78e0541fef5d1b67ebacc18d25a024fb711ebe55e1e4e8a67722865848`.
- Isolated runner: `crates/gen_04_qual/src/bin/audit_h2_wild_bootstrap.rs` — SHA-256 `851bae4e2941de4058d30ec0b1ffa548c5575eccc4de7cc4682f59955f0be145`.
- Machine-readable result: `results/gen04_h2_wild_bootstrap_candidate_audit_v01.json` — 3,304 bytes; SHA-256 `fbf3240556aca2ffc58b8fa52456739db888e43e4350b8f14ed3f6791a287dc9`.
- Canonical V02.1 statistical engine (`stats_lock.rs`) SHA-256 at audit time: `17d0fa92048487c50078c8509605c5b8ecd115ae7d60cc442949b81d66fa626f`.
- Tests: workspace `cargo test` passed 8/8 unit tests (4 candidate diagnostic tests and 4 default-harness tests). The candidate tests assert the tied-tail and volatile-mixture calibration failures; they do not turn those failures into a passing qualification.
- Build output was directed to `D:\phoenix-target-overgraph\gen04-v02_2`; no target artifacts were written into the experiment tree.

## References

- Zwingmann & Holzmann, *Asymptotics for the expected shortfall*, [arXiv:1611.07222](https://arxiv.org/abs/1611.07222). The article's stated standing assumption is continuity and strict increase at the target quantile; it therefore motivates care rather than validating the present tie-heavy candidate.
- Konietschke & Pauly, *Bootstrapping and permuting paired t-test type statistics*, [Statistics and Computing](https://link.springer.com/article/10.1007/s11222-012-9370-4). This is background on paired mean-type resampling, not direct validation of CVaR inference.
