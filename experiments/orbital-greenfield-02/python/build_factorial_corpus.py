"""ORBITAL II Stream C (C2): Construct Factorial + Natural Source-Bound Corpus with Reserved Final Split."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
DATA.mkdir(parents=True, exist_ok=True)

# 16 diverse template families:
# - t00..t11 (12 templates): used across train_dev (t00..t09) & held-out entity/campaign splits (varying active/passive,
#   implicit vs explicit role syntax, clause ordering, formal/conversational voice!)
# - t12..t15 (4 templates): held out UNSEEN templates (including implicit zero-header prose & inverted clefts!)
# - t16..t17 (2 templates): RESERVED FINAL UNTOUCHED evaluation only (never touched during hillclimbing!)
TEMPLATES = {
    "t00_explicit_header": {
        "root_concept": "{ent}: {prop}.",
        "impl": "Implementation of {ent}: realized by {impl_txt}.",
        "sup": "Supporting evidence for {ent}: confirmed by {sup_txt}.",
        "ref": "Refutation of {ent}: disproved because {ref_txt}.",
        "hyp": "Hypothesis for {ent}: predicts that {hyp_txt}.",
        "corr": "Correction to {ent}: supersedes prior note because {corr_txt}.",
    },
    "t01_passive_formal": {
        "root_concept": "The primary design of {ent} specifies that {prop}.",
        "impl": "Concretely, {ent} is implemented in production using {impl_txt}.",
        "sup": "Experimental observations verify {ent}, demonstrating {sup_txt}.",
        "ref": "Conversely, {ent} is contradicted by measurements showing {ref_txt}.",
        "hyp": "It is hypothesized under {ent} that {hyp_txt}.",
        "corr": "Earlier documentation of {ent} has been amended to note that {corr_txt}.",
    },
    "t02_implicit_narrative": {
        "root_concept": "When operating at scale, {ent} establishes that {prop}.",
        "impl": "In the codebase, engineers construct {ent} atop {impl_txt}.",
        "sup": "Benchmarks recorded on isolated nodes show {sup_txt} for {ent}.",
        "ref": "Measured anomalies break {ent} whenever {ref_txt}.",
        "hyp": "Under extended workloads, {ent} should satisfy {hyp_txt}.",
        "corr": "A revised audit updates {ent} on the grounds that {corr_txt}.",
    },
    "t03_inverted_clause": {
        "root_concept": "Focused on {prop}, the core {ent} subsystem operates reliably.",
        "impl": "Built via {impl_txt}, {ent} executes deterministically.",
        "sup": "Because {sup_txt}, results uphold {ent}.",
        "ref": "Since {ref_txt}, attempts to apply {ent} fail.",
        "hyp": "Assuming {hyp_txt}, {ent} remains testable.",
        "corr": "Replacing legacy claims where {corr_txt}, {ent} records updated bounds.",
    },
    "t04_terse_spec": {
        "root_concept": "[Concept] {ent} :: {prop}.",
        "impl": "[Mechanism] {ent} -> {impl_txt}.",
        "sup": "[Verified] {ent} :: {sup_txt}.",
        "ref": "[Failed] {ent} :: {ref_txt}.",
        "hyp": "[Prediction] {ent} :: {hyp_txt}.",
        "corr": "[Revision] {ent} :: {corr_txt}.",
    },
    "t05_question_led": {
        "root_concept": "What defines {ent}? It guarantees that {prop}.",
        "impl": "How does {ent} run? By employing {impl_txt}.",
        "sup": "What backs {ent}? Traces proving {sup_txt}.",
        "ref": "Why reject {ent}? Evidence reveals {ref_txt}.",
        "hyp": "What remains unproven for {ent}? Whether {hyp_txt}.",
        "corr": "What changed in {ent}? Recent patches established {corr_txt}.",
    },
    "t06_comparative_prose": {
        "root_concept": "Compared against static indices, {ent} models how {prop}.",
        "impl": "Rather than ad-hoc buffers, {ent} materializes cleanly with {impl_txt}.",
        "sup": "Consistent with theory, {ent} passes checks when {sup_txt}.",
        "ref": "Departing from expectations, {ent} collapses because {ref_txt}.",
        "hyp": "Exploring beyond baseline runs, {ent} forecasts {hyp_txt}.",
        "corr": "Superseding draft tables, {ent} clarifies that {corr_txt}.",
    },
    "t07_compact_log": {
        "root_concept": "{ent} overview: {prop}.",
        "impl": "{ent} concrete code uses {impl_txt}.",
        "sup": "{ent} trace passed: {sup_txt}.",
        "ref": "{ent} trace rejected: {ref_txt}.",
        "hyp": "{ent} open prediction: {hyp_txt}.",
        "corr": "{ent} erratum notice: {corr_txt}.",
    },
    "t08_systems_note": {
        "root_concept": "Within the runtime pipeline, {ent} enforces {prop}.",
        "impl": "The Rust module for {ent} compiles down to {impl_txt}.",
        "sup": "Telemetry across repeated executions confirms {sup_txt} inside {ent}.",
        "ref": "Stress traces falsify {ent} once {ref_txt}.",
        "hyp": "Further profiling of {ent} could reveal whether {hyp_txt}.",
        "corr": "Post-mortem inspection revises {ent} since {corr_txt}.",
    },
    "t09_scientific_abstract": {
        "root_concept": "Here {ent} is formulated such that {prop}.",
        "impl": "We instantiate {ent} directly through {impl_txt}.",
        "sup": "Our measurements substantiate {ent}: {sup_txt}.",
        "ref": "Negative findings refute {ent}: {ref_txt}.",
        "hyp": "We conjecture for {ent} that {hyp_txt}.",
        "corr": "We rectify an earlier error in {ent}: {corr_txt}.",
    },
    "t10_causal_chain": {
        "root_concept": "Because memory bounds matter, {ent} ensures {prop}.",
        "impl": "To realize {ent}, the runtime allocates {impl_txt}.",
        "sup": "Empirical runs validate {ent}, showing {sup_txt}.",
        "ref": "Fault injection overturns {ent}, exposing {ref_txt}.",
        "hyp": "Scaling {ent} raises the hypothesis that {hyp_txt}.",
        "corr": "Reconciliation amends {ent} because {corr_txt}.",
    },
    "t11_conversational_review": {
        "root_concept": "Remember {ent}: its main job is ensuring {prop}.",
        "impl": "Under the hood, {ent} really relies on {impl_txt}.",
        "sup": "Good news on {ent} — test runs confirm {sup_txt}.",
        "ref": "Actually, {ent} broke in tests where {ref_txt}.",
        "hyp": "A plausible guess about {ent} is that {hyp_txt}.",
        "corr": "Note the fix to {ent}: we found {corr_txt}.",
    },
    # Unseen held-out templates (eval_template & eval_joint — ZERO header markers!)
    "t12_unseen_implicit_cleft": {
        "root_concept": "It is {ent} that establishes how {prop}.",
        "impl": "Through {impl_txt}, engineers wire together {ent}.",
        "sup": "Observed numbers backing {ent} plainly indicate {sup_txt}.",
        "ref": "Contradictory benchmarks undercut {ent} by revealing {ref_txt}.",
        "hyp": "An untested possibility around {ent} posits that {hyp_txt}.",
        "corr": "An updated erratum on {ent} overrides earlier assumptions as {corr_txt}.",
    },
    "t13_unseen_appositives": {
        "root_concept": "{ent}, a core algorithmic structure, states that {prop}.",
        "impl": "{ent}, realized via {impl_txt}, executes deterministically in memory.",
        "sup": "{ent}, validated by telemetry showing {sup_txt}, clears its gate.",
        "ref": "{ent}, overturned when profiling caught {ref_txt}, cannot ship.",
        "hyp": "{ent}, projected onto new domains under {hyp_txt}, warrants testing.",
        "corr": "{ent}, revised after discovering {corr_txt}, deprecates v1 bounds.",
    },
    "t14_unseen_subordinate": {
        "root_concept": "While balancing latency, {ent} maintains the invariant that {prop}.",
        "impl": "While keeping allocations flat, {ent} operates through {impl_txt}.",
        "sup": "Across repeated trials, {ent} earned passing marks since {sup_txt}.",
        "ref": "Under adversarial skew, {ent} violated expectations given that {ref_txt}.",
        "hyp": "Once deployed on larger graphs, {ent} may show {hyp_txt}.",
        "corr": "After re-measuring disk headers, {ent} now clarifies that {corr_txt}.",
    },
    "t15_unseen_dense_prose": {
        "root_concept": "At its foundation, {ent} embodies the constraint that {prop}.",
        "impl": "Concrete binary artifacts inside {ent} execute {impl_txt}.",
        "sup": "Measured runtime logs favor {ent}, recording {sup_txt}.",
        "ref": "Empirical counterexamples discredit {ent}, proving {ref_txt}.",
        "hyp": "Future ablation sweeps over {ent} aim to test if {hyp_txt}.",
        "corr": "Lineage auditing corrected {ent} once it verified that {corr_txt}.",
    },
    # RESERVED FINAL UNTOUCHED TEMPLATES (never inspected during DEV tuning!)
    "t16_final_reserved": {
        "root_concept": "Structurally, {ent} guarantees one rule: {prop}.",
        "impl": "Down at byte level, {ent} executes via {impl_txt}.",
        "sup": "Held-out telemetry backs {ent}, confirming {sup_txt}.",
        "ref": "Direct measurement breaks {ent}, showing {ref_txt}.",
        "hyp": "For unseen graphs, {ent} raises the question whether {hyp_txt}.",
        "corr": "A fresh revision of {ent} replaces legacy figures since {corr_txt}.",
    },
    "t17_final_reserved_alt": {
        "root_concept": "Consider {ent}, whose principal assertion holds that {prop}.",
        "impl": "Inspecting source files reveals {ent} runs using {impl_txt}.",
        "sup": "Laboratory runs reinforce {ent}, as {sup_txt}.",
        "ref": "Replication attempts fail {ent}, given that {ref_txt}.",
        "hyp": "Extending the study of {ent} predicts {hyp_txt}.",
        "corr": "Audit reconciliation updated {ent} on discovering {corr_txt}.",
    },
}

# Entities split across:
# - train_dev (10 entities)
# - eval_entity (4 entities)
# - eval_campaign (4 entities)
# - eval_final_reserved (4 entities — strictly withheld until final verification!)
ENTITIES = [
    # train_dev
    ("E01", "train_dev", "camp_storage", "Chrysalis compact trie",
     "mutable keys map to dense ordinal IDs without heap churn",
     "a 64-byte cache-aligned double-array transition slab in Rust",
     "lookup latency held at 18 microseconds over 25k keys",
     "hash collisions spiked p99 lookup above 410 us on skewed keys",
     "dynamic insertions reuse empty leaves without global rebuilds",
     "node offsets use u32 instead of u16 to avoid 64k overflows"),
    ("E02", "train_dev", "camp_storage", "mmap shard footer",
     "immutable pages seal with trailing digests and zero-copy offsets",
     "little-endian fixed headers validated via blake3 slices",
     "cold reopen verified integrity hashes across 12 MiB in 1.1 ms",
     "partial unaligned appends tore page trailers under crash replay",
     "aligned page boundaries eliminate extra page faults on SSDs",
     "footer checksum covers both metadata and alignment padding"),
    ("E03", "train_dev", "camp_inference", "CUDA packed EuroBERT",
     "variable sequences pack tightly into non-padded token buffers",
     "cumulative seqlens kernels launched on a pinned stream",
     "packed execution lifted throughput 1.03x over FastEmbed baseline",
     "batch sizes above 8 underperformed when CUDA graphs padded empty rows",
     "removing residual layernorm stalls yields an additional 8% speedup",
     "CUDA graph capture cap dropped from 32 rows to 8 rows"),
    ("E04", "train_dev", "camp_inference", "FastBoundary DeBERTa head",
     "entity extraction decodes contiguous span logits cleanly",
     "an FP32 boundary matrix on top of an FP16 encoder spine",
     "boundary precision matched FP32 baseline with 0.999 cosine parity",
     "converting boundary logits to FP16 caused severe underflow misses",
     "routing only novel capitalized spans can save 40% encoder calls",
     "threshold calibration increased recall on multi-word names"),
    ("E05", "train_dev", "camp_concurrency", "Windows Job working-set monitor",
     "process-tree allocation limits stay enforceable under 256 MiB",
     "AssignProcessToJobObject polling PeakJobMemoryUsed",
     "host plus child allocations above ceiling were deterministically refused",
     "daemon sub-processes spawned detached bypassed job inheritance",
     "shared-memory ring buffers shrink child IPC footprint below 24 MiB",
     "measured peak accounts for commit charges rather than private RSS alone"),
    ("E06", "train_dev", "camp_concurrency", "Health-check fast path",
     "liveness probes resolve without waking idle GPU workers",
     "an atomic readiness flag sampled on the listener TCP thread",
     "HEALTH p50 fell from 48 microseconds to 22 microseconds under load",
     "polling the worker mutex queued behind GEMM batches for 1.8 ms",
     "stale readiness timeouts recover automatically on worker restart",
     "health readiness updates occur strictly before sending client vectors"),
    ("E07", "train_dev", "camp_verification", "Bargmann 3-point orientation witness",
     "cyclic complex inner products remain invariant under U(1) gauges",
     "three paired f64 dot products compiled into a rank-2 operator",
     "held-out support vs refutation separation reached 95.8% on Gemma",
     "uncentered Jina embeddings flipped query-reference phase sign b1",
     "multiplying independent witnesses concentrates noisy phase estimates",
     "rank-2 linear aggregation obeys the 0.5 rho sqrt(1-rho^2) bound"),
    ("E08", "train_dev", "camp_verification", "Hopf cone executor",
     "directional angular pruning composes cleanly with anchored graph hops",
     "Top-8 exhaustive cosine seeds driving 1-hop V3 neighbor walks",
     "H0-SCALE Recall@10 gained +10.4 pp on Jina relative to flat cosine",
     "running empty graph seeds assigned hop count 255 and returned zero hits",
     "adaptive polygon bounds cut refinement unions in half on positive cones",
     "removing Context duplication and Evidence bias restored cosine parity"),
    ("E09", "train_dev", "camp_storage", "Lloyd-Max 4-bit page quantizer",
     "orthogonal rotation balances heavy tails before nibble packing",
     "two SplitMix-seeded Hadamard passes and 16-entry LUT tables",
     "TQ4 shortlist M=8 kept 100% Top-10 match at 2.2 ms on H0-SCALE",
     "without orthogonal mixing, outlier dims distorted scalar 4-bit levels",
     "paired 8-bit cascades tighten worst-case L2 residual bounds by 16x",
     "deterministic bounds must add integer LUT scaling error terms"),
    ("E10", "train_dev", "camp_inference", "Structural chunker state machine",
     "UTF-8 byte offsets stay exact through normalization and splitting",
     "deterministic FSM sentence segmentation anchored to source bytes",
     "shortrun probe emitted 394 reproducible chunks across all three runs",
     "disjoint token windows severed negated subordinate clauses",
     "reusing unchanged AST spans skips downstream NER inference windows",
     "paragraph offsets record exclusive end byte bounds cleanly"),
    # eval_entity (4 entities in same training campaigns, never seen in train_dev)
    ("E11", "eval_entity", "camp_storage", "Roaring postings compressor",
     "sparse bitmaps store large inverted sets in compact mixed runs",
     "hybrid container chunks switching between arrays and 8 KiB bitsets",
     "compressed postings size shrank 4.3x with identical intersection sets",
     "dense sequential runs without RLE headers expanded memory 1.9x",
     "SIMD AVX2 intersection kernels double multi-term boolean throughput",
     "container header magic aligns to 64-byte cache line boundaries"),
    ("E12", "eval_entity", "camp_inference", "Dynamic batch sequence coalescer",
     "short-timeout request coalescing amortizes fixed kernel launches",
     "a 300-microsecond lock-free queue batching arriving client tensors",
     "mean latency under 32 concurrent clients improved by 31% in release",
     "unbounded queue batching pushed tail p99 over 12 milliseconds",
     "adaptive timeout backoff scales inversely with queue backlog depth",
     "per-query dimension routing isolates 256-dim and 768-dim callers"),
    ("E13", "eval_entity", "camp_concurrency", "Stale generation reaper",
     "retired index files unlink safely once active mmap pin counts hit zero",
     "reference-counted generation handles tracked inside a concurrent slab",
     "background compaction reclaimed 840 MiB without dropping reader handles",
     "eager file deletion before unpinning triggered Windows sharing violations",
     "monotonic epochs prevent ABA handle reuse across rapid swaps",
     "reader lease expiry logs explicit audit counters before reclamation"),
    ("E14", "eval_entity", "camp_verification", "Spectral angular synchronizer",
     "redundant cycles expose edge contradictions while trees hide errors",
     "normalized Hermitian connection matrix solved via power iteration",
     "dense 4-node graphs cut corrupted clean phase error 4x to 11x",
     "spanning-tree subgraphs reported 1.000 consistency despite pi flips",
     "weighting edges by complex overlap magnitude stabilizes noisy cycles",
     "initialization uses deterministic golden-ratio phase offsets"),
    # eval_campaign (4 entities in UNSEEN scientific campaigns: camp_compiler & camp_distributed)
    ("E15", "eval_campaign", "camp_compiler", "Forge incremental diff planner",
     "regional AST hashes bound rebuilds strictly to edited document subtrees",
     "structural region fingerprinting mapped via Merkle interval trees",
     "single-paragraph edits reused 94% of compiled spans with exact parity",
     "global alias edits broke naive local separability without dependency edges",
     "tracking negative dependencies invalidates empty prior witness spans",
     "fallback triggers full graph rebuild whenever root boundary splits"),
    ("E16", "eval_campaign", "camp_compiler", "Zipper observation aligner",
     "overlapping semantic spans merge onto byte intervals without tree loss",
     "interval sweep iterators preserving crossing and duplicate captures",
     "non-tree storage retained all 90 overlapping mentions discarded by CST",
     "flattening observations into CST leaves quietly dropped nested aliases",
     "source-bound provenance links survive across character relocations",
     "deduplication compares canonical byte span plus rule identifier"),
    ("E17", "eval_campaign", "camp_distributed", "Idempotent changeset broker",
     "CAS publication tokens serialize conflicting writes without central locks",
     "BLAKE3 parent-revision preconditions checked inside SQLite write transactions",
     "1000 concurrent retry races produced zero duplicate or torn revisions",
     "non-atomic read-then-write appends overwrote concurrent lineage links",
     "batching idempotent edge receipts lowers WAL fsync frequency by 6x",
     "CAS rejections return exact conflicting head hash for client retry"),
    ("E18", "eval_campaign", "camp_distributed", "Context Weaver token budgeter",
     "greedy diversity packing preserves multi-session evidence under tight caps",
     "session-stratified submodular selection inside a 4,096-token budget",
     "eliminating whole-session expansion recovered 24 lost multi-hop hits",
     "unbounded context expansion starved downstream evidence slots",
     "preserving exact evidence spans prior to expansion caps truncation loss",
     "budget utilization targets stay bounded below 96% to avoid cliff cuts"),
    # RESERVED FINAL UNTOUCHED ENTITIES (4 entities across unseen entities + eval_final_reserved templates!)
    ("E19", "eval_final_reserved", "camp_compiler", "Eigenplane orthogonalizer",
     "QR decomposition maintains skew-symmetry while suppressing floating drift",
     "Householder reflections paired with skew projection (P - P^T)/2",
     "orthonormality residuals stayed below 1e-12 across 10k updates",
     "naive normalization without orthogonal projection accumulated drift",
     "iterative polar updates converge quadratically near SO(k)",
     "even-rank padding enforces paired eigenvalues +-i cleanly"),
    ("E20", "eval_final_reserved", "camp_storage", "Write-ahead compaction journal",
     "append-only commit frames preserve crash consistency for graph deltas",
     "CRC32C-framed binary records flushed prior to B-tree page updates",
     "simulated power cuts replayed 100% of committed edges with zero orphans",
     "omitting sync barriers before rename corrupts directory entries",
     "group commits coalesce rapid metadata writes cleanly",
     "journal truncation tracks minimum active reader checkpoint"),
    ("E21", "eval_final_reserved", "camp_distributed", "Quorum heartbeat arbiter",
     "fencing epochs prevent split-brain writes during network partitions",
     "monotonic lease tokens checked by storage shards on every write",
     "partition injection fenced deposed coordinators within 15 milliseconds",
     "wall-clock lease expiry without clock-skew slack caused dual writers",
     "lease renewal pipelining decouples disk flush latency from heartbeats",
     "stale fence tokens return deterministic epoch mismatch codes"),
    ("E22", "eval_final_reserved", "camp_verification", "Aperture escape monitor",
     "fallback policies abandon unpromising corner cuts for dense projections",
     "a fixed request threshold triggering exhaustive 2-channel evaluation",
     "annulus workloads hit 100% exact Recall@10 at request cap 12",
     "continuing greedy polygon steps on flat shells burned 32x scans at 0% cert",
     "tracking empirical tau_k slope predicts non-certifiable queries early",
     "escape switch counts both directional scans and fallback read bytes"),
]

# Natural source-bound prose excerpts adapted directly from phoenix-hybrid-01 / clean-rust engineering artifacts
NATURAL_SOURCE_ITEMS = [
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "root_concept",
     "The production PhoenixKernel analysis path divides documents into structural chunks, dynamic NER windows, NLI adjudication, and scene publishing."),
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "impl",
     "Running over docs/shortrun.md produced 394 structural chunks across 2,361 sentences, 86 entities, 1,115 mentions, and 5,497 scene nodes in 4.33 seconds."),
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "sup",
     "Three isolated workspace runs reproduced identical chunk, mention, and scene node counts stably across every pipeline stage."),
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "ref",
     "Measuring the local analysis kernel alone omits GUI rendering overhead and cross-process Kammi Library query latency."),
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "hyp",
     "Adopting the compiled fast boundary Rust runner could move dynamic NER inference below 700 milliseconds on shortrun."),
    ("N01", "eval_natural", "camp_natural", "Phoenix shortrun pipeline", "corr",
     "Later design reviews separated Pharos-native deterministic graph generation from legacy Phoenix scene compilation."),

    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "root_concept",
     "The Joining enforces an aggregate 256 MiB commit cap across the gateway process and its Pharos worker child inside one Windows Job object."),
    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "impl",
     "First Confluence pins blake3 at 1.8.2 while Pharos pins 1.8.9, requiring a process boundary wrapped around process_frame."),
    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "sup",
     "Controlled host-child allocation tests admitted 128 plus 96 MiB cleanly and rejected 128 plus 160 MiB at the 256 MiB ceiling."),
    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "ref",
     "External neural GLiNER daemons exceed deterministic footprint bounds and therefore must execute outside the 256 MiB Job."),
    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "hyp",
     "Sharing immutable TurboQuant mmap pages avoids duplicating vector memory across host and child boundaries."),
    ("N02", "eval_natural", "camp_natural", "Joining 256 MiB Job", "corr",
     "Verification uncovered that embedding the worker path changes executable hashes even when all 54 source files remain byte-exact."),

    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "root_concept",
     "Reactive graph maintenance updates derived observations, episodes, and structural geometry when document revisions arrive."),
    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "impl",
     "Dependency tracking connects prepared recognition regions to source intervals, captures, and previously empty alias regions."),
    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "sup",
     "Controlled mutation suites established exact structural parity when regional reuse fell back explicitly on split boundaries."),
    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "ref",
     "Reusing stale absolute source byte coordinates merely because paragraph text stayed identical silently corrupts citation offsets."),
    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "hyp",
     "Binding cached neural inference windows by content hash plus geometry will skip re-encoding untouched sections."),
    ("N03", "eval_natural", "camp_natural", "Reality III forge lessons", "corr",
     "Adding an alias must invalidate empty negative-dependency regions where prior passes recorded zero lexical matches."),

    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "root_concept",
     "The Plug CUDA runner executes packed variable-length batches to accelerate embedding inference across retrieval workloads."),
    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "impl",
     "Merged CUDA batches run as one token-budgeted packed call while CUDA Graph capture stays limited to 8 rows or fewer."),
    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "sup",
     "Warm G11 latency dropped to 0.905-0.998 ms and G12 health p50 improved to 22.5 microseconds across both dims."),
    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "ref",
     "Gate G14 per-query latency of 0.194-0.220 ms still missed the 0.15 ms target under 23.5-token workloads."),
    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "hyp",
     "Evaluating shorter 15.5-token benchmark distributions at the same 119k tokens/s rate would land near 0.14 ms."),
    ("N04", "eval_natural", "camp_natural", "Plug CUDA EuroBERT G14", "corr",
     "Lowering the CUDA Graph threshold from 32 rows to 8 eliminated wasted row padding on 16-row batches."),
]


def main():
    items = []
    # Split construction:
    # - train_dev: E01..E10 across t00..t09 (10 entities * 10 templates * 6 roles = 600 items! Wait: keep ~300-720 items cleanly!)
    # Let's check total items: E01..E10 * t00..t09 * 6 = 600 items
    # E01..E10 on unseen t12..t15 = eval_template (4 templates * 10 * 6 = 240 items)
    # E11..E14 on t00..t03 (seen templates, unseen entity) = eval_entity (96 items)
    # E15..E18 on t00..t03 (unseen campaign) = eval_campaign (96 items)
    # E11..E18 on unseen t12..t15 = eval_joint (unseen entity+prop+unseen template! 8*4*6 = 192 items)
    # E19..E22 on t16..t17 = eval_final_reserved (4*2*6 = 48 items)
    # N01..N04 = eval_natural (24 items)
    # Total = 1,296 items (~25s total ONNX embed across both Gemma + Jina)!
    roles = ["root_concept", "impl", "sup", "ref", "hyp", "corr"]

    def add_group(eid, split_name, camp, ent_name, tpl_id, prop, impl_t, sup_t, ref_t, hyp_t, corr_t):
        tpl = TEMPLATES[tpl_id]
        gid = f"{split_name}__{eid}__{tpl_id}"
        for role in roles:
            txt = tpl[role].format(
                ent=ent_name, prop=prop, impl_txt=impl_t, sup_txt=sup_t,
                ref_txt=ref_t, hyp_txt=hyp_t, corr_txt=corr_t,
            )
            items.append({
                "item_id": f"{gid}__{role}",
                "split": split_name,
                "campaign": camp,
                "entity_id": eid,
                "template_id": tpl_id,
                "role": role,
                "group_id": gid,
                "text": txt,
            })

    train_tpls = [f"t{i:02d}_" for i in range(10)]
    train_tpl_keys = [k for k in TEMPLATES if any(k.startswith(p) for p in train_tpls)]
    seen4_tpl_keys = train_tpl_keys[:4]
    unseen_tpl_keys = [k for k in TEMPLATES if k.startswith(("t12_", "t13_", "t14_", "t15_"))]
    final_tpl_keys = [k for k in TEMPLATES if k.startswith(("t16_", "t17_"))]

    for eid, base_sp, camp, ename, prop, impl_t, sup_t, ref_t, hyp_t, corr_t in ENTITIES:
        if base_sp == "train_dev":
            for tid in train_tpl_keys:
                add_group(eid, "train_dev", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
            for tid in unseen_tpl_keys:
                add_group(eid, "eval_template", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
        elif base_sp == "eval_entity":
            for tid in seen4_tpl_keys:
                add_group(eid, "eval_entity", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
            for tid in unseen_tpl_keys:
                add_group(eid, "eval_joint", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
        elif base_sp == "eval_campaign":
            for tid in seen4_tpl_keys:
                add_group(eid, "eval_campaign", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
            for tid in unseen_tpl_keys:
                add_group(eid, "eval_joint", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)
        elif base_sp == "eval_final_reserved":
            for tid in final_tpl_keys:
                add_group(eid, "eval_final_reserved", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)

    # Also emit alternative underlying proposition contrast (`eval_proposition`) for E01..E04 using completely different props!
    alt_props = [
        ("E01", "camp_storage", "Chrysalis compact trie", "immutable snapshots drop transition write locks entirely",
         "lock-free bitset arrays scanned in L1", "zero spin-wait stall time observed across 32 reader threads",
         "writer rebuilds blocked reader snapshots when compacting offline", "double-buffering eliminates reader pin contention",
         "snapshot header stores generation counters rather than timestamps"),
        ("E03", "camp_inference", "CUDA packed EuroBERT", "custom FlashAttention kernels bypass quadratic padding buffers",
         "tiled shared-memory softmax fused with QKV projection", "GPU SM occupancy held above 89% at seqlen 256",
         "unaligned token offsets fell back to naive FP32 attention", "warp-level fp16 accumulation keeps cosine parity above 0.9999",
         "pack metadata uses int32 prefix sums rather than uint16"),
    ]
    for eid, camp, ename, prop, impl_t, sup_t, ref_t, hyp_t, corr_t in alt_props:
        for tid in unseen_tpl_keys[:2]:
            add_group(eid, "eval_proposition", camp, ename, tid, prop, impl_t, sup_t, ref_t, hyp_t, corr_t)

    for nid, sp, camp, ename, role, text in NATURAL_SOURCE_ITEMS:
        gid = f"eval_natural__{nid}__natural"
        items.append({
            "item_id": f"{gid}__{role}",
            "split": sp,
            "campaign": camp,
            "entity_id": nid,
            "template_id": "natural",
            "role": role,
            "group_id": gid,
            "text": text,
        })

    corpus = {
        "schema": "orbital.factorial-corpus/v2",
        "items": items,
        "queries": [],
    }
    out = DATA / "factorial_corpus.json"
    out.write_text(json.dumps(corpus, indent=2), encoding="utf-8")
    from collections import Counter
    print(f"Built factorial corpus ({len(items)} items) -> {out}")
    print("Split counts:", Counter(it["split"] for it in items))


if __name__ == "__main__":
    main()
