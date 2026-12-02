# GEN-04 Developmental V02 — Mechanism Discrimination Report

Run `gen04-dev-v02-mechanism-discrimination-20261129` is a synthetic, known-exposure developmental study. It is not an independent qualification or a natural-prose result. Track II remains deferred.

## Frozen design and custody

- 120 worlds, 600 paired families, 1200 queries, 16,704 passages; 20 worlds per G1–G6, 40 per N1–N3, all 18 crossed cells present.
- Per-world corpus size: 139–140 passages (mean 139.2); nominal candidate pools ranged 2–136 (mean about 50–55, arm-dependent), while returned menus were capped at 24.
- Five predeclared mechanisms (M01, M04.1, M05.2, M06.1, M06.2), each with 24 families in each of five conditions: opportunity, negative control, adversarial, composition and unavailable boundary. Exact rationale and paired query/witness identities remain in the frozen bundle and manifest.
- Six frozen contenders × six established resource regimes. No contender or scoring rule changed. V01 is untouched. The coordinator had seen V01, so no independent qualification claim is made.
- Frozen input `e53146a789f92e100309e38860b57861860fa661956d35f7340fecc68b7319aa`; opportunity manifest `2757e73bc9c5f2c2895bca9423579c4fd2ca688ff0bc3b117885168f6f0e3b40`; execution freeze `80aa8c5d78e1762b0ffc5cac53431ec4f6923f344f3ca21713711b8516cc0e0b`; run receipt `664a1e9af69639392d1977fa68e33aec973afc8810624a5e5d2d39d020c48d15`.

## Main result and evidence-loss location

NominalPrimary counts below condition on the 960 queries with a complete witness in the synthetic corpus; each arm also had the same 240 unavailable-boundary queries.

| Arm | Pool-complete | Menu-complete | Budget-feasible | Delivered |
|---|---:|---:|---:|---:|
| OPT-DEV-ORD | 960/960 | 900/960 | 960/960 | 900/960 |
| OPT-DEV-ORD+META | 912/960 | 900/960 | 960/960 | 900/960 |
| OPT-DEV-POOLED | 960/960 | 900/960 | 960/960 | 900/960 |
| OPT-DEV-POOLED+META | 912/960 | 900/960 | 960/960 | 900/960 |
| OPT-GEN | 960/960 | 904/960 | 960/960 | 904/960 |
| OPT-GEN+META | 912/960 | 904/960 | 960/960 | 904/960 |

- At NominalPrimary, each naked arm found a complete witness set in the candidate pool for all 960 witnessed query cases; menu delivery was 900/960 for ORD and POOLED, and 904/960 for GEN. All witnessed sets were oracle-feasible under the 24-item/32-KiB/1,500-token budget.
- Metadata arms retained a complete set in the pool for 912/960 witnessed queries. Their 48-query deficit is confined to the M06.1 adversarial validity-conflict condition; in the clean ORD+META vs ORD pair, all 48 intended witnesses were present in the naked pool and absent after metadata hard filtering.
- On witnessed cases, downstream packing delivered every complete set already present in the returned menu: no separate post-menu packing failure was observed. The observed ordinary losses were menu/ranking losses; M06.1 adversarial losses were at candidate acquisition.
- All 240 unavailable-boundary queries remained incomplete by construction. Overall query delivery rates therefore use 1,200 as denominator; witnessed-only rates use 960.

## Mechanism findings

Predeclared enabled query-variant opportunities (family flags × configured arms × two paired variants) were M01 768, M04.1 384, M05.2 288, M06.1 432 and M06.2 288. These are opportunity counts, not actual branch-call counts: the frozen runner did not emit per-candidate mechanism invocation telemetry. The report therefore gives functional output proxies where paired contrasts permit them and does not invent activation counts.

