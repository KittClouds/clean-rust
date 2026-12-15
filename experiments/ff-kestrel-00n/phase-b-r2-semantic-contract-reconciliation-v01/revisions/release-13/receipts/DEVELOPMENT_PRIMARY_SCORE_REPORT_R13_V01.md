# KESTREL R13 development pilot: primary-only DEV scoring report (V01)

> **CORRECTION (2026-11-30, Phase 0).** Sections 1, 2, 3 and 8 below contain two claims that are **measurement artifacts** of scorer v03, not model results:
> - "0 complete documents" and "0 of 160 complete counterfactual roots" in section 1 and section 8: v03 compared raw cluster-ID strings (for example `e_item` against `p0003`), so complete-document exactness was zero by construction. Under the partition-invariant scorer v04, complete documents are 0–2 of 640 per lane (K2 1, 1, 2; K3 1, 2, 0). Roots remain 0 of 160.
> - "Singleton accuracy 0 in every lane" in section 8, item 9: the same raw-ID comparison. Under v04, K2 seed 101 recovers 697 of 1,420 gold singletons (0.49). The matched-denominator figures (K2 0.82–0.96) are inflated and K1's 1.0 is a baseline effect.
>
> Record, boundary, coreference, event and relation metrics in this report are unchanged by the correction (verified on all 13 locks). The correction, its invariance tests and the v03→v04 diff are in `../phase0-capability-anatomy/`. Phase 0 report: `../phase0-capability-anatomy/PHASE0_CAPABILITY_ANATOMY_REPORT_R13_V01.md`. The original text below is preserved unchanged.

Run: FF-KESTREL-00N-R13-DEV-PILOT-20261129-06
Source receipt: `receipts/DEVELOPMENT_METRICS_R13_PRIMARY_ONLY_V01.json` (sha256 `4dd2733bdc6e6061b50c252fe016c1dba140140654ba85fef9efb0ae7eb298e1`)
Status: **developmental capability discovery, not formal qualification.** AI-only scoring of a provisional DEV subset. No human adjudication of these predictions. Not independently verified.
Containment (from the receipt): `development_only=true`, `qual_access=false`, `protected_access=false`, `gold_upstream_scored=false`.

## 1. What was scored

- 13 locked primary prediction sets, all on the same 640 DEV documents (80 per family, B1–B8). Each lock's prediction-file hash and lock-file hash match the receipt (checked against the lock files on disk).
  - K0_PRIOR (TRAIN-prior baseline): seed 101 only.
  - K0_LEX, K1_RANDOM, K2_PRETRAINED, K3_LAYER_MIX: seeds 101, 202, 303 each.
- Gold: 1,200 semantic records, 3,620 gold mentions, 400 events, 440 directed, 120 symmetric and 80 reciprocal relations, 80 unresolved mentions, 40 unresolved participants (same DEV gold for every seed).
- Gold-upstream diagnostics were **not** scored. K0_LEX seeds 101 and 202 are complete and locked as diagnostic-only. K0_LEX seed 303 is partial (45 of 640 lines, no lock). All three are preserved and unscored.

## 2. Headline

- **Complete-record accuracy is effectively zero in every lane.** Best complete-record F1 is 0.004 (K2, 4–6 exact records out of 1,200 gold). Complete documents: 0 in every lane. Complete counterfactual roots: 0 of 160 in every lane.
- **Pretrained frozen UltraBERT (K2) beats the random frozen encoder (K1) and the lexical baseline (K0_LEX) on mention boundaries, mention spans, and coreference.** It does not produce usable semantic records.
- **Learned layer mixing (K3) did not improve on the fixed-layer K2 pilot.** Its mean boundary F1 is lower, its mean coreference F1 is lower, and it produces far more false merges.
- Event, directed relation, symmetric relation and reciprocal relation extraction are near zero in every lane.

## 3. Overall comparison (primary DEV, per seed)

