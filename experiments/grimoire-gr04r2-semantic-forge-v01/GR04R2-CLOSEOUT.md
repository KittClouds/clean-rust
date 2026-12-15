# GR-04R2 developmental closeout

Campaign `grimoire-gr04r2-semantic-forge-v01`. Development evidence only. Environment C is not built, nothing is promoted, and nothing is pushed, merged or tagged. Predictions: [PREDICTIONS-PA-6.md](PREDICTIONS-PA-6.md), frozen at `d34e2821` (06:06:54, 2026-12-15), before any closeout population was written.

## Freeze order (verified from commit times and file times)

| Object | Time | Order check |
|---|---|---|
| PA-5 freeze `7c6ec6e9` | 2026-12-14 22:18:39 | populations `7350101`–`7350105` written 22:18:44 onward, after it |
| PA-5 amendment `42842fca` | 2026-12-14 23:55:12 | populations `7350106`, `7350107` (declared size 192) written 2026-12-15 03:03, after it |
| PA-6 freeze `d34e2821` | 2026-12-15 06:06:54 | populations `7360101`, `7360201`, `7360202` written 06:07:12–06:07:30, after it |

The closeout composed populations are 192 tasks each (`compositions_b.py --per-source 96`). Seeds `7360103` (familiar) and `7360104` (compositions) appear in no earlier receipt.

## PA-6 scoreboard (20 claims)

Result: 18 met, 2 refuted. Thresholds were fixed in PA-6 before the run.

**Invocation (fresh stream: B `7360101`, composed `7360201`, `7360202`, compositions `7360104`; library answers at PROBE)**

| # | Claim | Observed | Result |
|---|---|---|---|
| I1 | arity-100 uses ≤0.25 of full work | 5.39M / 128.77M = 0.042 | met |
| I2 | cap-100 uses ≤0.25 of full work | 8.32M / 128.77M = 0.065 | met |
| I3 | arity-100 wrong ≤ full wrong | 17 ≤ 20 | met |
| I4 | arity-100 correct ≥ full − 2 | 258 ≥ 254 | met |
| I5 | demand-compatible selection identical to full | identical answers and work | met |
| I6 | without-wide correct ≥ full, wrong ≤ full | 257 ≥ 256; 16 ≤ 20 | met |
| I7 | cap-100 + fallback ≤0.85 of full+fallback work, within 3 correct | 0.65 of work; 483 vs 483 correct | met |

**Developed arms (witness contract primary; two composed populations of 192)**

| # | Claim | Observed | Result |
|---|---|---|---|
| D1 | witness H/F <1.00 on each composed population | composed 0.829, composed2 0.810 (intervals [0.588, 1.030] and [0.582, 1.017] include 1) | met |
| D2 | witness H/M <1.00 pooled | 0.897 [0.779, 1.010] | met |
| D3 | witness H/R ≥1.00 pooled | 1.043 [0.813, 1.400] | met |
| D4 | absolute H-over-F witness saving positive on each composed population | +18.3 ms and +14.5 ms per task | met |
| D5 | exact H/F within 0.95–1.05 on each composed population | 1.012 and 1.013 | met |
| D6 | witness H correct ≥ F correct − 1 pooled | H 153.4 vs F 151.8; H 150.6 vs F 149.8 | met |
| D7 | witness overhead over first preference ≤0.5 ms on each composed population | H: 0.11 and 0.09 ms | met |
| D8 | witness H/F within 0.95–1.05 on B `7360101` | 1.026 [0.984, 1.069] | met |

**Provenance and retention (fresh grow stream, five histories)**

| # | Claim | Observed | Result |
|---|---|---|---|
| P1 | at final episode preferred learned ≥10 wrong programs; identified learned none | preferred 20; identified 0 | met |
| P2 | competitor-unrefuted learned ≤2 wrong programs in every episode | 0, 1, 0, 0, 1 | met |
| P3 | at n=192 union answers ≥ each kept learner | prior start: union 279.4 ≥ kept-hier 278.0 ≥ kept-flat 263.0 (met). a start: union 225.8 < kept-flat 230.6 and kept-hier 271.0 (refuted). Scored refuted, because PA-6 did not restrict the start | refuted |
| P4 | revising on each new history alone loses ≥10 correct answers per episode | flat 81.3, hier 55.9 (mean of episodes 1–4) | met |
| P5 | final-episode supplied correct answers within 15 of preferred | supplied 349, preferred 332: difference 17 | refuted |

