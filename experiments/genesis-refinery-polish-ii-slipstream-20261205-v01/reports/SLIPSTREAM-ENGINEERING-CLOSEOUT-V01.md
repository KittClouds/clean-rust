# GENESIS REFINERY III-B Polish II — Slipstream closeout V01

**Attempt:** `genesis-refinery-polish-ii-slipstream-20261205-v01:a001`  
**Parent:** `research:run:genesis-standalone:refinery-rf04-rf05-polish-20261205-v01:a001`  
**Storage:** C:  
**Disposition proposed for independent review:** `SLIPSTREAM_WORKSPACE_SPECIALIZED`

## Result

The isolated, feature-gated Slipstream path preserves the tested dense raw-exact W1-H / IDX-P1 results while reusing winner rows within windows of 256, 2,048, or 16,384 documents. At one million synthetic documents, the measured retained workspace fell from 74.8 MB dense to 25.0–25.4 MB windowed; setup peak fell from 74.8 MB to 43.0 MB. Dense remains faster for some sparse and empty query cases, so this is a workspace-specialized profile, not a universal speed claim.

The final code includes a necessary per-window epoch advance after a preserved parity failure showed that reused local stamp slots could mark later-window documents as already visited. The repaired candidate passed the final workspace regression, A1-P/counter controls, and all three compiled-reopen golden widths.

## Gate dispositions

| Gate | Disposition | Evidence / boundary |
|---|---|---|
| S-G0 Protected inheritance | Pass | 40/40 parent source files and 13/13 frozen kernel modules verified; Cargo.lock unchanged. |
| S-G1 Computational lifetime | Pass for tested readers | Window and survivor lifetime is documented; population-sized scratch remains. |
| S-G2 Window correctness | Pass within tests | Dense/window parity across ties, partial boundary, reset/reuse, width transitions, empty query and last-document case. |
| S-G3 Global admission | Pass within tests | Exact global tie order and Tier-2 backfill matched dense on exercised controls. |
| S-G4 Native exactness | Pass within declared domain | 64 workspace tests, separate 5/5 A1-P/counter target, and 21,360 compiled-reopen golden checks across three window sizes. W1-E inherited, not rerun. |
| S-G5 Workspace economy | Pass as workspace specialization | One-million synthetic allocator measurements show about 66% lower retained workspace and about 42% lower setup peak. Total workspace still scales with N. |
| S-G6 Execution economics | Partial | 21-sample synthetic query latency comparisons and workspace memory measured. No throughput, concurrent execution, hardware-cache or long-prose measurement. |
| S-G7 Native release | Pass as developmental source candidate | Isolated feature-gated workspace and exact verifier binary retained. Dense remains default; no serving install. |
| S-G8 Larger-population frontier | Pass for synthetic demonstration only | One-million deterministic synthetic population measured; no operational corpus or activation claim. |

## Acceptance answers

1. The existing native engine can execute Slipstream through its established native API in the isolated successor workspace.
2. Exact query observations matched the dense reference in the tested configurations; the 7,120-check W1-H / IDX-P1 compiled-reopen suite passed at each of three widths.
3. Global candidate/tier selection and survivor-row handoff matched dense for tested tie and Tier-2 scenarios.
4. Not applicable to this query-execution experiment: no new structural provider or persistent representation was added.
5. Not applicable: no source-permission or host serving contract changed.
6. Unsupported pool/V3/competitive configurations fail explicitly; complete diagnostic inventory remains opt-in and population-sized.
7. Measurements and receipts are versioned and machine-readable where appropriate. No persistent artifact was created by Slipstream.
8. All thirteen frozen kernel modules remain byte-identical.
9. Final W1-H / IDX-P1 goldens passed 7,120/7,120 at each width. Workspace tests passed 64/64; the separate A1-P/counter target passed 5/5. Scoped Clippy did not pass because inherited library warnings remain. The parent 98-versus-95 discrepancy is unresolved.
10. Broader use requires long-prose and realistic query workloads, simultaneous-reader throughput, hardware locality evidence, clean scoped lint for the added targets, full workspace bound analysis, and lifecycle/resource tests under GE-05. The total workspace is not O(window).

## Resource and preserved history

All 54 supervised events remained under the approved 16 GiB Job Object commit, 32 GiB sampled C-growth, 2 GiB sampled diagnostic-output, and 5,400-second execution limits. Highest observed values were 963,342,336 bytes commit, 27,049,668,608 bytes C growth, 29,238,955 bytes diagnostics, and 1,010,926 ms supervised execution. Process private-byte and working-set sampling was unavailable in the inherited runner. Filesystem and output safeguards were sampled, not hard quotas.

Setup/copy failures, early compilation failures, the initial window-stamp defect, Clippy failures, and all repair logs remain preserved. This closeout does not edit inherited Polish receipts or change the previous attempt history. See the negative ledger for unresolved responsibilities.

## Explicit non-claims

No total O(window) workspace guarantee, general corpus ranking quality, universal latency win, cache-locality causation, concurrent throughput, operational corpus qualification, A1-P full-golden qualification, persistent format change, production integration, or lifecycle qualification is claimed. No survivor reconstruction treatment was attempted.
