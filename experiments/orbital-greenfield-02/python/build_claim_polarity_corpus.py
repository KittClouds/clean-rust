"""ORBITAL II Stream B (B3-B5): Construct Claim-Conditioned Multi-Witness Polarity Corpus."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
DATA.mkdir(parents=True, exist_ok=True)


# Each scenario defines an entity/mechanism, two contrasting claims (C1, C2) where witness W supports
# C1 and opposes C2 (or vice versa), independent witnesses/references, plus irrelevant/insufficient controls.
SCENARIOS = [
    # --- TRAIN (8 scenarios -> 16 paired evaluations) ---
    ("train", "negated_claim", "S01", "lockfree_ring_buffer",
     "Lock-free ring buffer maintains bounded latency under burst traffic.",
     "Lock-free ring buffer suffers unbounded latency tail spikes under burst traffic.",
     "Benchmark traces show p99 enqueue latency stays below 4 microseconds under 8x burst load.",
     "Burst microbenchmarks recorded p99 spikes exceeding 420 microseconds due to cache-line bouncing.",
     "Standard mutex queue baseline was evaluated on the same host clock."),
    ("train", "competing_hypothesis", "S02", "l1_normalization_hypothesis",
     "Pure L1 normalization suffices to stabilize cross-batch cosine retrieval rankings.",
     "L1 normalization discards phase geometry needed to stabilize cross-batch retrieval rankings.",
     "Held-out rank correlation reached 0.994 with pure L1 length scaling across five random batch sizes.",
     "Across varied batch shapes, L1 scaling dropped rank correlation from 0.98 to 0.71 while unit-sphere scaling preserved it.",
     "Batch token counts were sampled uniformly between 32 and 512 tokens."),
    ("train", "conditional_evidence", "S03", "mmap_page_cache",
     "Memory-mapped index pages sustain zero-copy cold reads within a 64 MiB working set.",
     "Memory-mapped index pages incur major page-fault stalls exceeding the 64 MiB working set.",
     "Resident RSS remained at 48 MiB with zero major faults during the 5,040-vector sequential scan.",
     "Profiling captured 312 major faults pushing resident footprint above 94 MiB on cold read.",
     "File descriptor alignment used standard 4 KiB OS virtual page granularity."),
    ("train", "mixed_outcome", "S04", "fused_int8_gemm",
     "Fused INT8 GEMM improves Gemma inference throughput relative to FP16 cublas.",
     "Fused INT8 GEMM degrades Jina embedding cosine fidelity below acceptance threshold.",
     "End-to-end throughput increased by 18.4% on Gemma batches without dropping retrieval Recall@10.",
     "Jina cosine agreement fell to 0.892 against FP32 reference, failing the 0.99 parity gate.",
     "Matrix tile dimensions were fixed to 128x64x32 on Ada Tensor Cores."),
    ("train", "scope_dependent", "S05", "rank16_local_orbit",
     "Rank-16 Local Orbit preserves entity identity when calibration templates match evaluation phrasing.",
     "Rank-16 Local Orbit fails under zero-shot syntax shifts absent calibration phrasing diversity.",
     "Cross-entity 108-way Hit@1 reached 96.88% with t0/t1 calibration matching t0/t1 evaluation entities.",
     "Holding out syntactic template t2 reduced exact Hit@1 from 96.88% to 2.08% as displacement energy vanished.",
     "Orthonormal basis V_k was extracted via SVD of training difference pairs."),
    ("train", "negated_claim", "S06", "cuda_graph_batching",
     "CUDA Graph capture reduces single-query dispatch overhead below 25 microseconds.",
     "CUDA Graph capture does not improve throughput for dynamic batches larger than 16 rows.",
     "Captured graphs trimmed single-row kernel launch overhead from 92 us down to 14 us on stream zero.",
     "Batch sizes above 16 rows underperformed uncaptured dynamic cuBLAS GEMM by 17% due to padding waste.",
     "Warmup iterations excluded initial host memory allocation timing."),
    ("train", "competing_hypothesis", "S07", "fst_determinization",
     "Weighted FST determinization preserves exact score weights across all ambiguous paths.",
     "Weighted FST determinization explodes state count exponentially on cyclic synonym rules.",
     "Verified semiring weight pushing matched reference scores within 1e-6 on every benchmark path.",
     "Cyclic synonym closures expanded compiled state tables from 4,200 to 1.8 million states before OOM.",
     "Input lexicon graphs were serialized using little-endian 32-bit offsets."),
    ("train", "conditional_evidence", "S08", "turboquant_hadamard",
     "Randomized Hadamard rotation equalizes coordinate variances prior to 4-bit Lloyd-Max quantization.",
     "Unrotated coordinate quantization concentrates catastrophic quantization error in outlier channels.",
     "After two Hadamard rounds, coordinate kurtosis dropped from 41.3 to 3.08 enabling 4-bit table lookup.",
     "Removing Hadamard rotation increased L2 reconstruction distortion by 3.7x on heavy-tailed dims.",
     "The rotation seed splits permutations using 64-bit SplitMix state."),

    # --- CAL (4 independent scenarios -> 8 paired evaluations for threshold/sign calibration ONLY) ---
    ("cal", "negated_claim", "S09", "arena_bump_alloc",
     "Bump-pointer arena allocation eliminates per-span heap fragmentation during graph ingestion.",
     "Bump-pointer arena allocation prevents reclaiming intermediate scratch buffers mid-parse.",
     "Full parse used a single 2 MiB contiguous slab with zero malloc contention across worker threads.",
     "Peak memory grew monotonically because temporary parser vectors could not be freed prior to commit.",
     "Arena chunks aligned allocations to 64-byte cache lines."),
    ("cal", "competing_hypothesis", "S10", "dual_window_ner",
     "Overlapping 256-token NER windows recover cross-boundary multi-word entity mentions.",
     "Stride-128 NER window overlap doubles encoder compute relative to non-overlapping slicing.",
     "Boundary reconciliation rescued 14 split entity spans dropped by disjoint chunking.",
     "GPU wall time rose from 1.05 s to 2.18 s purely from duplicated middle-token passes.",
     "Tokenizer offsets preserved exact byte start and end coordinates."),
    ("cal", "mixed_outcome", "S11", "fp16_boundary_head",
     "Running GLiNER encoder in FP16 cuts activation memory nearly in half without boundary loss.",
     "Casting the boundary extraction linear head to FP16 induces span logit underflow.",
     "DeBERTa FP16 encoder activations reduced VRAM from 1.48 GiB to 0.79 GiB at matched span F1.",
     "FP16 logits clipped tail entity probabilities, causing 9 missed rare-type mentions unless head stayed FP32.",
     "Mixed precision cast boundaries occur strictly at classifier input tensors."),
    ("cal", "scope_dependent", "S12", "sync_connection_graph",
     "Cyclic connection graphs detect injected sign corruption via spectral consistency drops.",
     "Acyclic spanning trees cannot detect edge sign corruption because every tree is gauge-trivial.",
     "Adding 3 redundant chord edges lowered consistency to 0.72 and cut clean phase error by 4x.",
     "Tree synchronization returned consistency 1.000 while retaining over 1.0 rad phase corruption.",
     "Hermitian eigensolver converged within 200 power iterations."),

    # --- EVAL (8 independent scenarios -> ALL 7 required claim-conditioned families!) ---
    ("eval", "negated_claim", "S13", "zero_copy_snapshot",
     "Snapshot publication preserves immutable byte identity across concurrent readers.",
     "Snapshot publication invalidates unpinned reader iterators during compaction swaps.",
     "Reader verification confirmed identical BLAKE3 content digests before and after concurrent writes.",
     "Unpinned reader handles observed torn slices when compaction reclaimed old generation segments.",
     "Generation headers store 32-byte little-endian Blake3 hashes."),
    ("eval", "competing_hypothesis", "S14", "pca_subspace_split",
     "Principal subspace partitioning tightens quantization error bounds along low-kurtosis axes.",
     "Out-of-subspace rotation `Jq` leaks residual uncertainty outside low-rank PCA projections.",
     "Keeping top-32 PCA coordinates in INT8 lowered certified disk slack by 2.4x for aligned queries.",
     "Canonical coordinate pairing rotated 45% of Jq norm into orthogonal noise, raising the split operator norm.",
     "Principal basis columns were orthonormalized via modified Gram-Schmidt."),
    ("eval", "conditional_evidence", "S15", "async_prefilter_queue",
     "Asynchronous prefiltering overlaps disk readahead with GPU batch assembly under low queue depth.",
     "Deepening prefetch queues beyond 8 batches triggers severe thrashing under strict RAM caps.",
     "Queue depth 4 masked NVMe page faults cleanly, raising pipeline occupancy from 61% to 93%.",
     "Setting queue depth to 16 exceeded the 256 MiB Job working-set limit and invoked page-out stalls.",
     "Worker threads pin completion ports to dedicated NUMA sockets."),
    ("eval", "mixed_outcome", "S16", "dynamic_chunk_splitter",
     "Sentence-aware chunking preserves causal claim coherence across paragraph breaks.",
     "Strict 128-token hard slicing tears multi-clause negations across adjacent chunk boundaries.",
     "Linguistic boundary rules kept antecedent clauses intact across 98.4% of annotated claims.",
     "Fixed-window splits broke conditional modifiers, flipping predicted polarity on 11% of slices.",
     "Splitter pass emits start byte offsets into the canonical document store."),
    ("eval", "scope_dependent", "S17", "hyperbolic_cone_height",
     "Graph-seeded cone traversal improves passage recall when AST and entity edges connect missing evidence.",
     "Unseeded vector-only apex selection fails 100% of cone height filters on disconnected corpora.",
     "Starting from Top-8 cosine seeds raised H0-SCALE Recall@10 by +10.4 percentage points via 1-hop links.",
     "Evaluating cones with empty graph neighbor lists assigned hop count 255 and rejected all 36 aperture survivors.",
     "Traversal height ceiling is bounded to five graph edges."),
    ("eval", "irrelevant_noise", "S18", "ssd_nvme_queue",
     "Direct NVMe block alignment avoids read-modify-write penalties on sequential index creation.",
     "Misaligned sector appends double NVMe write amplification on 4 KiB namespaces.",
     "Aligning file sections to 4,096 bytes eliminated partial-page write stalls during WAL writes.",
     "Unaligned header writes triggered read-modify-write amplification on every incremental flush.",
     "Power-loss capacitors flush DRAM controller cache lines to flash."),
    ("eval", "insufficient_evidence", "S19", "adaptive_temperature_scaling",
     "Post-hoc temperature scaling calibrates expected confidence on out-of-domain queries.",
     "Single-scalar temperature scaling fails to correct rank inversions across distinct domains.",
     "Validation ECE dropped from 0.14 to 0.03 after fitting one scalar temperature on held-out dev.",
     "Per-domain calibration reliability curves crossed sharply, proving one scalar temperature underfit domain shift.",
     "Logits were serialized in FP32 prior to softmax evaluation."),
    ("eval", "negated_claim", "S20", "merkle_audit_tree",
     "Merkle inclusion proofs detect single-byte silent corruption anywhere in persisted shards.",
     "Root-only hashing without intermediate leaf hashes cannot localize which shard corrupted.",
     "Hierarchical leaf verification pinpointed bit-flips within a single 64 KiB block in 0.2 ms.",
     "Flat whole-file SHA-256 verification required rescanning the entire 1.2 GiB archive on mismatch.",
     "Leaf nodes use domain-separated 64-byte Blake3 compression frames."),
]

# Also define claim-conditioned witness swap pairs + multi-reference witnesses (3 independent ref views per assertion)!
def main():
    items = []
    # Neutral/anchor references (3 independent perspectives per scenario for B4 ensemble + anchor rho sweep!)
    ref_templates = [
        ("ref_topic", "Conceptual baseline for {ent}: architectural mechanisms and boundary conditions."),
        ("ref_protocol", "Evaluation contract for {ent}: empirical metrics and admissibility criteria."),
        ("ref_context", "System context of {ent}: operational envelope and memory constraints."),
    ]
    # Add domain anchor items & claim pairs
    scenarios_meta = []
    for split, family, sid, ent, c_pos, c_neg, w_supports_pos, w_supports_neg, w_neutral in SCENARIOS:
        base_id = f"{sid}_{ent}"
        it_cpos = {"item_id": f"{sid}_c_pos", "scenario": sid, "split": split, "family": family, "entity": ent, "role": "claim_pos", "text": c_pos}
        it_cneg = {"item_id": f"{sid}_c_neg", "scenario": sid, "split": split, "family": family, "entity": ent, "role": "claim_neg", "text": c_neg}
        it_w1 = {"item_id": f"{sid}_w_p1", "scenario": sid, "split": split, "family": family, "entity": ent, "role": "witness_supports_pos", "text": w_supports_pos}
        it_w2 = {"item_id": f"{sid}_w_n1", "scenario": sid, "split": split, "family": family, "entity": ent, "role": "witness_supports_neg", "text": w_supports_neg}
        it_wn = {"item_id": f"{sid}_w_neutral", "scenario": sid, "split": split, "family": family, "entity": ent, "role": "witness_irrelevant", "text": w_neutral}
        refs = []
        for rname, rtpl in ref_templates:
            it_r = {"item_id": f"{sid}_{rname}", "scenario": sid, "split": split, "family": family, "entity": ent, "role": rname, "text": rtpl.format(ent=ent.replace("_", " "))}
            refs.append(it_r["item_id"])
            items.append(it_r)
        items.extend([it_cpos, it_cneg, it_w1, it_w2, it_wn])
        scenarios_meta.append({
            "scenario": sid,
            "split": split,
            "family": family,
            "entity": ent,
            "claim_pos_id": it_cpos["item_id"],
            "claim_neg_id": it_cneg["item_id"],
            "witness_pos_id": it_w1["item_id"],
            "witness_neg_id": it_w2["item_id"],
            "witness_irrel_id": it_wn["item_id"],
            "ref_ids": refs,
        })

    corpus = {
        "schema": "orbital.claim-polarity-corpus/v2",
        "scenarios": scenarios_meta,
        "items": items,
        "queries": [],
    }
    out = DATA / "claim_polarity_corpus.json"
    out.write_text(json.dumps(corpus, indent=2), encoding="utf-8")
    print(f"Built claim polarity corpus ({len(scenarios_meta)} scenarios, {len(items)} items) -> {out}")


if __name__ == "__main__":
    main()