Two predictions were not what the development report implied. The development report gave revise-flat a loss of 41.6 per episode. The present `episodes` printer gives 81.3 over the same episodes 1–4. I have not reconciled the two, and P4's threshold holds under either.

## Economics (absolute, witness contract unless stated; mean ms per task)

| Population | Library-free | F | H (saving vs F, task-resampled 95%) | M (flat, size-matched) | R (recruitment, rung III) |
|---|---|---|---|---|---|
| composed `7360201` | 269.0 | 178.7 | 160.4 (+18.3 [10.9, 26.1]) | 169.8 (+8.9) | 142.1 (+36.6 [23.5, 50.5]) |
| composed2 `7360202` | 205.0 | 144.5 | 130.0 (+14.5 [6.8, 22.2]) | 138.8 (+5.7) | 123.8 (+20.8) |
| B `7360101` | 56.2 | 22.7 | 22.1 (+0.58 [0.09, 1.12]) | 21.6 (+1.0) | 20.0 (+2.7) |

- The geometric ratio and the absolute saving can disagree in sign. On B, H/F is 1.026 geometrically, but H saves +0.58 ms per task absolutely and its total-time ratio is 0.975. Both are reported; neither is hidden.
- Exact confirmation costs roughly the library-free search: F 272.7, H 272.0 ms on composed. The exact contract adds no saving.
- Certificate: H certify 519.2 ms on composed (F 534.7, R 510.4). The certificate costs about 359 ms per task beyond the witness contract for H. On composed2, H certify is 373.8 (F 387.7, R 368.9).
- **Competitor check (witness) overhead** over first preference is 0.09–0.11 ms per task for H on both composed populations.
- **Stored body size**: preq flat 14,586 bits; hierarchical encoding of preq 14,502 bits (−84); two-pass hierarchical 14,461 bits (−125 against preq flat, −0.9%). Not a material saving.
- **Expansion expenditure**: not measured as a separate quantity. The invocation timing in [receipts/dv-invocation-a001](receipts/dv-invocation-a001/profile.jsonl) covers the wide-definition base step, not expansion across all arms.
- **Lifecycle break-even (H over F, witness)**: acquisition per history from the B-source table in [receipts/dv-fresh-grow-a001/figures.txt](receipts/dv-fresh-grow-a001/figures.txt): preq 1.54 s; nest 2.68 s plus Pass II 0.30 s. I take the two-pass learner's cost as nest + Pass II = 2.98 s, so H's extra acquisition is about 1.44 s per history. Break-even: about 79 tasks on composed, 99 on composed2, and about 2,500 on B. Assumption: the two-pass cost is nest plus Pass II. This is not separately timed.
- **Recruitment comparator R** saves more than H on every population (composed +36.6 vs +18.3 ms). R's acquisition cost was not measured here, so its break-even is not given.

## Return conditions

**1. Disposition of the wide-definition pathology.** The five-parameter definition `or(Q(p0,p1),Q(p1,p2),R(p3,p4))` has two disconnected parameter groups. Its cost is the number of distinct level-1 expansions it admits, not signature evaluation. On the development stream the definition accounts for 11.7× the work (19.26M against 1.65M without it). On the fresh stream the ratio is 24× (128.8M against 5.35M). Its answers are harmful: full gives 20 wrong and without-wide 16. A per-definition budget scaled by arity (100 for arity ≤3, 100/(arity−2) above) gives 258 correct and 17 wrong on the fresh stream (without-wide: 257 and 16), at 4.2% of full's work. It is close to the without-wide answers, not identical to them. Demand-compatible selection is inert. Factorization was not implemented; its evaluation saving is bounded at about 4–6% of base-step time and does not reduce invocations. The arity budget survives as a candidate invocation policy. It is not promoted. A uniform cap of 100 also works on library answers (8.3M ops), but a cap of 1000 or an arity budget of 1000 does not reduce the cost enough to matter.

**2. Does hierarchy improve acquisition beyond matched-budget flat?** Not established. Against flat F, hierarchy reduces composed time by 18% (geometric 0.82). Against size-matched flat M, the advantage narrows to 0.90 with an interval reaching 1.01 on composed. On B, H/M is 1.015 and on familiar 1.002. Most of hierarchy's advantage over F on composed is reproduced by flat acquisition at matched size (M/F 0.91). Hierarchy is not promoted.

**3. Provenance-dependent learning and persistent errors.** At the final episode (stream of 560 tasks):

