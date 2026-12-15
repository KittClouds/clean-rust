# First-light CPU smoke v06

**Run:** `chimera-first-light-cpu-v06`  
**Status:** `SMOKE_COMPLETE`  
**Data:** one hand-authored synthetic document; no benchmark labels  
**Qualification:** HOLD

The pinned GLiNER2 JointIE path extracted five entity occurrences and proposed two directed relation claims: `works_for(Alice, Acme)` raw score 0.78877 and `located_in(Acme, Paris)` raw score 0.51802. Both crossed the fixed developmental graph-inclusion cutoff 0.5. The resulting graph has four explicit/synthetic-inverse edges. These scores are not calibrated probabilities and do not certify either fact.

The public query “Which organization employs Alice?” produced a GLiNER query entity mention for Alice. G-reasoner returned five finite node scores, with Alice first (-3.79778) and the linked Acme second (-7.22083). The separate exact public type hint `organization` filters the raw ranking and places Acme first. The raw model order remains visible; the filter is a deterministic public-input rule. A separate GLiNER request classifier chose `entity_lookup` with 0.92525 confidence and is not used to change routing.

Two Acme spans in the document remain separate candidate identities. The pipeline reports that ambiguity rather than auto-merging them. One source-backed path runs Alice → Acme → Paris; it is a provenance path, not a proof.

## Economics observed

- Total process wall time: 22.94 s; classifier stage 6.77 s; Qwen load/embedding 3.43 s; G-reasoner load/forward 1.16 s; JointIE extraction 0.25 s.
- Peak process working set: 3,492,777,984 bytes (about 3.25 GiB).
- CPU: 2 PyTorch threads; about 23.80 user CPU seconds + 7.81 system CPU seconds.
- Device: CPU; CUDA was not used.
- Three pinned weight files total 1,625,737,893 bytes on disk; they were not all resident simultaneously.

Timings are from one warm local process and include checkpoint load for Qwen and G-reasoner. They are not throughput estimates. The total omits the separate full-file hash preflight performed before its run timer.

The v05 and v06 outputs match exactly for JointIE, request classification, graph, raw ranking, public type filtering and identity candidate groups. No embedding tensors were archived, so this compares downstream predictions and structured outputs rather than vector-byte equality.

## Important limits

This is an integration smoke, not relational accuracy or qualification. The input is synthetic and one item. The Qwen Transformers implementation lacks upstream vLLM parity; the portable PyG aggregator lacks fused RSPMM parity; the Rust graph projector and ONNX runner are not compiled. The Native GLiNER-vs-JointIE intersection is therefore unavailable. No real-document panel, training, GPU execution, or identity-resolution decision was made.

Full machine-readable outputs and artifact identities are in `result.json`, `result.jointie-stage.json`, and `EXECUTION-IDENTITY.json` in this directory.