| Lane | Seed | Boundary F1 | Mention span F1 | Coref pairwise F1 | Event F1 | Directed rel. F1 | Complete-record F1 | Unresolved-mention F1 | Record ECE | False merges |
|---|---|---|---|---|---|---|---|---|---|---|
| K0_PRIOR | 101 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | n/a | n/a | n/a |
| K0_LEX | 101 | 0.014 | 0.014 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.560 | 0 |
| K0_LEX | 202 | 0.060 | 0.028 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.617 | 2 |
| K0_LEX | 303 | 0.055 | 0.027 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.765 | 1 |
| K1_RANDOM | 101 | 0.018 | 0.010 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.642 | 0 |
| K1_RANDOM | 202 | 0.001 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.678 | 0 |
| K1_RANDOM | 303 | 0.021 | 0.017 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.627 | 0 |
| K2_PRETRAINED | 101 | 0.595 | 0.586 | 0.712 | 0.017 | 0.029 | 0.004 | 0.760 | 0.881 | 0 |
| K2_PRETRAINED | 202 | 0.594 | 0.582 | 0.939 | 0.021 | 0.065 | 0.003 | 0.782 | 0.872 | 5 |
| K2_PRETRAINED | 303 | 0.599 | 0.591 | 0.845 | 0.012 | 0.067 | 0.004 | 0.776 | 0.889 | 82 |
| K3_LAYER_MIX | 101 | 0.535 | 0.521 | 0.855 | 0.010 | 0.017 | 0.001 | 0.754 | 0.816 | 109 |
| K3_LAYER_MIX | 202 | 0.580 | 0.562 | 0.690 | 0.019 | 0.007 | 0.002 | 0.788 | 0.881 | 399 |
| K3_LAYER_MIX | 303 | 0.602 | 0.590 | 0.744 | 0.012 | 0.005 | 0.000 | 0.803 | 0.791 | 270 |

Mean ± SD across seeds (overall):

| Lane | Boundary F1 | Span F1 | Coref F1 | Event F1 | Directed rel. F1 | Complete-record F1 | Unresolved-mention F1 | False merges |
|---|---|---|---|---|---|---|---|---|
| K0_LEX | 0.043 ± 0.025 | 0.023 ± 0.008 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 1.0 (0–2) |
| K1_RANDOM | 0.013 ± 0.011 | 0.009 ± 0.009 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0 |
| K2_PRETRAINED | 0.596 ± 0.003 | 0.586 ± 0.004 | 0.832 ± 0.114 | 0.017 ± 0.004 | 0.053 ± 0.021 | 0.004 ± 0.000 | 0.773 ± 0.012 | 29 (0–82) |
| K3_LAYER_MIX | 0.572 ± 0.034 | 0.558 ± 0.035 | 0.763 ± 0.084 | 0.014 ± 0.005 | 0.009 ± 0.007 | 0.001 ± 0.001 | 0.782 ± 0.025 | 259 (109–399) |

Mention boundary precision and recall (matched against 3,620 gold mentions):

- K0_LEX: precision 0.15–0.17, recall 0.007–0.038
- K1_RANDOM: precision 0.01–0.05, recall 0.00–0.013
- K2_PRETRAINED: precision 0.73–0.78, recall 0.48–0.51
- K3_LAYER_MIX: precision 0.56–0.62, recall 0.51–0.58

## 4. Comparisons

- **K2 vs K1 (pretrained vs random frozen encoder, matched heads):** Boundary F1 is 0.60 against 0.01. Coreference F1 is 0.83 against 0.00. Event and directed-relation F1 are 0.02 and 0.05 against 0.00. The gap is large and consistent across all three seeds. The receipt does not separate representation effects from head or optimisation effects beyond the matched architecture and budget.
- **K2 vs K0_LEX (pretrained vs lexical/positional baseline):** Boundary F1 is 0.60 against 0.04. The lexical baseline gives weak mention signal and no coreference, events or relations.
- **K3 vs K2 (learned layer mix vs fixed layer):** On paired seeds, K3 minus K2 is −0.060, −0.014, +0.003 on boundary F1 (mean −0.024). Coreference differences are +0.143, −0.249, −0.101 (mean −0.069). Complete-record F1 is unchanged at near zero. K3 false merges are substantially higher (109–399 against 0–82). The learned mix shows no evidence of benefit in this pilot.

## 5. Per-family extraction (mean over seeds, DEV, 80 documents each)

Boundary F1 / coreference pairwise F1 / event F1 / directed relation F1 / complete-record F1.

| Family | K2 boundary | K2 coref | K2 event | K2 rel. | K2 CR | K3 boundary | K3 coref | K3 event | K3 rel. | K3 CR |
|---|---|---|---|---|---|---|---|---|---|---|
| B1 | 0.471 | 0.592 | 0.000 | 0.000 | 0.000 | 0.558 | 0.971 | 0.000 | 0.022 | 0.000 |
| B2 | 0.574 | 0.845 | 0.000 | 0.004 | 0.000 | 0.584 | 0.934 | 0.000 | 0.014 | 0.000 |
| B3 | 0.746 | 0.771 | 0.000 | 0.000 | 0.000 | 0.655 | 0.843 | 0.000 | 0.000 | 0.000 |
| B4 | 0.314 | 0.000 | 0.000 | 0.030 | 0.029 | 0.043 | 0.000 | 0.000 | 0.000 | 0.000 |
| B5 | 0.527 | 0.566 | 0.000 | 0.000 | 0.000 | 0.635 | 0.921 | 0.000 | 0.000 | 0.000 |
| B6 | 0.687 | 0.000 | 0.122 | 0.000 | 0.036 | 0.697 | 0.000 | 0.115 | 0.000 | 0.018 |
| B7 | 0.516 | 0.936 | 0.000 | 0.000 | 0.006 | 0.460 | 0.695 | 0.000 | 0.000 | 0.000 |
| B8 | 0.677 | 0.849 | 0.000 | 0.143 | 0.000 | 0.589 | 0.665 | 0.000 | 0.002 | 0.000 |

