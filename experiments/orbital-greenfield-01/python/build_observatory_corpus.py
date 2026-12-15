import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "data" / "observatory_corpus.json"
OUT.parent.mkdir(parents=True, exist_ok=True)

# 24 entities across 4 distinct topical campaigns (6 entities each), zero overlap in surface stems.
ENTITIES = [
    # Campaign A: Systems & Storage (train_dev entities E00..E05)
    {"id": "E00", "campaign": "camp_storage", "name": "Chrysalis double-array trie", "impl": "radix page compaction table in Rust", "sup": "zero-allocation lookup in 18 microseconds", "ref": "global full-rebuild stall during batch delete", "hyp": "copy-on-write delta buffering prevents read pauses", "corr": "replaced inline mutation with versioned generation pointer", "spec": "byte-aligned node slab at offset 0x400", "early": "v1 single-threaded hash prototype", "late": "v3 concurrent snapshot-pinned trie"},
    {"id": "E01", "campaign": "camp_storage", "name": "BC1 append-only commit log", "impl": "SQLite WAL revision table with BLAKE3 chain", "sup": "atomic crash-recovery verified under fault injection", "ref": "unbounded WAL growth under long-lived reader transactions", "hyp": "periodic passive checkpointing bounds WAL size", "corr": "enforced compare-and-swap head check on publication", "spec": "512-byte WAL frame checksum validation failure", "early": "mutable row-update SQL prototype", "late": "immutable content-addressed revision DAG"},
    {"id": "E02", "campaign": "camp_storage", "name": "PHXANN2 memory-mapped graph index", "impl": "64-byte aligned HNSW file with strict bitmask filter", "sup": "sub-millisecond cold map open and zero copy reads", "ref": "missing Vamana long-range links degraded extreme-tail recall", "hyp": "two-stage rerank with exact float vectors restores tail", "corr": "corrected unaligned page padding before checksum verification", "spec": "page-3 tag-bitmask overflow at bit 63", "early": "in-memory adjacency vector list", "late": "frozen immutable mmap shard archive"},
    {"id": "E03", "campaign": "camp_storage", "name": "TurboQuant four-bit codebook", "impl": "orthogonal Hadamard mixing plus Lloyd-Max 4-bit packer", "sup": "4x memory savings with 99% Top-32 shortlist overlap", "ref": "raw cosine thresholding dropped orthogonal outliers at radius 0.9", "hyp": "dynamic top-64 shortlist reranking closes the accuracy gap", "corr": "fixed codebook boundary bin bias at zero centroid", "spec": "AVX2 8-lane unpack shuffle for 768-d vectors", "early": "uniform scalar 8-bit linear quantizer", "late": "calibrated 4-bit block-rotation quantizer"},
    {"id": "E04", "campaign": "camp_storage", "name": "Living-TMS dependency ledger", "impl": "OR-of-AND justification graph with reverse closure queue", "sup": "100% agreement with full-domain recompute oracle", "ref": "cycle check omitted on manual bulk edge imports", "hyp": "incremental dirty closure avoids full recomputation cost", "corr": "added negative absence scope index for closed-world assumptions", "spec": "edge dep-7741 cyclic cite rejected at insert", "early": "eager full-table SQL sweep", "late": "selective incremental dependency closure"},
    {"id": "E05", "campaign": "camp_storage", "name": "Lifeboat continuity capsule", "impl": "priority-tiered session checkpoint with protected obligations", "sup": "12 KiB resume payload preserves all unresolved tasks", "ref": "untagged transient scratchpad overflowed byte cap", "hyp": "tiered pruning preserves core rules during handoff", "corr": "separated persona profile from ephemeral trace buffers", "spec": "obligation item ob-09 pinned across session fork", "early": "raw linear conversation transcript dump", "late": "structured schema-validated resume package"},

    # Campaign B: Neural Inference & Lexical (E06..E11 train, E12..E13 heldout_entity within same campaign)
    {"id": "E06", "campaign": "camp_inference", "name": "FastBoundaryEngine GLiNER runner", "impl": "CUDA EP FP16 encoder paired with FP32 span head", "sup": "achieved 680 ms latency across 394 Shortrun windows", "ref": "batch size 16 triggers CUDA Graph capture slowdown", "hyp": "capping CUDA Graph capture at 8 rows eliminates stalls", "corr": "switched I/O binding to explicit device-resident tensors", "spec": "token window stride-64 UTF-8 byte boundary decoder", "early": "CPU FP32 synchronous baseline", "late": "hybrid FP16/FP32 batched GPU daemon"},
    {"id": "E07", "campaign": "camp_inference", "name": "Dragonfly structural recognizer", "impl": "compiled NFA grammar scanner over normalized token coordinates", "sup": "deterministic zero-hallucination witness spans in 24 us", "ref": "four-token cap blocked long compound biomedical entities", "hyp": "unbounded state table removes the token length ceiling", "corr": "patched multi-byte UTF-8 diacritic offset drift", "spec": "state transition table miss on Greek sigma rune", "early": "fixed four-token prefix trie", "late": "profile-v3 Unicode-preserving structural scanner"},
    {"id": "E08", "campaign": "camp_inference", "name": "Aho literal matcher", "impl": "contiguous double-byte automaton scanned over byte slices", "sup": "linear single-pass matching at 11.5 microseconds per KiB", "ref": "insensitive case fold corrupted non-ASCII proper nouns", "hyp": "separate exact byte lane from normalized fold lane", "corr": "re-bound match offsets strictly to original immutable bytes", "spec": "pattern ID 412 overlapping span ambiguity filter", "early": "naive regex alternator", "late": "zero-copy compiled byte-automaton"},
    {"id": "E09", "campaign": "camp_inference", "name": "ContextWeaver budget packer", "impl": "rank-preserving per-source interval selector with header anchor", "sup": "lifted delivered hit rate from 83.2% to 95.3%", "ref": "greedy skip promoted weak filler above truncated rank-2 blocks", "hyp": "fair per-block capping recovers rank-2 and rank-3 gold passages", "corr": "replaced greedy skip with hard stop and symmetric trimming", "spec": "4096-token budget ceiling on LongMemEval session #19", "early": "whole-session dump packer", "late": "focused interval query-aligned weaver"},
    {"id": "E10", "campaign": "camp_inference", "name": "Jina v5 Nano embedding pipe", "impl": "quantized q4f16 ONNX session served over named pipe", "sup": "mean-pooled 768-d vectors hit 0.9894 Hit@10", "ref": "FP16 softmax underflow distorted padding-masked long queries", "hyp": "pad-free token grouping restores numerical stability", "corr": "explicit Query and Document instruction prefixes applied", "spec": "layer-11 attention mask mismatch on seq len 513", "early": "naive padded dynamic batcher", "late": "token-budgeted GPU batch scheduler"},
    {"id": "E11", "campaign": "camp_inference", "name": "Phoenix Semantic RRF fusor", "impl": "k=60 reciprocal rank aggregator across lexical and numerical hits", "sup": "combined Recall@10 reached 0.9894 above every single organ", "ref": "raw score averaging collapsed when embedding similarity scaled lower", "hyp": "rank-space reciprocal fusion eliminates uncalibrated score bias", "corr": "fixed source-revision key normalization before rank deduplication", "spec": "tie-break deterministic sort on candidate key hash", "early": "linear weight sum over raw floats", "late": "reciprocal-rank confluence combiner"},

    # Held-out Entities within known Campaigns A/B (E12..E17 -> eval_entity)
    {"id": "E12", "campaign": "camp_storage", "name": "Bonsai incremental snapshot tree", "impl": "copy-on-write B+tree indexed by monotonically pinned revision ID", "sup": "zero stale reads under concurrent 32-thread stress", "ref": "orphaned leaf pages leaked 40 MiB after aborted rollback", "hyp": "refcount sweep on txn drop reclaims aborted pages", "corr": "moved free-list persistence inside atomic transaction commit", "spec": "leaf page 0x18B0 dangling pointer on crash abort", "early": "global lock B-tree store", "late": "MVCC snapshot-isolated revision tree"},
    {"id": "E13", "campaign": "camp_storage", "name": "Delta-Sync cold tier archiver", "impl": "content-chunked Zstd archive verified by per-block BLAKE3", "sup": "verified byte-for-byte restore across 10 GB archive", "ref": "dictionary training overmixed text and binary compressed poorly", "hyp": "separate text and binary dictionary training improves ratio", "corr": "added trailing CRC check per 64 KiB stream frame", "spec": "frame 209 decompression truncated at EOF marker", "early": "uncompressed raw tar mirror", "late": "checksummed frame-seekable Zstd store"},
    {"id": "E14", "campaign": "camp_inference", "name": "NLI Cross-Encoder adjudicator", "impl": "3-class entailment classifier scoring premise against candidate span", "sup": "cut false contradiction edges by 62% on dev audit", "ref": "slow per-pair inference blew the 500 ms interactive latency cap", "hyp": "shortlisting top-12 candidates keeps NLI latency under 180 ms", "corr": "clamped neutral threshold at 0.55 for disputed pairs", "spec": "pair #8431 swapped premise/hypothesis token truncation", "early": "exhaustive all-pairs NLI sweep", "late": "calibrated shortlist adjudication gate"},
    {"id": "E15", "campaign": "camp_inference", "name": "TemporalIndex relative resolver", "impl": "deterministic calendar anchor parser resolving day and ordinal bounds", "sup": "exact accuracy on 127 temporal-reasoning probes", "ref": "ambiguous month-only strings forced silent epoch start", "hyp": "preserving unknown lower/upper intervals prevents false precision", "corr": "bound relative deltas to explicit reference timestamp", "spec": "leap-day calculation error on 2024-02-29 window", "early": "regex year extractor", "late": "multi-axis interval temporal index"},
    {"id": "E16", "campaign": "camp_storage", "name": "Custody Grant signature gate", "impl": "Ed25519 capability token verifier with WebAuthn challenge binding", "sup": "blocked unauthorized elevation in all security tests", "ref": "cached permission bitmask stayed valid after member revocation", "hyp": "pre-candidate membership check blocks revoked readers instantly", "corr": "moved authorization filter prior to index shortlist construction", "spec": "token jti-9918 expired mid-session at t=179600", "early": "static capability config file", "late": "live SQLite revocation-checked gate"},
    {"id": "E17", "campaign": "camp_inference", "name": "Levenshtein bounded fuzzy scanner", "impl": "edit-distance-1 bit-parallel NFA over canonical dictionary", "sup": "4.9 microsecond selective recruitment on OCR typos", "ref": "unselective radius-2 triggered explosion on short 3-letter words", "hyp": "gating fuzzy radius-2 on length>=7 suppresses noise hits", "corr": "excluded high-frequency stopwords from edit automaton", "spec": "query 'cat' matched 48 unrelated 3-letter acronyms", "early": "unbounded global Levenshtein scan", "late": "length-gated selective fuzzy recognizer"},

    # Completely Held-out Campaigns C/D (E18..E23 -> eval_campaign)
    {"id": "E18", "campaign": "camp_cryogenics", "name": "Liquid-Helium superconducting quench guard", "impl": "dual-bridge differential voltage sensor polling coil taps at 10 kHz", "sup": "triggered heater dump in 1.4 ms saving magnet winding", "ref": "inductive switching spikes caused false quench trips during ramp", "hyp": "median filter over 5 samples suppresses transient EMI", "corr": "recalibrated bridge threshold from 50 mV to 120 mV", "spec": "coil B4 tap lead resistance spike at 4.2 Kelvin", "early": "single-threshold analog comparator", "late": "digital deglitched differential protection relay"},
    {"id": "E19", "campaign": "camp_cryogenics", "name": "Dilution refrigerator mixing chamber", "impl": "He-3/He-4 counterflow heat exchanger holding 12 mK baseline", "sup": "sustained 11.8 mK continuous cooling under 40 uW load", "ref": "nitrogen cold trap blockage starved circulation flow", "hyp": "dual parallel cold traps allow online thermal regeneration", "corr": "sealed brass swagelok leak causing 0.3 mbar backpressure", "spec": "impedance capillary clog after 72-hour cooldown", "early": "single-shot pumped He-3 pot", "late": "closed-cycle dry dilution cryostat"},
    {"id": "E20", "campaign": "camp_cryogenics", "name": "Cryogenic sapphire resonator", "impl": "whispering-gallery dielectric cavity locked at 35 K turnover point", "sup": "reached Allan deviation 1.2e-15 over 10 seconds", "ref": "vibrational modes from pulse-tube cooler spoiled phase lock", "hyp": "gimbals plus flexible copper braids isolate mechanical jitter", "corr": "re-shimmed microwave coupling loop for critical Q match", "spec": "TM110 mode frequency drift +0.4 Hz at 36.2 K", "early": "room-temperature quartz oscillator", "late": "vibration-isolated cryogenic oscillator"},
    {"id": "E21", "campaign": "camp_optics", "name": "Adaptive-optics Shack-Hartmann sensor", "impl": "lenslet array feeding 1 kHz deformable piezo actuator mirror", "sup": "improved telescope Strehl ratio from 0.18 to 0.76", "ref": "low photon flux caused centroiding singularity under clouds", "hyp": "weighted Pyramid wavefront sensing gains 2 magnitudes sensitivity", "corr": "re-indexed lenslet calibration frame after thermal contraction", "spec": "actuator #44 saturated at +15 micron stroke limit", "early": "tip-tilt fast steering mirror only", "late": "high-order closed-loop pupil-plane AO"},
    {"id": "E22", "campaign": "camp_optics", "name": "Optical frequency comb stabilizer", "impl": "f-2f self-referencing interferometer phase-locking carrier offset", "sup": "maintained sub-millihertz comb tooth linewidth across 8 hours", "ref": "supercontinuum fiber degradation halved octave span power", "hyp": "tapered photonic crystal fiber lowers pump threshold", "corr": "inserted piezo cavity length actuator to catch acoustic drift", "spec": "f0 beat note signal dropped below -25 dBm SNR", "early": "free-running Ti:Sapphire mode-locked laser", "late": "cesium-referenced fiber optical clock comb"},
    {"id": "E23", "campaign": "camp_optics", "name": "Femtosecond LIDAR rangefinder", "impl": "dual-comb asynchronous optical sampling over 5 km path", "sup": "resolved 8-micron surface step profile from 2 km range", "ref": "atmospheric turbulence broadened multi-shot carrier phase", "hyp": "real-time common-mode reference path cancels air jitter", "corr": "normalized return amplitude before phase unwrapping", "spec": "ambiguity folding error across 1.5 meter corner cube", "early": "single-pulse time-of-flight diode radar", "late": "phase-coherent dual-comb ranging interferometer"},
]