| History | Correct | Wrong | Wrong definitions learned |
|---|---|---|---|
| supplied | 349 | 21 | n/a |
| preferred (first preference) | 332 | 23 | 20 |
| competitor-unrefuted | 349 | 22 | 1 |
| identified-only | 329 | 24 | 0 |

Preferred acquisition learns persistent wrong definitions. A structurally valid definition from an incorrect interpretation does not earn authority, as the identified-only and unrefuted histories show. Competitor checking at acquisition removes most of the persistent errors (20 against 1), at a cost paid once per history (192 checks). I did not time that check separately, and I cannot compare its cost with the 0.1 ms per-task invocation witness. The data favour acquisition-time filtering for persistent errors, but economic dominance is not shown. P5 is refuted: the supplied history beats preferred by 17 correct answers, not within 15.

**4. Complete hierarchical lifecycle economics.** See the economics section. Hierarchy saves 14.5–18.3 ms per task on composed and about 0.6 ms on B. Its extra acquisition is about 1.44 s per history. Break-even is about 80–100 composed tasks and about 2,500 B tasks. The certificate costs about 359 ms per composed task beyond the witness contract. R saves more absolutely on every population.

**5. Surviving computational organs.**
- Arity-budgeted invocation: survives on fresh library answers (I1–I7). Candidate only.
- Acquisition-time competitor filtering: survives as a control against persistent errors (P1, P2).
- Witness contract: 0.09–0.11 ms overhead over first preference on composed, no loss of correct answers (D4–D7).
- Nested encoding: small body-size gain (−125 bits), no dependable time gain.
- Cumulative union retention: not surviving as a default. It meets P3 for the prior start only and carries more wrong answers (30 against 23–25 at episode 4). Its invocation work is higher (10.1M against 8.1M and 8.7M ops).
- Hierarchy as default: not surviving.

**6. Readiness for environment C.** Not ready. Hierarchy's gain over F is largely reproduced by size-matched flat acquisition, and the gain over M is not robust (interval reaches 1.01). On B hierarchy shows no geometric gain. Recruitment R is cheaper in absolute terms on every population. Retention is mixed, and the certificate dominates cost. Environment C remains withheld, as directed.

## Verification and disclosures

- **Invocation harness** `forge invocation-variants` reproduces the development run exactly ([receipts/dv-invocation-a003](receipts/dv-invocation-a003/variants.jsonl)). The development run `dv-invocation-a002` used the binary built before the harness refactor. The refactored binary has SHA-256 `d32953c2…` ([receipts/dv-closeout-binary.sha256](receipts/dv-closeout-binary.sha256)).
- **Superseded receipt**: the first unfiltered invocation run (225 correct, 37 wrong on 448 unfiltered tasks) was overwritten by the filtered rerun. Its receipt was not kept. Its numbers are not verifiable from receipts, and they are recorded here as superseded.
- **Not run**: the "expanded pruning allowances" arm needs a change to the read-only GR-04 crate, so it is not runnable here. The "matched candidate-generation expenditure" and "expanded definition content" arms were not run as separate fresh-stream arms. The `more` and `each` acquisition arms were not evaluated on fresh tasks. Pass III was not run, as the directive allows.
- **Compositions population** `7360104` has 64 tasks, not 192. It is diagnostic only and is not used for any threshold.
- **Familiar population** `7360103` (158 tasks, after filtering): H/F 0.997 and H/R 1.77 (R is cheaper on familiar tasks).
- **Earlier dev profile**: the first profile run wrote into a directory and was retried; no receipt was lost.

## Artifacts

- Invocation: [receipts/dv-invocation-a001](receipts/dv-invocation-a001/profile.jsonl) (profile), [dv-invocation-a002](receipts/dv-invocation-a002/variants.jsonl) (dev variants), [dv-invocation-a003](receipts/dv-invocation-a003/variants.jsonl) (reproduction), [dv-invocation-fresh-a001](receipts/dv-invocation-fresh-a001/variants.jsonl) (fresh variants).
- Developed and identification: [receipts/dv-closeout-a001](receipts/dv-closeout-a001/) (time.txt, economics.txt), [receipts/dv-identify-closeout-a001](receipts/dv-identify-closeout-a001/).
- Provenance and retention: [receipts/dv-closeout-grow-a001](receipts/dv-closeout-grow-a001/) (figures.txt, curves, episodes, taught).
- Runner: [receipts/dv-closeout.sh](receipts/dv-closeout.sh), log [receipts/dv-closeout.log](receipts/dv-closeout.log).
- Analysis: [analysis/closeout_economics.py](analysis/closeout_economics.py).
