# Phoenix Native Graph Compiler and End-to-End Pipeline

## One-sentence distinction

**Producers decide which typed records and evidence candidates exist; the graph-generation layer validates and persists them; the scene compiler projects those verified records into renderer-facing nodes, edges and visual receipts.** The compiler is not the complete semantic extraction system.

## Production path

```mermaid
flowchart LR
  A[Workspace DocumentLease\nentry + revision + exact UTF-8 + BLAKE3] --> B[Native analysis host]
  B --> C[Phoenix analysis bridge\nstructural chunker + dynamic NER]
  B --> D[ModernBERT NLI\ncandidate adjudication]
  C --> E[Bound analysis + structural artifacts]
  D --> E
  E --> F[Contract and request binding checks]
  F --> G[Structural producer\nDocument / Chapter / Paragraph / Sentence / Chunk / Span]
  G --> H[Entity producer\nentities / mentions / evidence / identity candidates]
  H --> I[Story-semantic producer\nevents / episodes / typed candidates]
  I --> J[VerifiedGraphGenerationV2\npacked pages + hashes + mmap]
  J --> K[Scene compiler V2]
  K --> L[Compiler V3 visual contract + receipt]
  L --> M[Scene publisher\n.psa archive + .pspi index]
  M --> N[Resident scene / product index]
  N --> O[WGPU graph renderer]
```

The live production entry is `PhoenixKernel::run_active_document_pipeline` in `crates/phoenix-app-core/src/scene_rebuild.rs:79-105`. It takes the active document lease and registry state, runs the analysis worker if configured, creates/opens authority generations, calls `compile_graph_generation_v3`, rebinds verified anchors, publishes the scene, and persists an Atlas run receipt. A production rebuild does not use the test-fixture authority path.

### 1. Source and analysis contract

`NativeProducerRuntimeConfig` names the external producer executable, GLiNER model root, ModernBERT NLI root and candidate ceiling (`crates/phoenix-app-core/src/analysis.rs:54-124`). The application writes a request bound to native document ID, revision, source byte hash, analysis generation and source/target entity-registry revisions. The bridge returns analysis, structural and coordinator artifacts. The host opens those through `phoenix-analysis-contract`, checks the response against the active source binding, and only then publishes NLI state (`analysis.rs:403-482`). Worker/model failure aborts the analysis exchange before graph publication.

The contract separates proposed extractions, candidate-evidence records, NLI decisions and downstream acceptance. A mention or candidate edge is not automatically a canonical identity or accepted relation. Source text, revision, identity and generation hashes are carried through these records.

### 2. Graph authority generations

`scene_authority_v2::produce` first validates that analysis, structural substrate, coordinator, document lease and registry all refer to the same exact tuple. It then creates or reopens:

1. **Structural generation:** document/chapter/paragraph/sentence/chunk/span records and structural edges. The document producer checks source byte length/hash and reopens the immutable file to verify header identity and page counts (`phoenix-app-core/src/scene_authority_v2.rs:44-79`; `phoenix-document-producer/src/publish.rs`).
2. **Entity generation:** canonical registered entities, dynamic and user mentions, evidence, identity candidates, and source bindings. Its publisher verifies copied structural pages match the structural source pages (`phoenix-entity-producer/src/publish.rs`).
3. **Semantic generation:** deterministic story producer adds event/episode and contextual semantic candidate lanes, with evidence associations and a producer identity (`scene_authority_v2.rs:146-173`).

These immutable `.pgg2` generations live under `graph-authority-v2/structural` and `graph-authority-v2/generations`. Their `VerifiedGraphGenerationV2` reader memory-maps the file and validates header, aligned page directory, page bounds, record layout, page hashes and generation hash before exposing typed borrowed slices (`phoenix-graph-generation-v2/src/open.rs:29-116`, `validate.rs`). The structural compiler view intentionally has no source-text field and no chunk/paragraph-building API (`phoenix-scene-compiler/src/structural_source.rs:14-65`): the compiler cannot silently reconstruct segmentation.

### 3. Scene compilation and review

`compile_graph_generation_v2` opens the verified structural view, topology checks and a `ReviewAuthority` backed by the review catalog. It builds pre-sized node/edge collections from structural, entity, evidence, event and episode pages. Candidate and accepted semantic relationships are projected through distinct review states; the receipt separately counts accepted semantic edges and candidate-overlay edges (`phoenix-scene-compiler/src/compile_v2.rs:221-382`).

`compile_graph_generation_v3` calls that V2 compiler and wraps the result in `VisualContractDraftV3` plus the existing compile receipt (`compile_v3.rs:30-43`). V3 here means a visual-contract/receipt wrapper, not a new source graph or new extraction model.

The scene publisher serializes the renderer/archive pages to a `.psa` scene archive and creates a `.pspi` product index, opens both back, checks their bindings and hashes, then commits them through the publication store. This archive/index pair is distinct from `.pgg2` authority generations and from the Library research graph.

### 4. Current runtime evidence

The selected app log reports active Full scene generation 4, registry revision 2, 6,375 nodes, 8,554 edges, 86 entities, archive cohort hash `b997c7fb472f5efe25342e7589396af97f58b38f4fcf030838377ab34f4b469b`, and product-index hash `c03b51614a573a91059ed1071653e88d2333b57f1bf87333da223774c1ef40d7`. Renderer residency reports node capacity 8,192, edge capacity 16,384 and 1,966,080 GPU buffer bytes. This is a live process observation, not a performance benchmark or semantic accuracy result.

## What this architecture does well

- Preserves exact document/revision/model bindings across extraction, graph authority and scene build.
- Makes graph files immutable, hash-checked and mmap-readable.
- Carries structural chunk identities forward rather than recompiling boundaries in each consumer.
- Makes review state visible to compilation, separating accepted relations from candidate overlays.
- Keeps the renderer-facing archive/product index separate from source-backed graph authority.

## Audit boundaries

A valid generation hash proves byte integrity and binding consistency, not the truth of a model’s interpretation. NLI and semantic candidates remain fallible proposals; review status and evidence provenance still matter. The 6,375/8,554 runtime census says what was resident, not how many edges are semantically correct. I did not rebuild or test this path during the audit.