ROLES = [
    ("root_concept", "Concept/Mechanism"),
    ("impl", "Implementation"),
    ("sup", "SupportingEvidence"),
    ("ref", "OpposingDefeater"),
    ("hyp", "Hypothesis"),
    ("corr", "Correction"),
    ("spec", "SpecificInstance"),
    ("early", "EarlierState"),
    ("late", "LaterState"),
]

# Three distinct surface templates (templates 0, 1 for training/entity/campaign; template 2 strictly held out!)
ITEM_TEMPLATES = {
    0: {
        "root_concept": "{name}: primary computational concept and architectural role.",
        "impl": "Implementation of {name}: realized concretely via {impl}.",
        "sup": "Supporting evidence for {name}: empirical measurements confirm {sup}.",
        "ref": "Opposing defeater against {name}: negative tests show {ref}.",
        "hyp": "Explanatory hypothesis for {name}: proposed mechanism states that {hyp}.",
        "corr": "Explicit correction applied to {name}: resolved defect by {corr}.",
        "spec": "Specific concrete instance of {name}: observed detail involving {spec}.",
        "early": "Earlier historical state of {name}: superseded baseline was {early}.",
        "late": "Later successor state of {name}: evolved current design is {late}.",
    },
    1: {
        "root_concept": "Subject overview: {name} as a distinct mechanism in the system.",
        "impl": "How {name} is constructed: engineered using {impl}.",
        "sup": "Positive verification record on {name}: benchmark verified {sup}.",
        "ref": "Contradiction or failure report for {name}: failure analysis exposed {ref}.",
        "hyp": "Testable design hypothesis about {name}: conjectured that {hyp}.",
        "corr": "Revision fix modifying {name}: updated specification {corr}.",
        "spec": "Fine-grained case study inside {name}: localized trace showed {spec}.",
        "early": "Initial legacy predecessor of {name}: first version operated as {early}.",
        "late": "Current modern revision of {name}: upgraded successor operates as {late}.",
    },
    2: {
        "root_concept": "Canonical architecture entry describing {name} in isolation.",
        "impl": "Operational machinery underlying {name}: built directly around {impl}.",
        "sup": "Corroborating observation validating {name}: sustained runs recorded {sup}.",
        "ref": "Disconfirming counter-evidence refuting {name}: observed breakdown via {ref}.",
        "hyp": "Scientific conjecture targeting {name}: posited intervention that {hyp}.",
        "corr": "Post-mortem remediation patch to {name}: engineering correction {corr}.",
        "spec": "Granular byte- or signal-level specimen of {name}: {spec}.",
        "early": "Historical superseded ancestor of {name}: obsolete stage was {early}.",
        "late": "Latest active generation of {name}: matured architecture became {late}.",
    },
}

