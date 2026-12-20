# Chimera Second Light · Identity Resolution v03

**Run:** `chimera-identity-resolution-v03`  
**Disposition:** `COMPLETED_NEGATIVE_SAFE_DEFER_ORACLE_UNSUPPORTED`  
**Qualification:** HOLD · **Device:** CPU

## Observation

The context-swapped input retained two `Acme` occurrences and two location nodes, Paris and London. The deterministic text matcher selected the second Acme because the phrase was `Alice works for Acme in Paris`. The graph extractor admitted only the `works_for` claim from Alice to Acme; it produced no `located_in` claim for that occurrence. Under both Acme candidate starts, raw G-reasoner ranking put London above Paris. The identity organ returned `DEFERRED / TEXT_ONLY_SUPPORT`, retained both IDs, preserved the union start and performed no selected-start forward. The union adapter/reference parity remained exact.

This was a useful safe refusal. The sentence does not uniquely say that Acme is located in Paris; “in Paris” can describe where Alice works. Therefore the prewritten sidecar's positive Acme-to-Paris expectation was not semantically justified. The independent audit correctly failed against that declared expectation (10/16 checks); preserve the audit and sidecar unchanged. The text-only baseline's positive choice exposes a real over-broad cue: the generic word `in` is insufficient to bind a locative relation to the candidate entity.

## Cost and limits

Reported wall time 23769.3 ms; peak working set 3.25 GiB; CPU user/system deltas 25.05/9.30 s. Available host memory was 7.95 GiB at process start and 5.50 GiB at end. No CUDA was used.

The result is a single synthetic development case, not an accuracy estimate. Raw GFM scores are not probabilities. The safe defer is the observed policy behavior; neither Paris nor London is established as Acme's location by this input.

## Next comparison

Use an unambiguous sentence (`Acme is located in Paris`) plus a separate London distractor, then require the graph extractor to bind the explicit relation and GFM to rank Paris above London before selecting the occurrence. Host preflight for further model contact is currently below the 8 GiB admission threshold; no next model run was started.

Evidence: `result.json`, `IDENTITY-AUDIT.json`, `DEVELOPMENT-TRUTH-SIDECAR.json`, `TEST-RESULTS.json`, `RESOURCE-LEDGER.jsonl`, and execution start/result/identity receipts.
