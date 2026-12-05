# Frozen Fabrique · Greenfield I — The Relational Engine

**Campaign:** `ff-ub-greenfield-i-relational-engine-v01`  
**Principal engineer:** Fabbi  
**Scientific collaborator:** Scientist 1  
**Classification:** explicitly nonblind, iterative frozen-backbone engineering development  
**Qualification:** HOLD  
**Authority:** OWNER:GO received 2026-12-04; internal progression follows this sealed contract.

## Mission and preserved history

Build an operating, inspectable relational pipeline from the exact recovered FF-UB-53 v02 frozen encoder, selector and scaler. Measure the complementarity and interference among R, Q and N; implement and compare typed conjunctive composition; complete bounded, unspliced policy trajectories; and measure computational cost. Do not modify the backbone, selector, scaler, historical releases, GF0-A, GF1-P0, P0R drafts, CF01 receipt, or their incidents.

Historical R1 truth and GF1-P0 escrow are excluded. Greenfield I constructs a new, nonblind developmental population under a new namespace. Development truth may be analyzed only by the declared evaluator after the matching prediction artifact is closed and hashed. Neither truth labels, family/root/cell identity, privileged graph annotations nor evaluator-derived assignments enter runtime policy selection. Report all adaptation and exposure. No blind, independent, terminal or qualification claim is permitted.

## Frozen population and tier decision

Freeze **CORE** before any model outcome: 384 initial states; roots DEV-A, DEV-B and DEV-C, 128 states each; four construction cells, 32 per cell per root; 36 ordered candidate occurrences per state; nested 12/24/36 menu views; 96 deterministic rollout starts, 32 per root. Extended 768-state tier is not selected. The choice uses the live resource snapshot recorded in `RESOURCE-ALLOCATION-v01.json`, the shared RTX 3080 margin, and the charter's hard caps; no accuracy or model outcome was inspected.

Derive each root as `SHA256(UTF8("FFG1-REL-ROOT-v01") || 0x00 || UTF8(campaign) || 0x00 || UTF8(root_label))`. Derive request IDs from the first 16 bytes of `SHA256(UTF8("FFG1-REL-REQUEST-v01") || 0x00 || root_seed_raw || counter_u64_be)`. State seeds use domain `FFG1-REL-STATE-v01`; candidate occurrence IDs use domain `FFG1-REL-CANDIDATE-v01`, request bytes, occurrence index u32 big-endian and rendered-text SHA-256. Canonical JSON is UTF-8, sorted keys, compact separators, `ensure_ascii=false`, `allow_nan=false`; no Unicode normalization. Reject any identity collision and preserve the rejected candidate receipt. All root/family/cell labels stay in evaluator-only records.

Within the frozen 384 states, render the declared stress comparisons: nested menu scaling; deterministic candidate-order permutations; bijective entity-identity substitutions; original/contains/passive predicate forms with preserved direction; duplicate-text occurrences with distinct candidate identities; explicit missing-inventory cases; and the unique/multiple/no-applicable construction cells. Keep paired latent state/family IDs in evaluator-only records. No stress arm or template is added after model outcomes are seen. TERMiNAL remains closed.

## Observer and operator contract

Bind the exact FF-UB-53 v02 encoder revision, custom model source, tokenizer, `MOVING-head.pt`, `SELECTOR-SCALER.npz`, native FF-UB source, runtime and feature ABI listed in `SOURCE-MAP-v01.json`. Preserve FP32, TF32 off, question-span mean then fact-span mean (768 + 768 = 1536), native text rendering, no truncation, four-sequence batch grouping, scaler and selector. No optimizer, gradients, fitting, calibration or backbone/head changes.

Runtime policy input is limited to request/state/menu identities and digests, Current, Goal, public question, public inventory-complete flag, observed public candidate facts, frozen observer outputs and public terminal witnesses whose provenance was independently verified before the run. No population truth or evaluator assignment reaches a policy. The privileged graph reference is computed after prediction commit and reported separately.

