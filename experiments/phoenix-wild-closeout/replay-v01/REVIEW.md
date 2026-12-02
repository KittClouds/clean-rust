# WILD-02 replay candidate v01

This candidate runs only the frozen symbolic `PCW_Omega_v2` configuration. It calls the preserved retrieval and evaluation functions over supplied, hash-bound inputs. It neither imports the original campaign entry point nor calls the generator or fitter. It checks config and split identities and creates the replay output directory outside the source workspace.

## Protected invocation shape

Prepare the replay binding inside the approved isolated environment. Give the metadata projector only the authorized final historical `error_anatomy.json` at its declared SHA-256. The projector exports only query ID, track, regime and subcase for the selected arm. Its output goes into the replay binding as `query_metadata`, alongside `workload`, `witnesses`, `split_manifest` and `config`. Each binding entry has `path` and `sha256` fields. The metadata sidecar annotates evaluation groups. It supplies no historical decisions to the replay executable. The symbolic arm needs no learned verifier weights.

```text
python historical_reference.py HISTORICAL_ANATOMY HISTORICAL_SHA256 NEW_METADATA
wild02-preserved-replay BINDING NEW_REPLAY_DIRECTORY
python historical_reference.py HISTORICAL_ANATOMY HISTORICAL_SHA256 NEW_COMPARISON --replay-receipt REPLAY_RECEIPT --replay-receipt-sha256 RECEIPT_SHA256
```

The sealed historical source emits a `FailureRecordV2` for every primary-depth query, including successes. Its output schema supports comparison of the saved offer, false-offer, completion and failure-class fields along with grouping and coverage fields. Actual historical record membership remains to be verified at release. The saved schema omits ordered selected and packed passage IDs, per-query graph decisions and per-query records at other depths. This candidate does not reconstruct or claim parity for those fields. Its metrics include wall-clock timings, which are outside decision parity.

## Acceptance status

Synthetic execution tested a pinned-input check, create-only outputs, identical decisions across fresh processes, schema projection, historical comparison, and detection of a deliberately changed offer. The candidate lock differs from the frozen WILD-02 lock by the replay package entry. The build used the current Windows toolchain. It does not establish the historical compiler identity or a production-equivalent protected runtime.

Before release, independently bind the reviewed binary or a verified rebuild, exact authorized files and hashes, reviewer identity, and protected output destination. The projector and comparison run inside custody. Return only the approved summary through the reviewer handoff. WILD-02 remains terminal-exposed exploratory evidence regardless of replay parity.

For a future blind qualification, freeze the candidate before evaluation. Route terminal-derived metrics and case outcomes to the independent role and record exposure. Release feedback to development only after the qualification attempt has closed. Any later candidate changes require a new evaluation identity and the applicable fresh-evidence rules. This is a proposed operating rule for future grants.
