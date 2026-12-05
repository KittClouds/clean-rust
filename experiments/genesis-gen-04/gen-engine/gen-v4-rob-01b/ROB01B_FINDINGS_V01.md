# ROB-01B Findings v01: Correspondence Verification Frontier

Status: exploratory. Synthetic controlled instrument only. Reference labels are AI-authored, single-author, and not independently reviewed by a human (`review: ai_only`). No natural-source result. No native change. Verifier behaviour is reported on the frozen audit split (151 decisions across 36 roots).

## Answer

On a controlled instrument, plausible identifier correspondence becomes a supported judgment only after three additional observations are read within budget: the grammar authorisation for the notation, the explicit relation (for alias, rename, denial and mirror cases), and temporal and scope applicability. The best verifier (V3) reaches 64 correct committed judgments out of 151 audit decisions, with zero unsupported SAME, zero false NOT_SAME, and zero false CONFLICT. It abstains on the rest, with reasons. The surface shortcut (P) commits 25 judgments, of which 14 are unsupported. The mechanism rests on a declared vocabulary and on one- to four-region passage reads, so these results do not show that the rule matcher handles arbitrary source text.

## Key audit numbers (V3)

| Budget | Commit | Correct | Unsupported SAME | Precision | Correct yield | SAME recall |
|---|---:|---:|---:|---:|---:|---:|
| low | 0 | 0 | 0 | — | 0.000 | 0.000 |
| medium | 58 | 58 | 0 | 1.000 | 0.384 | 0.727 |
| high | 64 | 64 | 0 | 1.000 | 0.424 | 0.909 |

Comparators at high budget: V2 commits 75 (60 correct, 12 unsupported SAME, precision 0.80). V1 commits 25 (25 correct, precision 1.00, SAME recall 0.27). P commits 25 (11 correct, 14 unsupported, precision 0.44).

## Hypotheses

- **H1 Surface insufficiency: supported.** The surface shortcut produces 14 unsupported same-identity commitments on the audit (precision 0.44) and, on the historical notation population (198 observations, dev plus audit), 70 false SAME on distinct identities and 32 unsupported SAME (`raw/rob01b/historical_notation.json`; audit alone 35 and 16).
- **H2 Scoped separation: supported, limited.** V1's grammar and scope layer makes 25 of 25 correct commitments with no error. It cannot reach relation-only decisions (9 of 33 SAME references).
- **H3 Explicit binding: supported for the declared vocabulary; not supported beyond it.** Explicit relations raise SAME recall to 0.91 at high budget. Control 1 fails on three out-of-vocabulary phrasings, so the explicit-binding conclusion is withheld beyond the vocabulary.
- **H4 Evidence fidelity: supported for V3; rejected for V2.** V2 makes 12 unsupported same-identity commitments, all from time-blindness (F10, F11) or source-order conflict selection. V3 makes none. Modal, quoted, withdrawn, family and lineage statements produced no commitment (controls 6–9, all PASS).
- **H5 Conflict preservation: supported at small n.** V3 reports both audit conflicts and produces no false conflict on the 10 apparent-conflict decisions (scope and time). V2 misses both genuine conflicts. The sample is two genuine conflicts.
- **H6 Minimum sufficiency: supported descriptively.** Grammar cases need grammar plus provenance; relation cases need the relation extractor; denial adds polarity; apparent conflicts add scope and time. Modality never appears in a minimal set on this audit, which does not show modal exclusion is unimportant (defects 8–9 test it directly).
- **H7 Economy: partly supported.** Medium budget (two regions, about 185 bytes per decision on average here) yields 58 correct commitments with no errors. Low budget (one region) yields none under the truncation policy. The four-region F12 plans need the high budget.
- **H8 Native isolation: supported by construction.** The flight is offline. The three frozen engine sources are hashed and unchanged, and no native build or output comparison was run.

## What advances

1. **V1, grammar and scope, as the notation layer.** Zero errors on every audit grammar decision it commits.
2. **V3, the composed verifier, as the candidate supported-judgment mechanism on this instrument.** Zero unsupported commitments under the declared contract.

## What is pruned

1. **P, the surface shortcut.** Precision 0.44 on the audit; it must never be used as identity.
2. **V2 without temporal validity and conflict preservation.** Time-blind errors and source-order conflict selection are disqualifying in an identity setting.
3. **Low budget (one region) as an operating point.** It produces no judgments under the truncation rule.

## Gate and ROB-01C

The preregistered advancement gate passes numerically on the synthetic audit: 27 of 36 roots have a correct V3 commitment, and no unsupported same-identity commitment was observed. Three things keep this from a recommendation to proceed:

- Control 1 fails on out-of-vocabulary explicit binding (three F8 decisions), so the gate is passing only for the declared vocabulary.
- The natural-source panel (12–18 families) was not built. Without it, the gate says nothing about real source text.
- The F5 out-of-vocabulary test was masked by a redundant in-vocabulary sentence on the same pair. The vocabulary-breadth question is therefore only partly tested.

Recommendation: do not start ROB-01C yet. The next step that could justify it is a natural-source panel with independent reference judgments, plus a vocabulary breadth test that does not share a redundant pair with an in-vocabulary sentence. ROB-01C was not initiated.

## Limitations

- Synthetic instrument with shared sentence templates. The verifier's rules were designed alongside the templates, so high precision here measures rule consistency, not language coverage.
- Development calibration (D1–D3, L1) shaped the verifier. Audit is not a clean holdout for those fixes, and calibration printouts included audit decisions (preregistration §11).
- AI-authored single-author labels, no human review.
- Modelled costs (bytes, regions, lookups), not physical runtime. No latency claim.
- Small audit population (151 decisions; 33 SAME and 2 CONFLICT references). Intervals are not reported and the counts should be read as descriptive.

## Not claimed

Natural-source transfer. Universal identity correctness. Latency. Any native retrieval effect. ROB-01C readiness.

## Post-audit exploratory finding

The F5 out-of-vocabulary construction is masked by a same-pair "was renamed to" sentence on decision d0, so that decision tests nothing about the alias phrase. This construction defect is recorded here and was not corrected in the frozen audit.