Compare R-NATIVE, Q-NATIVE, N-PUBLIC U0 and U1, incidence-masked R, GF-C0-Legacy, GF-C0-Typed, exact Goal-endpoint lexical, strongest feasible same-information public-text relational comparator, and a separately scored privileged full-graph reference. Test N under both fixed-full-universe and standalone-menu alias selection. Keep raw observer decisions, composed actions, and witness-assisted analysis as separate outputs.

The same-information deterministic comparator is frozen as an exact parser for the three registered FF-UB predicate forms (`original`, `contains`, `passive`) followed by breadth-first search over only the public candidate facts. It returns the lowest candidate-occurrence ID among first edges that lie on a shortest public path to Goal; it returns COMPLETE for public Current=Goal, BLOCKED only when the public inventory is complete and no path exists, and UNKNOWN when the text is unparseable/ambiguous or the inventory is incomplete. It receives the same public text, Current, Goal and completeness flag as the learned operator. The exact Goal-endpoint comparator reports only whether Current=Goal and does not select a relational action. The privileged graph reference may inspect evaluator-only generated graph truth only after prediction commit and is never callable from runtime policy code.

N-PUBLIC U0 and U1 use the bound public alias-selection asset and a deterministic hash walk over alias IDs 2 through 127. U0 selects one neutral Goal alias outside the complete 36-candidate universe and reuses it for the nested 12/24/36 views. U1 selects per displayed menu, outside the aliases appearing in that menu plus Current and reserved aliases; it may therefore collide with an entity appearing only in omitted candidates, which is part of the declared standalone-menu contrast. Both rules are label-blind and keyed only by public request/menu identity and visible alias occupancy. Candidate actions are keyed by occurrence ID; STOP is a distinct sentinel. Any valid candidate in the evaluator's generated valid-first-action set counts as locally correct, allowing both branches in the multiple-valid-action cell.

GF-C0-Legacy continues only if Q and N-PUBLIC U0 select the same current-menu candidate occurrence; otherwise it returns STOP. GF-C0-Typed returns `CONTINUE_CANDIDATE` for a validated matching Q/N occurrence; `COMPLETE` only for a valid, noncontradicted GOAL_REACHED witness; `BLOCKED` only for a valid, complete-inventory NO_APPLICABLE_CONTINUATION witness; and `UNKNOWN(reason)` for unavailable observations/evidence, disagreement, stale identities, ambiguity, invalid witnesses or contradiction. A matching selection is a supported proposal, not truth. Q-first optimization remains disabled.

Every observer result binds run, request, state revision, public-state digest, candidate-menu ID/digest/order, observer configuration, feature ABI and output. Cross-request, stale, differently configured or differently ordered receipts cannot compose. Terminal witnesses must bind the same request/state/menu and have verified source provenance. Contradictory witnesses yield UNKNOWN and preserve both references.

## Territories and adaptation rules

1. **Infrastructure admission:** verify frozen source/assets and runtime identity; verify current host, disk and shared-GPU admission. No model load before all gates pass.
2. **First Light:** on the initial DEV-A subset, prove native feature parity and selector/action parity within the frozen tolerances, request-bound receipts, and typed composition; measure forward throughput, peak memory and caching.
3. **Observer anatomy:** score native R, incidence-masked R, Q, N U0/U1 and their disagreements/errors on DEV-A/DEV-B.
4. **Computational composition:** compare Legacy, Typed, deterministic comparators, and explicitly separated witness-assisted decisions.
5. **Relational stress:** evaluate the frozen menu, permutation, identity, orientation, ambiguity, missing-information and multiple-action arms.
6. **Execution dynamics:** run five separate trajectories (R, Q, N U0, C0-Legacy, C0-Typed), at most eight decisions including the initial action, using only the registered 36-candidate condition. Record every transition and first divergence; never splice trajectories.
7. **Adaptive engineering:** permit at most three justified deterministic development revisions, using only DEV-A/DEV-B. Before scoring each version, freeze its source/config hashes and commit its predictions. Preserve every prior version and negative result. No fitting or model updates.
8. **Developmental confirmation:** freeze the selected implementation before opening DEV-C performance. Commit its predictions, evaluate DEV-C once, and make no subsequent selection/tuning from DEV-C. Label it nonblind developmental confirmation.