QUERY_TEMPLATES = {
    "impl": "Find the concrete implementation or runtime engineering realization for: {name}",
    "sup": "Locate positive supporting evidence or passing verification results for: {name}",
    "ref": "Identify contradicting evidence, negative results, or failures against: {name}",
    "hyp": "Retrieve the explanatory design hypothesis or proposed intervention for: {name}",
    "corr": "Find the explicit correction or remediation patch applied to: {name}",
    "spec": "Locate a narrow specific low-level instance or specimen belonging to: {name}",
    "early": "Recover the superseded earlier historical predecessor of: {name}",
    "late": "Find the latest evolved successor generation of: {name}",
}


def main() -> None:
    items = []
    queries = []
    for ei, ent in enumerate(ENTITIES):
        if ei < 12:
            ent_split = "train_dev"
        elif ei < 18:
            ent_split = "eval_entity"
        else:
            ent_split = "eval_campaign"

        # Generate items for templates 0 and 1 (and template 2 for train_dev -> eval_template!)
        for tpl_id in (0, 1, 2):
            if tpl_id == 2 and ent_split != "train_dev":
                continue
            item_split = "eval_template" if tpl_id == 2 else ent_split
            tpl = ITEM_TEMPLATES[tpl_id]
            for role, _label in ROLES:
                text = tpl[role].format(**ent)
                items.append({
                    "item_id": f"{ent['id']}_t{tpl_id}_{role}",
                    "split": item_split,
                    "campaign": ent["campaign"],
                    "template_id": f"t{tpl_id}",
                    "entity_id": ent["id"],
                    "relation": role,
                    "role": role,
                    "group_id": f"{ent['id']}_t{tpl_id}",
                    "text": text,
                })

        # Same-entity hard retrieval probes
        for role, q_tpl in QUERY_TEMPLATES.items():
            queries.append({
                "item_id": f"q_{ent['id']}_{role}",
                "split": ent_split,
                "campaign": ent["campaign"],
                "template_id": "q0",
                "entity_id": ent["id"],
                "relation": role,
                "role": role,
                "group_id": ent["id"],
                "text": q_tpl.format(name=ent["name"]),
            })

    payload = {
        "schema": "orbital.observatory-corpus/v1",
        "items": items,
        "queries": queries,
    }
    OUT.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"Wrote {len(items)} items and {len(queries)} queries to {OUT}")


if __name__ == "__main__":
    main()