K0_LEX and K1_RANDOM are at or near zero for every family on every capability except marginal boundary signal (B5, B8 about 0.10 for K0; B4, B5 and B7 near 0.01–0.03 for K1). Their per-family table is in the receipt.

Family notes:
- Boundary and mention spans are strongest in B3, B6 and B8. They are weakest in B4, where K2 coreference and K3 boundary both collapse.
- Coreference is strong in B1, B2, B5, B7 and B8 for K2. B4 and B6 show zero coreference.
- The only non-zero event signal is in B6 (K2 0.12, K3 0.12). Event F1 is zero in every other family.
- Directed relations are nearly absent everywhere. B8 is the highest for K2 at 0.14, which is still low.
- The only families with any complete-record signal are B4, B6 and B7 for K2, and B6 for K3. All values are at or below 0.04.

Family names (for example "entity discovery" or "event role") are not in the receipt. Families are identified here only by their IDs, B1–B8.

## 6. Capability summary (per the owner's capability list)

| Capability | Result | Caveat |
|---|---|---|
| Entity discovery (boundaries, spans) | K2 F1 0.60, K3 0.57, K1 0.01, K0_LEX 0.04 | Strongest signal. K2 precision 0.77, recall 0.49. |
| Entity typing (type-only accuracy on matched mentions) | K2 0.979–0.986, K3 0.970–0.982 | Conditional on matched mentions (1,741–2,115 per seed). |
| Local identity and coreference | K2 pairwise F1 0.83 ± 0.11; K3 0.76 ± 0.08 | High variance across seeds. Does not translate into complete records. |
| Directed relations | K2 0.05; K3 0.01 | Near zero. 17–29 of 440 gold directed relations matched for K2. |
| Symmetric and reciprocal relations | 0 in every lane | 0 of 120 symmetric and 0 of 80 reciprocal gold relations recovered. Clear failure boundary. |
| Event-participant roles | Event detection F1 ≤ 0.02 in all lanes | 5–9 of 400 gold events matched for K2. Role accuracy near 1.000 on 12–109 matched roles, which is conditional on very few matches. |
| Polarity and modality | K2 polarity 0.65–0.73 (of 62–66); K2 modality 0.95–0.99; K3 polarity 0.46–0.71; K3 modality 0.57–0.79 | Conditional on few matched records. Small denominators. |
| Attribution (kind and entity) | K2 attribution kind 1.00 on 62–66; K2 attribution entity **0.24–0.39**; K3 attribution entity 0.42–0.57 | Attribution entity is a clear weakness even among matched records. |
| Temporal state and scope | K2 temporal state 0.95–1.00; K3 0.57–0.88 | Conditional on few matched records. |
| Unresolved mentions and abstention | K2 unresolved-mention F1 0.76–0.78 (49–52 of 80 gold); K3 0.75–0.80 | Best non-boundary signal. |
| Unresolved participants | 0 of 40 gold correct in exact record matches; candidate-set exact 0 in every lane | Detection is present, but the record composition fails. |
| Counterfactual consistency | 0 of 160 complete roots in every lane | Composition failure, not a single-attribute issue. |
| Complete semantic-record accuracy | Complete-record F1 ≤ 0.004; 0 complete documents | Dominant failure. |

Attribute accuracies in this table are conditional on matched records or mentions. The denominators are small (roughly 1–109), so they cannot be read as general capabilities.

## 7. Seed variability

- K2 boundary F1 is very stable (0.594–0.599). K3 boundary is less stable (0.535–0.602).
- K2 coreference F1 spans 0.71–0.94 across seeds, and K3 spans 0.69–0.86. Coreference is the least stable capability.
- False merges vary widely. K2 has 0, 5 and 82 across seeds, and K3 has 109, 399 and 270.
- Complete-record F1 differences between seeds (0.001–0.004) amount to one to six exact records out of 1,200. This is noise, not a signal.
- K1 random frozen encoder: boundary F1 ranges 0.001–0.021 across seeds. Its latency tail is also very large (see section 9), so it should not be read as stable.

## 8. Observed failure boundaries

