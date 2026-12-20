# Identity Resolution v05 · endpoint-bound resolver v03

**Date:** 2026-12-13  
**Status:** `PASS_SYNTHETIC_REGRESSIONS_AND_REPLAY_AUDIT`  
**Qualification:** **HOLD**  
**Mode:** CPU-only; no new model/tokenizer inference, truth access, CUDA, fitting, or protected evaluation.

## Result

Resolver v03 closes a real decision gap in v02. Same-sentence graph-only claims cannot select an identity unless an exact public relation cue supports the same predicate-target pair. A graph-only cross-sentence bridge remains available only when both endpoint spans bind exactly to one source revision. The candidate-conditioned G-reasoner scores still act only as raw rank evidence, and unresolved identity retains every original candidate.

The decisive check replays the already preserved model-backed v02 output from `result.json` (SHA-256 `498075f12e6df302e1066f5078d7c47ce0e2b041c4ed48b7298133b18aef847f`). Its historical resolver status remains `SELECTED`. Resolver v03 now returns:

```text
DEFERRED / SAME_SENTENCE_GRAPH_SUPPORT_NOT_TEXT_CORROBORATED
selected_entity = null
retained candidates = 2
```

The graph proposal's subject and object spans do exactly match the first Acme and Paris mentions. The defect was not span provenance; it was that “Alice works for Acme in Paris” does not explicitly assert that Acme is located in Paris. The v03 policy refuses to turn that plausible but ambiguous attachment into an identity decision. The existing union-start scores remain intact in the preserved source artifact. No fresh G-reasoner forward was run for this replay.

## Checks

- 8 focused synthetic regressions passed: ambiguous same-sentence defer; explicit local cue + exact graph claim + agreeing rank selection; GFM disagreement defer; exact-endpoint cross-sentence bridge; wrong endpoint span rejection; wrong source rejection; context-swap selection; relation-reversal defer.
- The preserved 15-case synthetic stress suite passed under resolver v03.
- The replayed stored model output passed the new ambiguous-attachment behavior check.
- Independent audit passed 7/7 checks, including exact artifact hash, exact endpoint binding, absence of an explicit local relation cue, candidate retention, and preserved union-start/vector shape.
- First Light's pure adapter self-test passed through the normal module entrypoint after a no-install resource-monitor repair.

These are deterministic engineering checks on authored fixtures and one saved model output. They are not identity accuracy, relation truth, or generalization evidence.

## Resource and execution boundary

Resolver regressions plus saved-output replay took about 5.6 ms wall time, 0.016 s process CPU, and peaked at 22.1 MB working set. The pure adapter self-test took about 2.61 s wall / 2.16 s CPU including framework import, with a 500 MB peak working set. Windows-native resource metrics now work without `psutil`; no package was installed. Disk free at self-test end was about 201.6 GiB.

Host memory was 7.26 GiB available at the self-test start and 6.81 GiB at its end. A later read-only admission check at 2026-12-13 22:23 UTC found 7.52 GiB available, still below the existing 8 GiB model floor. No model run was launched. No GPU allocation was used.

The first direct self-test invocation is preserved as a pre-test failure caused by the missing `psutil` import. The current resource helper lazily uses psutil when available and otherwise uses Windows-native process/host APIs. See `ATTEMPT-01-ENTRYPOINT-FAILURE.json` and `FIRST-LIGHT-ADAPTER-SELFTEST.json`.

## Next action

After host availability clears 8 GiB, run one explicit-relation case with two answer-type-compatible targets and two same-name candidates. Require candidate-conditioned GFM ranking to have a real competing target. Check selection versus defer, then check that the existing First Light branch recomputes from a selected start and retains union start without an extra forward on defer. Keep the run CPU-only until a GPU allocation is bound.

## Evidence

- `IDENTITY-RESOLUTION-EXECUTION-CONTRACT.md`
- `TEST-RESULTS.json`
- `IDENTITY-AUDIT.json`
- `FIRST-LIGHT-ADAPTER-SELFTEST.json`
- `ATTEMPT-01-ENTRYPOINT-FAILURE.json`
- `NEGATIVE-DATA-LEDGER.md`
- `RESOURCE-LEDGER.jsonl`
- `EXECUTION-IDENTITY.json`