| Mechanism | Opportunity / controls | Adversarial or composition finding | Disposition |
|---|---|---|---|
| M01 grouped complementarity | All 48 opportunity query-variants had complete sets in the menu and were delivered; negative controls stayed correct. | The long-fragment competition did not evict a witness in these constructed opportunities. No direct branch counter exists. | Available but no demonstrated delivery lift. |
| M04.1 compound alias | The 48 alias opportunities delivered in all arms; baseline was already sufficient. | Both orientations of the `a_bc` vs `ab_c` collision were delivered with positive target-minus-foil margin in all arms. No false boundary inversion observed. | No incremental delivery lift; exact branch activation is not separately logged. |
| M05.2 passive relation | Opportunity delivery was 44/48 in every arm; the frozen M05.2 addition did not rescue those four misses. | In the role-swap adversarial set, GEN bundle delivery was 44/48 versus POOLED 40/48; four individual queries/families improved, none regressed. All four were in G3/G4 × N2/N3. This is not an isolated M05.2 effect because M01 alpha also changes between those arms. | Suggestive bounded rescue, attribution confounded. |
| M06.1 validity filtering | For the valid-time opportunity, metadata arms put the correct witness first (48/48); naked arms delivered all 48 but averaged target rank 1.5. Negative controls remained complete. | In the deliberate metadata-conflict adversary, the isolated ORD+META contrast removed all 48 intended witnesses from the candidate pool; naked ORD had all 48 in-pool. Delivery was already zero from menu ranking in naked ORD, so the harmful change appears at discovery, not final delivery. | Active, useful when metadata agrees; harmful when metadata conflicts with declared witness truth. |
| M06.2 text-stale cue | Current/history and composition query pairs were delivered in all arms. | In the adversarial stale-label conflict, all queries still delivered, but the POOLED/GEN bundle ranked the stale-marked target at rank 2 in 24/48 cases versus rank 1 under ORD. This bundled comparison cannot isolate M06.2. The false-stale adversary therefore showed ranking harm without delivery loss. | Potentially active; no isolated effect estimate and no delivery harm observed. |

### Paired orientation records

| Family | Query orientation A → required witness | Counterfactual orientation B → required witness |
|---|---|---|
| M01 | Query term groups in original order → two complementary fragments | Same groups reversed → same complete two-fragment set |
| M04.1 adversarial | `a_bc accepted` → the `a_bc` record; `ab_c rejected` is foil | `ab_c rejected` → the `ab_c` record; `a_bc accepted` is foil |
| M05.2 adversarial | `operator opened valve` → `valve was opened by operator` | `valve opened operator` → `operator was opened by valve` |
| M06.1 temporal | `as_of_1500000` → early 1–2M revision | `as_of_2500000` → later 2–3M revision |
| M06.1 conflict | `as_of_1500000` → declared witness tagged valid 2–3M | `as_of_2500000` → declared witness tagged valid 1–2M |
| M06.2 | Current `active` query → current record | Historical `retired` query → superseded historical record; M06.2 should stand down |

## G5 physical packing and resource stress

At G5 NominalPrimary, the naked arms each delivered 144/160 witnessed queries; 16 witnesses were missing from the 24-item menu, while all 160 were pool-available and byte/token-feasible. No post-menu packing loss or budget-infeasible witnessed set occurred. The six regimes changed used-token maxima (e.g. ORD: 1426 nominal, 576 TokenStress, 1188 ByteStress, 2857 Loose) but did not change delivery counts. The resource-stress regimes were applied, but they did not bind an otherwise feasible witnessed set; this cohort produced no G5 physical packing failure. The observed G5 losses were ranking/menu eviction.
All 36/36 frozen arm-regime combined resource gates passed. Allocation controls: positive=True (1 allocation, 152 bytes); free=True (zero calls/bytes). Direct pack had 1,200 checks per arm-regime and zero allocation/reallocation calls. Maximum observed world p95 latency was 92.1 µs; maximum index footprint was 202,013 bytes.

| Arm | Passing regimes | Median world-p95 (µs) | Max world-p95 (µs) | Max index (bytes) | Full-op alloc calls | Allocated bytes |
|---|---:|---:|---:|---:|---:|---:|
| OPT-DEV-ORD | 6/6 | 21.0 | 42.1 | 184,502 | 8,016 | 301,416 |
| OPT-DEV-ORD+META | 6/6 | 21.3 | 42.0 | 190,062 | 8,016 | 301,416 |
| OPT-DEV-POOLED | 6/6 | 52.5 | 92.0 | 193,009 | 33,144 | 1,159,920 |
| OPT-DEV-POOLED+META | 6/6 | 49.9 | 88.8 | 198,569 | 33,144 | 1,159,920 |
| OPT-GEN | 6/6 | 52.4 | 92.1 | 196,453 | 33,144 | 1,159,920 |
| OPT-GEN+META | 6/6 | 50.2 | 87.8 | 202,013 | 33,144 | 1,159,920 |