For rollout starts, each policy gets its own trajectory from the same registered initial state. The environment may advance only by the public action and declared transition contract. Hidden edges are used only in postcommit evaluation to score actual execution and first divergence; they do not choose policy actions or alter a trajectory midstream.

## Metrics and resource limits

Report per root, cell, menu, stress arm and policy: exact action accuracy; false STOP; false CONTINUE; wrong-candidate rate; coverage; Q/N disagreement; errors and pairwise overlap; complete-execution preservation; first divergence; COMPLETE/BLOCKED/UNKNOWN by reason; cycles and cap outcomes; and separate raw/composed/witness-assisted results. Retain all denominators and family/sibling grouping. Report costs as a vector: encoder forwards/rows, batches, head rows, cache bytes/reuse, fit cost (zero), GPU and CPU time, peak allocator reserve, process-tree working set, disk and latency. No scalar composite score.

Hard caps: 1,310,720 encoder input rows; 327,680 four-sequence batches; 4,194,304 head-scoring rows; 8 GPU hours; 9 total stage hours; 3,600 cumulative CPU seconds; two concurrent CPU threads; 8 GiB aggregate Greenfield I process-tree working-set ceiling; 32 GiB free disk at admission; zero optimizer updates; no dependency installation. Retain 31.5 GiB OS-visible total physical memory and a separate 8 GiB available-memory admission floor. Use `GlobalMemoryStatusEx.ullTotalPhys` and `ullAvailPhys` in bytes; both must pass twice before model load. Hash/cache/parity, failures, repeats and all development versions count against cumulative caps.

The owner-approved shared GPU is physical UUID `GPU-e850fbf0-df85-9230-9d82-d284b236261e` (NVIDIA RTX 3080, 12,288 MiB). Admission requires at least 7,168 MiB free before model load. Use one process-specific PyTorch `max_memory_reserved` ceiling of 4 GiB; this metric excludes CUDA context, driver and non-PyTorch allocations. Record `nvidia-smi` device telemetry as diagnostics only. Do not stop, reprioritize or interfere with other processes. Recheck admission before each GPU territory; stop if required capacity or any hard cap fails. This is shared use, not an exclusive lease.

Immediately before model transfer, start a fresh process, verify `torch.cuda.is_initialized()` is false, initialize CUDA, record allocated/reserved baselines, and require both to be zero. Reset allocator peaks at that point and record post-reset values. The 4-GiB peak-reserved measurement then includes transfer and inference allocations for that process. If the baseline is nonzero or the ceiling is crossed, preserve the attempt and stop.

## Commits, replay and stop rules

For every implementation version, close and hash the complete ordered prediction ledger before scoring it. A second implementation reconstructs prediction completeness, row/menu/request binding and metrics from committed artifacts. This is nonblind development, not independent qualification; no truth access claim is made. The evaluator opens only the matching newly generated development truth after the prediction root exists, records that exposure, and cannot rewrite predictions.

Preserve all failed attempts. Stop the affected stage on parent/model/source identity mismatch, feature/action parity failure outside frozen tolerance, information-boundary breach, stale observation/witness, resource-cap breach, incomplete commit, replay mismatch or unauthorized access. Correct ordinary software defects only within scope/caps, version the implementation, and recommit before rescoring. No threshold relaxation, extra data, new population tier, fitting, terminal access, deployment or promotion.

## Current admission snapshot and contract seal

The live measurements and exact identities are recorded in `RESOURCE-ALLOCATION-v01.json` and `SOURCE-MAP-v01.json`. The contract seal binds this markdown contract, its machine-readable contract, inheritance manifest, resource allocation and source map. A seal authorizes only the campaign described here; it does not waive fresh pre-load resource checks. `PROJECT-HISTORY-v01.md` records the start and later results.
