# GF1-P0 Execution Contract v01 — First Light

**Campaign:** `ff-ub-greenfield-00-v01`  
**Run:** `GF1-P0-FIRST-LIGHT-20261203-01`  
**Principal engineer:** Fabbi  
**Classification:** Bounded developmental frozen-model integration pilot  
**Qualification:** HOLD

This contract implements the OWNER:GO for GF1-P0. It is a sealed, bounded pilot, not qualification of the operator. GF0-A remains unchanged. The pilot uses a fresh deterministic DEV-A population and the recovered FF-UB frozen encoder, selector head, and scaler. It never reopens the consumed R1 truth ledger.

## Entry and identity

The machine lineage is bound to the FF-UB-53 v02 run-manifest root `bd2c9779f162efd8ded1b38261a105bc0799d9a9bd29e05817e38c5dfc1c04b7`, FF-UB-26 v01 root `355ae326dad4cec732d95094f675f21c04741eb931ecb801dedd2e843dcf1395`, the native policy contract SHA-256 `9071dd67fa24f3e1200806cb0c2aea29b49d10c4d24e832164dd83f45155d327`, and UltraBERT-150M revision `f821af159246ab4ac84669d42533281366bc55ab`. The source map records exact paths, byte lengths, and hashes for the native renderer, extractor, scoring sources, model files, tokenizer, head, scaler, and this pilot's implementation.

No model weights or CUDA context may be opened until the pre-model audit passes and the population and selected parity panel have been written. The tokenizer may be loaded locally to materialize the prospective label-free panel. Every model asset is read-only and local; no download or dependency installation is permitted.

## Population and information boundary

Generate 32 new initial states: eight each for Goal reached, unique applicable action, multiple applicable actions, and complete inventory with no applicable action. Each state has one deterministic 36-candidate universe and nested first-12, first-24, and full-36 views. The 36 rows balance 12 original, 12 contains, and 12 passive forms. The fixed-universe public N aliases are selected from unused Entity2–Entity127 labels by the exact N-PUBLIC-v02 SHA-256 rule and reused across all three views.

Runtime may receive only request/state identity, Current, Goal, the public question, the public inventory-complete flag, the active candidate view, and model-derived observations. Construction cell, seed/counter, hidden edges, valid candidate IDs, and privileged graph annotations remain escrowed. Prediction receipts are committed before the single DEV-A truth opening. DEV-B, DEV-C, and TERMINAL remain closed.

The unchanged native encoder emits 1536 FP32 values: final-layer question-token mean followed by premise-token mean, excluding padding and special tokens. Rendering, tokenization, four-text batches, selector/scaler, candidate order, FP32 arithmetic, and stop tie behavior follow the bound native sources. Every observation binds request, revision, state, active-menu, observer/config, ABI, and cache identities.

### Terminal evidence and typed composition

Goal reached is witnessed by the public equality Current = Goal at every menu size. BLOCKED requires a public complete-inventory witness, the entire 36-candidate active view, and zero outgoing actions from Current. A 12- or 24-candidate view cannot prove no applicable action. When Goal reached and no-action witnesses coexist, an unopposed stop composes to COMPLETE. Any selected action in conflict with either valid terminal witness composes to UNKNOWN with reason `TERMINAL_ACTION_CONFLICT`. Matching, valid, request-bound Q and N selections yield `CONTINUE_CANDIDATE`; unavailable evidence or observer disagreement yields UNKNOWN with a specific reason. Q-first is disabled.

## Comparisons and parity

Report native R, incidence-masked R, Q, N-PUBLIC U0/U1, legacy C0, typed GF1, and its binary adapter. Compare an exact Goal-endpoint lexical rule, a deterministic public-text shortest-path rule with occurrence-order tie-breaking, and a separately scored privileged full-graph reference. Privileged truth never enters runtime decisions.

Materialize four label-free DEV-A parity requests after tokenizer length calculation and seal their IDs before loading weights. Recompute the exact same four-text groups with the unchanged `FF-UB-53 Engine.batch`. Require maximum absolute feature deviation ≤1e-6, relative deviation (denominator floor 1e-6) ≤1e-6, selector-score deviation ≤1e-6, and 100% agreement for each raw policy on all three menu views. Repeat one selected request with the adapter and require byte-identical FP32 features. Any mismatch is preserved and stops the run.

## Resource envelope

The owner-authorized local allocation is one NVIDIA GeForce RTX 3080 with at least 12,288 MiB total and 7,168 MiB free at preflight; this is the available owner-approved device and is below the larger device proposed for GF1-A. PyTorch's extractor-process caching allocator reserved peak is capped at 4 GiB; this excludes CUDA context, driver, and other non-allocator allocations, so `total_gpu_memory_claimed=false`. Host preflight preserves the parent proposal's 32 GiB physical-memory floor (34,359,738,368 bytes), requires 8 GiB available, applies an 8 GiB process working-set ceiling, and requires 32 GiB free on the output volume. Limits are 8,192 encoder input rows, 2,048 four-text encoder batches, 300 cumulative CPU seconds on two CPU threads, 1,800 GPU wall seconds, and 2,700 total stage seconds. The static upper bound is 7,992 encoder rows / 1,998 batches, including the main extraction, native parity, and repeat. All actual work and failed requests are recorded. No unrelated process is killed or preempted.

## Acceptance, stop, and interpretation

Successful First Light requires identity and provenance checks, sealed population, intact firewall, valid observer bindings, declared native parity, correct typed composition, and all resource caps. Report task behavior descriptively by policy and menu size; impose no pilot accuracy threshold and make no qualification, broad relational-understanding, prospective-terminal, or rollout-success claim. The run does not fit, optimize, roll out, deploy, or promote anything.

On any identity, provenance, information-boundary, parity, or resource failure, preserve the attempt and stop. Do not repair in place or access additional oracle artifacts. A successful closeout may propose a next developmental scope; it grants no new authority.
