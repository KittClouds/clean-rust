# Phoenix Forge · Next Research Pass

## Scope and status

This is a research agenda, not an execution authorization. The current Forge
flight is closed with F01's CPU/CUDA mismatch characterized. Work remains
Enoch-only: use `THE COMPLETE Enoch.txt` as the sole natural-language corpus,
keep parsed documents, mentions, indexes, and intermediate graph products
transient, and retain only metadata receipts. Do not expand to the Bible, the
user's story, manuscripts, library documents, or KESTREL data in this pass.

The optimization-skill transfer is its experimental discipline: freeze source,
model, runtime, and output identity; change one factor at a time; pair and
interleave control/candidate runs; qualify correctness before ranking speed;
measure the whole operation and resource envelope; preserve failed attempts.
LLM-serving controls such as token throughput, KV-cache size, and speculative
decoding do not apply to this finite NER and graph pipeline.

## Work packages

### A · Adaptive inference

Investigate deterministic ways to avoid repeated neural work, starting with
exact content-identity reuse and dependency checks already demonstrated by the
transient CPU cache. Separately test any proposed cheap screening signal
(including exact dictionary evidence) against a full GLiNER pass on the same
fixed Enoch revision.

For every candidate, report windows/regions screened, windows actually sent to
the model, exact identity and span agreement, recall of the full-run mention
set, end-to-end latency, peak RAM, and any GPU memory. A filter that drops a
full-run mention is a correctness failure unless a separate, predeclared
quality contract explicitly permits it. Do not use B08 or model agreement as
human ground truth; this work measures preservation of the existing runner's
behavior, not scientific entity quality.

### B · Dependency-aware incremental compilation

Extend transient invalidation from NER payloads through source-backed mention
binding, ALEX matches, meaning frames, evidence anchors, and graph assembly.
Represent dependencies with compact content/configuration identities and
invalidate only the downstream products that depend on an edit. Keep revision-
local mention offsets separate from absolute source coordinates so shifted
chapters can be rebound safely.

Exercise unchanged refresh, one-chapter insertion/edit/deletion, downstream
offset shifts, changed model/configuration, changed dictionary, and changed
graph rules. For each case compare the entire incremental result against a
clean full rebuild, including stable IDs, ordering, provenance, and invariant
counts. Measure actual avoided inference and reconstruction, not cache lookup
latency alone. Drop all parsed/cached products before writing receipts.

### C · Heterogeneous CPU/GPU execution

Treat routing as blocked until provider and F02 batch-shape outputs satisfy an
explicit correctness contract. The F01 diagnostic found 4,421 shared mention
identities and two unmatched identities on each side; both providers differed
from frozen B08. First establish operator-placement evidence and localize the
provider differences. Then qualify fixed-shape CPU/GPU and mixed schedules
against a frozen reference before testing a dispatcher.

Only after correctness passes, benchmark workload-aware routing by complete
operation: model-load state, window count, batch size, stage latency, wall time,
peak process RAM, free system RAM, GPU memory, and system-wide utilization.
Interleave CPU/control and GPU/candidate pairs, repeat enough pairs for stable
medians and spread, and record GPU contention. Never call one cold run a speed
win. Keep CPU fallback available and do not modify production runners.

### D · Shared contextual computation with KESTREL

Eventually investigate whether shared contextual computation can reduce
duplicate work across Forge and KESTREL. Begin with an interface and dependency
identity design only: define what can be shared, how source/model/configuration
versions bind it, and how each consumer verifies provenance and invalidation.
Do not import KESTREL data or combine corpora in this Enoch-only pass. Any
cross-project data test requires a separately scoped authorization and
retention protocol.

## Exit gates

1. Every candidate has a frozen source/model/runtime identity and a new
   immutable attempt record; failures and superseded attempts remain intact.
2. Correctness is evaluated before speed. No candidate is promoted on timing
   alone, and no semantic-quality claim is inferred from model self-agreement.
3. Paired tests use identical source regions, labels, thresholds, and workload;
   CPU and GPU arms are interleaved where hardware permits.
4. Resource measurements cover the entire operation. GPU placement is proven
   from operator-level evidence, not merely a device flag or provider load.
5. Only aggregate counts, hashes, timings, and resource metadata persist. Raw
   Enoch text, parsed documents, mentions, cache payloads, indexes, and
   intermediate graph products are discarded after each run.
6. No production promotion or corpus expansion occurs without a separate
   decision and its own qualification evidence.
