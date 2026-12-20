# Alex, Dynamic NER, and the Two Chunking Layers

## Alex: registry lexicon, not an open-world NER model

`phoenix-alex` builds a deterministic Aho–Corasick lexicon from registered entity labels and aliases. It normalizes surfaces, adds bounded type-specific short forms, and returns source-byte ranges plus one of: unique entity, ambiguous entity set, and surface source (label, alias, or derived). Scanning is leftmost-longest and whole-word. Proper-name-like types require capitalized surfaces, and explicit labels/aliases outrank derived forms (`crates/phoenix-alex/src/lib.rs:20-42, 92-209, 237-285`).

Alex’s rule is deliberately narrow: it recognizes registry-owned names and reports ambiguity; it does not create entity records, infer an unseen name’s canonical identity, or establish semantic truth. In the native graph authority stage, `registry_lexicon` feeds known registry-name mention recovery and quote speaker attribution. Only unique capitalized label/alias hits are promoted as registry-name inputs; derived hits and ambiguous hits are left for the other extraction path (`crates/phoenix-app-core/src/scene_authority_v2.rs:273-339`).

The Alex matcher is also used by the entity-highlight projection and continuity code. That makes it a shared deterministic binding utility, but not the learned language model.

## Dynamic NER: where it runs and what it returns

Phoenix’s Rust shell does not load GLiNER weights directly. It starts a resident `phoenix-analysis-bridge.exe` process with the configured NER and NLI model roots, keeps a control pipe, warms the models, and sends document-bound analysis requests (`crates/phoenix-app-core/src/analysis.rs:54-124, 237-384`). In this app, the staged bridge hash is `FCEB6D60528403E05CD3A0F9EC7E3EF65CD6138AC0A7772CE803F011A091C154`; the separately inspected bridge source checkout is clean at commit `b50d3c78e145d6e8b6cd1c4e848ea4f3bd3c4d8a`.

The bridge owns the NER engine and produces typed entity/mention records and candidate evidence. The engine is designed as known-surface, native-discovery, routing/model, adjudication/scoring, and mention-graph stages. However, the production `run_loaded` call shown in the bridge passes `lexicon: None`, `surface_hits: &[]`, and no label-bank context to `SurfaceNerInput` (`rust-native/phoenix/crates/phoenix-analysis-bridge/src/ner.rs:140-162`). Therefore Alex’s known-surface lane is not fused inside this particular model call. Alex participates later in Phoenix’s separate registry-aware graph construction.

The configured GLiNER 2.5 worker uses the pinned bundle contract: FP32 on CPU, threshold 0.5, flat overlap resolution, maximum 20 selected model windows, maximum schema size 14, and bounded worker batching. The GLiNER 2.5 worker runs in a separate process so it does not share the ModernBERT ONNX Runtime process/version. Model/window failure is fail-closed: the bridge refuses partial publication instead of silently substituting an older model or a deterministic result. This is a candidate-extraction and mention-linking pipeline, not a general relation extractor or truth authority.

## Two different chunkers; keep their units separate

### A. Structural document chunker — graph and downstream consumers

The bridge calls `phoenix_chunker_native::build_structural_substrate` once for the document. It derives paragraph and chapter spans, sentence ranges/quality, and base chunks, then writes these into the `PhoenixStructuralSubstrateV1` contract. The current default sliding-window configuration is 500 source-range units with 100 units of overlap. The implementation obtains sentence ranges and computes each `sentence_len` as `end - start`; these ranges are UTF-8 byte offsets, so these target/overlap units are bytes, not model tokens. Windows remain sentence-aligned; an individual long sentence can exceed the target. The base-chunk builder records chapter membership but does not force every base chunk to stop at a chapter boundary (`rust-native/phoenix/crates/phoenix-chunker/src/lib.rs:18-83`; `src/structural.rs:102-250`).

These are durable graph structure rows: start/end byte offsets, sentence/paragraph ranges, chapter index, token count and content hash. `phoenix-document-producer` copies them into the packed `.pgg2` Chunk page; it does not split them again.

### B. GLiNER long-context windows — model inference only

Separately, the GLiNER 2.5 model path subdivides selected long text windows into chapter-bounded 384-word windows with 64-word overlap. The worker maps each prediction’s local range back to whole-document offsets, merges duplicate predictions by label and source range using the higher score, and sorts outputs (`rust-native/phoenix-gliner25/src/chunk.rs:22-65`; `src/features/long.rs:14-52`). These are inference windows, not the structural chunk records stored in the graph. The policy string also pins `chunk=384;overlap=64` (`rust-native/phoenix-gliner25-contract/src/lib.rs:10-16`).

The bridge reports both chunker and NER stage timings, but they are nested inside analysis time and should not be added as though independent. Historical live qualification reported a 20-window cap, 384/64 model windows and a four-thread CPU setting; that document is a design/qualification record, while the current audit verified the configured bridge identity and active shell, not a new inference run.

## Binding path and interpretation limits

1. The worker emits candidate mentions with source byte ranges, type, confidence and accepted/candidate status.
2. Phoenix verifies those ranges against the leased document bytes and checks that the artifact binds to the active note ID, revision, content hash and registry revision.
3. Registry identities and merges are resolved; overlapping mention candidates are deterministically filtered; manual registry mentions can replace overlapping model anchors.
4. The entity producer binds candidates to canonical registered IDs or emits identity candidates for review. It preserves source/evidence edges and copies structural pages unchanged.
5. The scene compiler consumes the resulting typed pages and a review catalog. A source span hash or passing structural validation proves provenance/shape, not that the predicted entity interpretation is correct.

## Practical engineering notes

- Keep “Alex matched an existing name” separate from “GLiNER proposed a mention” in telemetry and review.
- Label chunk metrics with their units (`source_bytes` versus `model_words`) to prevent the two windowing policies from being conflated.
- Keep candidate mention state, canonical registry binding, and accepted graph topology as separate status fields.
- A future Alex/NER fusion comparison should use identical source bytes and registry revision, and score correct identity binding separately from mention-span recall.

No model call or training was performed for this audit.