1. **Composition, not detection.** Boundaries (F1 0.60) and coreference (0.83) are learned, but complete records are almost never correct (≤6 of 1,200). The mention and coreference outputs do not compose into exact semantic records.
2. **Symmetric and reciprocal relations** are not recovered in any lane (0 of 120 symmetric, 0 of 80 reciprocal).
3. **Events** are detected at F1 ≤ 0.02. K2 produces 435–640 false-positive events per seed against 400 gold.
4. **Directed relations** are at F1 ≤ 0.07. Most gold relations are missed, and many predicted relations are spurious.
5. **Attribution entity** is weak even on the small matched set (K2 0.24–0.39).
6. **Unsupported predicted records.** Almost every predicted record is unsupported by accepted evidence (K2 990–1,555 unsupported per seed; K1 1,950–2,022 unsupported on seeds 101 and 303; K3 890–1,096). Only 0–6 predicted records per seed match a gold record.
7. **Record confidence is not calibrated.** Record-confidence ECE is 0.79–0.89 for K2 and K3. Reported confidence is far above accuracy. Mention-confidence ECE for K2 is 0.09–0.14, which is better but still not reliable.
8. **False merges.** K3 merges distinct entities at a high rate (109–399 per seed). K2 does so on seed 303 (82). K1 does not merge at all, because it predicts very little structure.
9. **Singleton mention accuracy is 0 in every lane.** This is unverified and needs a scorer check before interpretation. The scorer (`pilot/score_r13_v03.py` lines 283–286) counts a singleton as correct only when the predicted `entity_cluster_id` string equals the gold one. Coreference is scored on partitions, so a label-convention mismatch would give zero singleton accuracy even for correct predictions. This may be a metric artifact rather than a model failure.
10. **Family B4** shows the clearest failure: boundary F1 0.31 for K2 and coreference F1 0.00, with relations at 0.03.

## 9. Run cost (from the prediction locks)

These are recorded in the locks and are not part of the receipt. Runs shared the machine and overlapped, so latency is indicative only.

- Median per-document inference latency: K2 318–549 ms; K3 202–238 ms; K0_LEX 89–109 ms; K1 88–96 ms.
- p95 latency: K2 2.3–3.5 s; K3 2.8–3.4 s; K1 0.2–12.7 s (the 12.7 s tail is likely contention and should not be used).
- Peak memory recorded in the locks: K2 and K3 about 62–63 MB; K1 about 100 MB.
- Parameter counts and training receipts are not compiled in this report. Only the three locked prediction runs per lane were read.

## 10. Interpretation (developmental, not qualification)

- The pilot finds learnable structure only at the mention-boundary, mention-span, coreference and unresolved-mention level, and only with the pretrained frozen encoder. Random frozen features and lexical features do not reach that level.
- The failure is at composition: turning those signals into exact semantic records, with the right events, relations, attribution and abstention. Relations and events are the weakest capabilities.
- Learned layer mixing (K3) does not help here and adds false merges.
- Caveat on attribution: several "accuracy" numbers in the capability table are conditional on very few matched records. They should not be read as capability claims.
- Caveat on singletons: the all-zero singleton result may be a scorer artifact. It should be checked before it is treated as evidence.
- These results do not show whether the failures come from the teaching instrument (labels, schema), the representation, the head architecture, or the optimisation budget. Distinguishing these would need further diagnostics, which were not run here.

## 11. Preserved and not run

- Gold-upstream diagnostics: K0_LEX seeds 101 and 202 are complete and locked, diagnostic-only, and unscored. K0_LEX seed 303 is partial (45 of 640 lines), unlocked and unscored.
- No further audits, training, reruns or preparation were run.
- Registration: on 2026-11-30, registered in the Kammi Library as **proposed, metadata-only, AI-only** evidence. The route was the V02 Worker route (`kammi_v3_worker`), reached through the `kammi-mcp-compat` stdio bridge that fixes MCP protocol-version negotiation. Hashes are client-side (`hash_source = "client"`), because V02's `research_hash_artifact` rejected these paths as outside its allowlist. Registration does not verify, promote or grant authority.
  - Run: `research:ff-kestrel-00n-r13-dev-pilot-primary-score-20261130-4dd2733b`
  - Metrics receipt: `research:ff-kestrel-00n-r13-dev-metrics-primary-only-v01-20261130-4dd2733b`
  - Prediction-lock set (13): `research:ff-kestrel-00n-r13-dev-primary-prediction-locks-20261130-4dd2733b`
  - Gold-upstream paused state: `research:ff-kestrel-00n-r13-gold-upstream-diagnostic-paused-20261130-4dd2733b`
  - This report: `research:ff-kestrel-00n-r13-dev-primary-score-report-v01-20261130-4dd2733b`
  - Singleton-metric concern: `agent:pain:ff-kestrel-r13-singleton-metric-raw-cluster-id-20261130`
  - Not registered here: the R13 data freeze, the training runs, and the recorded pilot failures (for example `PRETRAINED_FEATURE_BUILD_FAILED_R13_V05`).
