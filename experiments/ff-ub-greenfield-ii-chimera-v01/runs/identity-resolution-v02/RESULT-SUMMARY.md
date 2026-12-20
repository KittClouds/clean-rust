# Chimera Second Light · Identity Resolution v02

**Run:** `chimera-identity-resolution-v02`  
**Status:** `COMPLETED_DEVELOPMENTAL_FIXTURE_PASS`  
**Qualification:** HOLD · **Device:** CPU

The frozen union-start baseline retained two distinct `Acme` nodes and remained explicitly ambiguous. The new identity organ selected the occurrence at bytes `[16, 20)`, which is linked by the extracted `located_in` claim and sentence-local public text to Paris. It retained both candidate IDs in the resolution receipt. The selected identity was fed back as the sole graph-reasoner start node; the additional forward matched the independently assembled direct reference exactly.

The text matcher and fusion organ agreed on this one fixture. The independent post-run audit passed 14/14 checks. The deterministic 15-case synthetic suite selected 6/8 uniquely resolvable cases with 6/6 correct selections and deferred on all 7 unresolved/conflict cases. The public-text baseline selected 7/8 unique cases with 7/7 correct selections. The fusion organ's lower coverage is deliberate conservatism: it defers on text-only support and GFM disagreement, while it can use a source-linked graph bridge when the local sentence matcher cannot.

Measured model-backed run: 27881.0 ms reported wall time; peak working set 3.25 GiB; CPU user/system deltas 28.95/9.42 s. Available host memory fell from 9.93 to 6.79 GiB. No CUDA was used.

## Limits

This is one reused synthetic development fixture, not an accuracy or generalization estimate. Its answer-type-filtered pool contains only one location target, so G-reasoner rank agreement is a nondiscriminating confirmation on this item; raw scores are not probabilities. Extracted relations are proposals, not verified truth. No model was trained or updated. No protected/terminal data, deployment, or qualification was involved.

## Evidence

- `result.json`
- `result.jointie-stage.json`
- `IDENTITY-AUDIT.json`
- `DEVELOPMENT-TRUTH-SIDECAR.json` (post-run audit only)
- `runs/identity-resolution-v01/STRESS-RESULTS.json`
- `TEST-RESULTS.json`
- `RESOURCE-LEDGER.jsonl`
- `ATTEMPT-01-START.json`, `ATTEMPT-01-RESULT.json`, `EXECUTION-IDENTITY.json`
