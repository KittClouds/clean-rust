# FIREFLY inheritance, recruitment and economics (AE-03E)
Covers the commissioned FIREFLY-INHERITANCE-REPORT, EXPERIENCE-RECRUITMENT-ECONOMICS and RECIPIENT-SENSITIVE-ACQUISITION-REPORT.
Evidence: `manifests/e_economics_summary.json`. Timings are provisional (shared host).

## Inherited mechanisms (not weights)
| Source | Mechanism or failure carried in | How AE-03 used it |
|---|---|---|
| SBP-15 CA-3 | rank selection beat blind by 18.9 %, but only paid when retention covered validation cost; static solvers tie when geometry is known | every selector is compared with a fixed design, not only with random |
| SBP-15 CA-4 | teaching saved ~46 %; no break-even in high-noise regimes | break-even reported by regime, including "never" |
| SBP-13 | identity retraction twins | retraction tested against history replay |
| FPI / SEAM-02 | redundant-update collapse; unauthenticated pending tail | replay dedup by capture id; whole bundle authenticated |
| DV WM-01C | exact stopping certificates cut work at zero parity loss; abstention limits corruption damage | exact redundancy certificate as a recruitment rule |

No FIREFLY code or weights were reused, and no claim about FIREFLY itself is made here.

## Recruitment: which offered observations are worth buying?
40 offers from a repetitive world, n=4.

| Policy | bought, noise-free | accuracy | bought, noise 0.1 | accuracy |
|---|---|---|---|---|
| unconditional | 40 | 1.000 | 40 | 1.000 |
| novelty threshold | 14.6 | 1.000 | 14.6 | 1.000 |
| exact redundancy certificate | **2.3** | **1.000** | 17.6 | 1.000 |
| uncertainty-driven | 2.3 | 1.000 | 4.6 | 0.965 |
| expected-risk-driven | 2.3 | 1.000 | 3.2 | 0.895 |
| learned gate (logistic) | 2.3 | 1.000 | 3.8 | 0.940 |

- Noise-free: the redundancy certificate removes 94 % of purchases with no loss. Nothing learned is needed.
- With noise nothing is ever certainly redundant. Cheaper policies trade accuracy for purchases; the learned gate sits between the two hand rules and is dominated by neither.
- A novelty threshold throws away corroboration (a repeated input gives a fresh noisy outcome). It did not lose accuracy here only because 14.6 distinct inputs were already plenty.

## Recipient-sensitive acquisition
Recipients already know each output uses one of two sources (n=8).

| Experiments chosen using | observations needed |
|---|---|
| this recipient's own posterior | 1.30 |
| a generic uniform prior | 2.62 |
| a fixed position code | 2.62 |
| random | 4.06 |
| **another recipient's posterior (sham)** | **11.74** |

Sensitivity saves 1.3 observations; a wrong profile is far worse than none. Selecting with the recipient's own posterior is ordinary active system identification. **No separate teaching mechanism is shown**, and the profile was read directly: eliciting it must cost less than 1.3 observations to pay.

## Break-even
Investment: about 51 s to fit the learned proposal (5.8 s for the learned gate). Net saving per task = baseline cost − (observations × (price + planning time)), baseline = the better of random and fixed design.

| Territory | exact / search selectors | learned selectors: tasks to repay fit |
|---|---|---|
| noise-free full observation (T1, N8, N12) | never — the fixed code is already optimal | never |
| noisy, small (T3) | immediate at ≥ 10 ms per observation | ~26 at 1 s; ~16,000 at 10 ms; never at 10 µs |
| noisy, large (N12) | random-32 + exact: immediate at ≥ 10 ms | ~26–40 at 1 s; never at ≤ 10 ms |

Regimes: **favourable** — expensive physical observations; **moderate** — cheap exact selectors pay, learned ones barely; **unfavourable** — observations cheaper than planning; **never** — a fixed design already identifies as fast. In every regime some exact-scoring method does at least as well as learned selection. Learned + exact needs slightly fewer observations than random-32 + exact on noisy N12 (6.69 against 6.84), but coordinate ascent needs fewer still (6.49) and plans faster.

## Not measured
Failed physical experiments, memory pressure, retraction cost at scale, revalidation after generation change. Calibration cost is stated as a threshold, not measured.
