# Phoenix Forge · Next Research Pass R2

## Scope and status

The current flight is closed by `FLIGHT_CLOSEOUT_DECISION_R1.md`. This agenda
defines the next research questions; it is **not execution authorization**.
Remain Enoch-only: use `THE COMPLETE Enoch.txt` as the sole natural-language
corpus. Keep parsed documents, mentions, indexes, cache payloads, and
intermediate graph products transient. Do not expand to the Bible, the user's
story, manuscript collections, Library documents, or KESTREL data.

The CPU inference path is the exact implementation reference for regression
and parity checks, not semantic ground truth. CUDA remains a separate,
unqualified semantic candidate. The next campaign must compare both against
independently human-adjudicated evidence, with the adjudication protocol and
evidence frozen before provider results are compared.

## Work packages

### A · Human-adjudicated semantic qualification

Create a bounded, independently adjudicated Enoch evidence set before running
the provider comparison. Blind adjudicators to provider identity and output
where practical. Freeze source revision, model, labels, thresholds, regions,
adjudication rules, and scoring before inference. Report agreement, precision,
recall, unresolved cases, and adjudicator disagreements separately for CPU and
CUDA. Keep output-parity with CPU as an engineering measure, not a substitute
for semantic quality. Do not promote either provider from model self-agreement.

### B · Adaptive inference

Investigate deterministic ways to avoid repeated neural work, beginning with
the qualified transient CPU NER cache for unchanged regions and tested
insertion/deletion cases. Separately test any cheap screening signal, including
exact dictionary evidence, against full inference on the same frozen Enoch
revision and the adjudicated evidence set.

Report regions screened, regions sent to the model, exact identity/span
agreement, recall against adjudicated evidence, end-to-end latency, peak RAM,
and GPU memory. Any lost adjudicated mention is a correctness failure unless a
separate quality contract is frozen in advance.

### C · Dependency-aware incremental compilation

Carry forward the existing CPU NER cache architecture and its tested parity
behavior. Extend dependency-aware invalidation through source-backed mention
binding, ALEX matches, meaning frames, evidence anchors, and graph assembly.
Keep revision-local mention offsets separate from absolute source coordinates.

Exercise unchanged refresh, one-chapter insertion/edit/deletion, downstream
offset shifts, and changed model, dictionary, configuration, and graph rules.
Compare each incremental result with a clean full rebuild, including stable
IDs, ordering, provenance, and invariant counts. Measure avoided inference and
reconstruction work; do not claim a complete incremental compiler until these
downstream stages pass.

### D · Heterogeneous CPU/GPU execution

Keep CUDA separate until operator placement is evidenced and both providers
are assessed against the human-adjudicated evidence. Then test fixed-shape CPU,
GPU, and mixed schedules before any workload-aware dispatcher. Measure complete
operation latency and resource use with interleaved repeats; preserve CPU
fallback. No timing from the previous single cold pass is a speed claim.

### E · Shared contextual computation with KESTREL

Start with interface and dependency-identity design only: specify what could be
shared, how source/model/configuration versions bind it, and how each consumer
checks provenance and invalidation. Do not import KESTREL data or combine
corpora in this Enoch-only pass. Any cross-project data test needs separately
scoped authorization and retention rules.

## Execution and retention gates

1. Freeze source, model, runtime, labels, and adjudication rules before each
   comparison; preserve every attempt, including failures and superseded runs.
2. Evaluate correctness against human-adjudicated evidence before speed. Keep
   exact CPU parity as a separate engineering measure.
3. Pair and interleave matched CPU/GPU workloads; account for model state,
   batch shape, stage latency, wall time, process RAM, free system RAM, GPU
   memory, and system-wide utilization.
4. Prove GPU placement with operator-level evidence, not a device flag alone.
5. Persist aggregate results, hashes, timings, resource metadata, and
   adjudication provenance. Discard raw Enoch text, parsed documents, mentions,
   cache payloads, indexes, and intermediate graph products after each run.
6. No production promotion or corpus expansion without a separate decision
   and qualification evidence.
