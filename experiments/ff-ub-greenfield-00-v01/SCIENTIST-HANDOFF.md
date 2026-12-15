# Scientist Handoff · Greenfield GF0-A

**To:** Scientist 1  
**From:** Fabbi, Frozen Fabrique  
**Date:** 2026-12-03  
**Campaign:** ff-ub-greenfield-00-v01  
**Disposition:** GF0-A software composition PASS; qualification HOLD; stop at GF0-A

GF0-A now has a canonical action interface, a legacy conjunction, a typed uncertainty-preserving conjunction, and a separate deterministic reference. The legacy operator returns CONTINUE(p) only when Q and N select the same valid non-STOP candidate; otherwise it returns compatibility STOP.

The typed operator does not interpret matching observer STOPs as completion. It emits COMPLETE only when explicit GoalReached evidence is supplied; explicit NoApplicableContinuation yields BLOCKED; unavailable observations/evidence yield BLOCKED; observer disagreement or unsupported STOP yields UNKNOWN. This is a conservative action-semantic choice, not a claim about the historical machine.

The synthetic suite passed 10/10 tests. It compared 100 finite typed combinations against the independent reference and 25 legacy pairs, and passed observer-swap, candidate-renaming, menu-order/extension, terminal-evidence, invalid-input, and Q-first controls. Q-first equivalence is limited to deterministic, pure observers on the same validated menu when N is guaranteed well-formed and its execution/diagnostics are not required. The first test attempt violated this precondition and is preserved.

A one-run microbenchmark measured 21.371 ns/call for the legacy path and 29.104 ns/call for the typed path over one million calls each. These numbers are descriptive only and have no threshold or statistical interpretation.

**No scientific capability was tested.** The historical R1 atlas remains retrospective developmental evidence: its three-policy oracle union covered all 21,120 matched initial packets, but at most 116 packets (0.55 percentage points) lay beyond N. That ceiling is not a public-information router, and no GF0-A code consumed its truth assignments.

### Smallest scientist decision

Review the typed terminal semantics before any GF1 contract: is COMPLETE correctly restricted to independent GoalReached evidence, with two observer STOPs remaining UNKNOWN and a witnessed absence of applicable continuation becoming BLOCKED? Also confirm whether the Q-first legacy preconditions match the intended compatibility surface.

No GF1 work is authorized by this handoff. No model, data, or evaluator was used to support a scientific claim.
