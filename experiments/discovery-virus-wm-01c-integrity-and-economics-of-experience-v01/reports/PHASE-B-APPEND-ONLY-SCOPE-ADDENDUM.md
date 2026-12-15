# Phase B Append-Only Scope & Reconciliation Addendum (Stage C0 & C0-B)

> **Append-Only Governance:** `discovery-virus-wm-01b-architecture-of-remembering-v01` remains bitwise untouched. All reconciliations below are empirically measured by executing `src/bin/wm01c_c0_reconcile.rs` against frozen `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`) and the `486` authorized natural documents (`326 DA-REG` + `160` clean `DA-SELECT`; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped).

## 1. C0.1 Exact Transition Unit Reconciliation (`94 vs 89` & `315 vs 340`)

Under `DR7_SP7_RG3_OFFLINE`, every candidate whose disposition changes (`d_0 != d_1`) falls into one of three exact algebraic weight classes with respect to Phase B's four transition counters `(r, l, a, f)`:
- **Weight-1 (`W_1`) single-event transitions:** `Neg -> TP` (`+1 r`), `TP -> Neg` (`+1 l`), `Neg -> FP_ver` (`+1 a`), `FP_ver -> Neg` (`+1 f`).
- **Weight-2 (`W_2`) simultaneous double-event swaps on ONE candidate:** `FP_ver -> TP` (`EntityTyped(wrong) -> EntityTyped(gold)`, incrementing **both `f` and `r`**) and `TP -> FP_ver` (`EntityTyped(gold) -> EntityTyped(wrong)`, incrementing **both `l` and `a`**).
- **Weight-0 (`W_0`) zero-`r/l/a/f` transitions:** `FP_A -> FP_B` (`EntityTyped(wrong_A) -> EntityTyped(wrong_B)`), and on partially annotated Re-DocRED spans `Neg -> Unknown` (`unk_add`), `Unknown -> Neg` (`unk_rem`), and `Unknown_A -> Unknown_B`.

Exact identities verified with **0 unexplained candidates**:
- `disp_changed == W_1 + W_2 + W_0`
- `r + l + a + f == W_1 + 2 * W_2`
- `disp_changed - (r + l + a + f) == W_0 - W_2`

| Partition (`DR7_SP7_RG3_OFFLINE`) | Considered (`g>0`) | Nonzero `Δz` | `disp_changed` | `r+l+a+f` | `Diff` | `W_1` (`r_only/l_only/a_only/f_only`) | `W_2` (`FP->TP` / `TP->FP`) | `W_0` (`FP_A->FP_B` / `Neg->Unk` / `Unk->Neg` / `Unk_A->Unk_B`) | `D_event (l+a)` vs `D_unique` | Unexplained |
|---|---:|---:|---:|---:|---:|---|---|---|---|---:|
| `DA-SELECT (160)` | 389 | 389 | **94** | **89** | **`+5`** | `17` (`0/1/13/3`) | `36` (`31` / `5`) | `41` (`37` / `2` / `0` / `2`) | `24` vs `19` | **0** |
| `DA-REG (326)` | 1802 | 1802 | **315** | **340** | **`-25`** | `54` (`4/0/35/15`) | `143` (`129` / `14`) | `118` (`118` / `0` / `0` / `0`) | `63` vs `49` | **0** |

Exact-span output changes are `0` on both `DA-SELECT` and `DA-REG` (`alpha_exist = 0.0`). On `DA-REG` (`partially_annotated = false`, zero `Unknown` spans), `W_2` swaps (`129` `FP->TP` + `14` `TP->FP` = `143`) exceed `W_0` wrong-type swaps (`118` `FP_A->FP_B`) by `25`, yielding `315 - 340 = -25`. On `DA-SELECT`, `W_0` (`37` `FP_A->FP_B` + `2` `Neg->Unk` + `0` `Unk->Neg` + `2` `Unk_A->Unk_B` = `41`) exceeds `W_2` (`31` `FP->TP` + `5` `TP->FP` = `36`) by `5`, yielding `94 - 89 = +5`.

## 2. C0.2 Acquisition Cap Semantics (`CAP0` vs `CAP1`)