## Descriptive estimands, transfer, and interpretation

Target-cell weighted H1 (`POOLED − ORD`) was 0.000000; H2 fractional lower-tail `CVaR_0.20(GEN − POOLED)` was 0.000000. No inferential classifications were emitted. H2 is a composite family utility endpoint, not raw completion; 24 family utility deltas were positive and none negative, but those changes did not move its lowest 20% point estimate.
- The only complete-delivery gain over POOLED was four query variants in the M05.2 adversarial family cell (G3/G4, N2/N3). There were no observed query-level regressions for this bundled comparison. Transfer is therefore narrow, not across all G/N cells.
- The M06.1 isolated metadata-vs-naked effect reproduced across all six G axes and all three N strata in its adversarial condition. Cell-level counts, all mechanism/condition cells, per-family outcomes and all six resource regimes are preserved in the companion machine-readable audit and full execution report.
- The main summary contained an attribution error: it said GEN adds M05.2 while holding M01 fixed. The frozen config actually changes M01 from `Combined(0.25,0.25,0.25)` in POOLED to `Combined(0.25,0.10,0.25)` in GEN. The M05.2 improvement above is consequently association, not isolated causal evidence.

## Instrument and attribution limitations

- Frozen runner did not emit per-candidate mechanism invocation flags. Arm membership, predeclared trigger eligibility, candidate/menu status and paired outcome contrasts are observable; exact runtime activation frequencies for M01, M04.1, M05.2 and M06.2 are not directly instrumented.
- The D4 non-agentive-`by` semantic guard checked zero queries, so it was not tested. The D4 meta-policy `false_demotion` counter flags any incomplete matching query without identifying which mechanism executed; its 48 flags per arm/regime reproduce the M06.1 adversarial failures and must not be read as 48 M06.2 demotions.
- The `stale_evidence_excluded` output measures structured `is_stale_revision`/foil annotations, not the text-prefix stale cue consumed by M06.2. It is not an M06.2 trigger counter.
- The frozen family sensitivity endpoint was not populated: every constructed query pair is tagged `mechanism_counterfactual`, while the runner only accumulates sensitivity for `pair_contrast_type == true_bag_identical`. Thus no official family sensitivity denominator exists in this run; `witness_minus_foil_score` and paired positive-margin counts in the post-run audit are explicitly non-equivalent diagnostics. H2 utility consequently used the frozen runner's no-sensitivity renormalization.
- M01, M04.1 and M06.2 are bundled with other configuration changes; their effects are not independently identified. M05.2 is also confounded as described. Only ORD+META vs ORD isolates M06.1.
- The synthetic cohort was opportunity-enriched, generated from known mechanism templates, and coordinator-exposed through V01. No arbitrary-note, natural-prose, human-validated, or protected-holdout claim follows.

## Conclusion

Developmental V02 shows one bounded useful behavior: GEN's frozen bundle retrieves four additional role-confusable adversarial query variants, but the M05.2-specific contribution is not identified. M06.1 clearly improves valid-time ordering when metadata agrees and removes intended witnesses when metadata contradicts the frozen truth. M06.2 shifts adversarial ranking without losing final delivery. M01 and M04.1 opportunities were already solved by the incumbent. G5 exposed menu competition but no physical packing failure. The statistical aggregate H1/H2 remains null. These are mechanism-discrimination results with explicit attribution/instrument limits, not qualification or a promotion basis.

## Artifact references

- Full query/family report: `experiments\genesis-gen-04\developmental-results\v02\gen04-dev-v02-mechanism-discrimination-20261129-report.json` (SHA-256 `664a1e9af69639392d1977fa68e33aec973afc8810624a5e5d2d39d020c48d15`).
- Machine-readable post-run audit: `experiments\genesis-gen-04\developmental-results\v02\gen04-dev-v02-mechanism-discrimination-20261129-postrun-audit.json`.
- Frozen input: `experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\track1_bundle.json`; manifest: `experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\mechanism_opportunity_manifest.json`; execution lock: `experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\execution_freeze.json`.
- Post-run analysis script SHA-256: `3b86f9105d740480953fecf2ca0966c3c981660140d7bf95b0eb994f1d4eee0b`.