- Full report: `reports/ACQUISITION-CAP-SEMANTICS-ATLAS.md`.
- Across all `486` authorized natural documents (`DR7_SP7_RG3_OFFLINE`): `3` docs have any `CAP0` vs `CAP1` edge diff (`7475` missing `CAP1` edges), `71` candidate witness-bundle diffs, `0` correction-value diffs, and **`0`** final recognition decision diffs (`0.00 pp` Joint F1 delta).
- Across the `16`-fixture synthetic near-cap adversarial suite (`M = 47, 48, 49, 64` for `AQ0`/`AQ1` and `prod = 575, 576, 577, 600` for `AQ2b`/`AQ2c`), parity is **0/0** at or below cap, while above cap `CAP1` diverges with **`48`** decision diffs (`DR7_SP7_RG3_OFFLINE`). Phase C therefore tracks `CAP0` and `CAP1` explicitly as distinct semantic contracts in `manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json`.

## 3. C0.3 Quality-Economics Identity Manifest

- Committed in `manifests/QUALITY-ECONOMICS-IDENTITY-MANIFEST.json` with exact SHA-256 digests of `DVRVGEN2`, all authorized view files, all `18` WM-01C operational source modules, `5` frozen policy configs, and workload corpus digests.

## 4. C0.4 Phase B Ledger Errata Reconciliation

1. **`DA-SELECT` Bytes per Net TP (`DR7_SP7_RG3_OFFLINE`):** Phase B `wm01b_b6_bench.rs:1987` & `COMPLETE-MEMORY-EXPENDITURE-LEDGER.json` retained stale pre-rescue constants (`r = 32, net_tp = 26 -> 744.38 B` witness-only / `5,663.08 B` total). Verified post-rescue `DA-SELECT` values are `r = 31, l = 6 -> net_tp = 25`, `mean_witness_only_bytes = 19353.59 B` => **`774.14 B` witness-only per net TP**. Total peak allocated bytes per net TP are **`5889.62 B`** under `B4-B5-NATURAL-SUMMARY.json` (`CAP0` pre-cap-48 mean peak = `147240.44 B`) and **`5094.90 B`** under post-B6 `CAP1` (`cap-48/576` mean peak = `127372.44 B`, pruning `7,475` edges on `3` CRAFT docs with `0` decision diffs).
2. **`DA-REG` Associative Damage (`D = l + a`):** Direct read of WM-01B `receipts/B4-B5-NATURAL-SUMMARY.json` confirms `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` has `D = 81 + 291 = 372` (`5.90x` vs `DR7` `D = 63`) and `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` has `D = 92 + 287 = 379` (`6.02x` vs `DR7` `D = 63`), correcting the `SCIENTIST-HANDOFF.md:65` narrative range (`D = 374..398`, `3.7x–4.8x`; note `4.63x–4.88x` is the `DA-SELECT` ratio where `AM3_D1024` `D = 111` and `AM4_D512` `D = 117` vs `DR7` `D = 24`).

## 5. C0-B Strict Causal Prefix Invariance Audit

- Full receipt: `receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json`.
- **Honest Classification of Phase B `ExecutionMode::CausalPrefixOnly`:** **`PREFIX_FILTERED_OFFLINE`** (NOT True Strict Causal).
- Across the `7` mandatory suffix perturbations (`P1..P7`), Phase B leaks future suffix information in **`7/7`** end-to-end perturbations and **`7/7`** memory-layer-isolated perturbations via: (a) full-document `observe_document_regime` (`RG2`/`RG3` leaks `cap_ratio`, `pass1_ooo_fraction`, `pass1_repeat_surface_fraction`, and `section_transition_rate`), and (b) full-document `acquire_operational_relationships` (`AQ0`/`AQ1` cap-48, `AQ2` cap-576, `AQ5` `raw_head_counts > 24`, and `AQ6` `te+2` cross-boundary lookahead). Additionally, frozen parent `DVRVGEN2` sensing has a fixed `+2`-sentence `C4_SECTION` lookahead, `+1`-token `RF3` boundary lookahead, and a doc-global `P5` `seeds_for_repair < 48` cap.
- **Verified Clean Strict-Causal Reference:** Replacing full-doc regime & acquisition with `observe_prefix_regime(<=cand.end_byte)` + prefix-only acquisition yields **`0/7`** leaks (**0 bitwise diffs** across all `7` suffix perturbations and all `20` natural-document midpoint truncation checks).
