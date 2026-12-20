# CONFLUENCE-NATIVE-CONTRACT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-01 · The Contract`  
**Crate Surface:** `genesis-types` 0.1.0 + `genesis-core` 0.1.0 (Confluence Physical Edition)  
**Date:** `2026-12-06`

---

## 1. Design Principles

1. Preserve all verified RF0102 and RF03/RF04 public entry points (`NativeIndex::build`, `open_compiled`, `open_compiled_bytes`, `write_compiled`, `write_compiled_v2`, `open_compiled_v2`, `open_compiled_v2_bytes`, `search`, `resolve_source_slice`, `capabilities`, `workspace`) so inherited golden and lifecycle contracts keep compiling and passing.
2. Evolve cleanly around five primary verbs: **Build**, **Activate**, **Acquire**, **Resolve**, **Describe**.
3. Keep `genesis-core` free of SQLite, ONNX, WGPU, and transport/MCP dependencies.
4. Expose physical choices through a closed, static `PhysicalProfileId` registry (`P0_VELOCITY`, `P1_SLIPSTREAM_W256`, `P1_SLIPSTREAM_W2048`, `P1_SLIPSTREAM_W16384`, plus conditional `P2_FEATHERWEIGHT` pending CF-03 qualification). No Cartesian all-combinations matrix and no per-posting dynamic trait dispatch.

---

## 2. Primary Types & Closed Profile Registry

```rust
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, Serialize, Deserialize)]
pub enum PhysicalProfileId {
    /// Mandatory default: Scrooge C0 compacted raw postings + raw impacts + dense workspace.
    P0Velocity,
    /// Optional opt-in: compacted raw dense representation + Slipstream windowed workspace (W=256).
    P1SlipstreamW256,
    /// Optional opt-in: compacted raw dense representation + Slipstream windowed workspace (W=2048).
    P1SlipstreamW2048,
    /// Optional opt-in: compacted raw dense representation + Slipstream windowed workspace (W=16384).
    P1SlipstreamW16384,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum PhysicalFormat {
    GnrfV1,
    GnrfV2,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PhysicalBuildOptions {
    pub profile: PhysicalProfileId,
    pub compact_exact_capacities: bool, // true by default for P0/P1
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PhysicalOpenOptions {
    pub profile: PhysicalProfileId,
    pub compact_exact_capacities: bool,
    pub format: PhysicalFormat,
    pub limits: CompiledAdmissionLimits,
}
```

### Static Profile Matrix Guarantees
- All supported logical configurations remain closed:
  - `genesis.w1h.idx-p1.gen/v1`
  - `genesis.w1h.idx-p1.gen-acq-v01/v1`
  - `genesis.w1h.idx-p1.gen-acq-v01-1/v1`
  - `genesis.w1h.idx-p1.gen-acq-v02/v1`
  - `genesis.w1h.idx-p1.gen-acq-v02-meta/v1`
- Unsupported window widths (e.g., `0`, non-qualified widths), V3 entropy channels on IDX-P1, `P1_SLIPSTREAM` with `candidate_limit > window_docs`, and mismatched generation/configuration/artifact digests fail closed with typed errors (`GenesisError`).

---

## 3. Five Primary Operations

### 3.1 Build
- `NativeIndex::build_with_options(spec: GenerationSpec, revisions: Vec<SourceRevisionInput>, opts: PhysicalBuildOptions) -> Result<Self, GenesisError>`
  - Computes canonical `SourceIdentity` table (sorted by `doc_id`, strict duplicate rejection, BLAKE3 digest + exact UTF-8 byte length per source).
  - Builds immutable `GenEngine` kernel, then applies Scrooge C0 exact-capacity compaction (`compact_exact_capacities`) when `opts.compact_exact_capacities == true`.
  - Records logical `generation_sha256` independent of physical format or capacity compaction.
- `NativeIndex::encode_compiled_v1_bytes(&self) -> Result<Vec<u8>, GenesisError>` (in-memory GNRF v1 encoding for host DB storage without temporary disk dependency) and `NativeIndex::write_compiled(&self, path)`.
- `NativeIndex::encode_compiled_v2_bytes(&self, max_artifact_bytes: u64) -> Result<(Vec<u8>, CompiledArtifactIdentity), GenesisError>` and `NativeIndex::write_compiled_v2(&self, path, max_artifact_bytes)`.

### 3.2 Activate
- `NativeIndex::open_compiled_with_options(bytes: &[u8], expected_generation_id: &str, expected_configuration_id: &str, expected_generation_sha256: [u8; 32], expected_artifact_sha256: [u8; 32], opts: PhysicalOpenOptions) -> Result<Self, GenesisError>`
  - Checks `bytes.len() <= opts.limits.max_artifact_bytes` **before** hashing or decoding.
  - Verifies whole-artifact `Sha256::digest(bytes) == expected_artifact_sha256`.
  - Validates GNRF v1 (156-byte header + SHA-256 + BLAKE3 section digests) or GNRF v2 (40B header + 2×72B directory + SHA-256 sections + `DecodeBudget` allocation accounting + metadata/state record count cross-check).
  - Reconstructs runtime structures directly from persisted state (zero source-builder invocations; verified via `source_index_build_count()`), applies `compact_exact_capacities` if requested, and binds requested `PhysicalProfileId`.

### 3.3 Acquire
- `NativeIndex::workspace_for(&self, profile: Option<PhysicalProfileId>) -> Result<NativeWorkspace, GenesisError>` (uses index default profile when `None`, or constructs a qualified windowed `NativeWorkspace` for `P1_SLIPSTREAM_W*`; refuses incompatible profile requests cleanly).
- `NativeIndex::search(&self, workspace: &mut NativeWorkspace, query: &CompiledQuery, budget: SearchBudget) -> Result<NativeSearchResult<'_>, GenesisError>`
  - Preserves exact IEEE-754 `score_bits: u64`, native ordering, candidate/menu/pack semantics, and `CoverageObservability`.
- `NativeIndex::search_authorized(&self, workspace: &mut NativeWorkspace, query: &CompiledQuery, budget: SearchBudget, gate: &dyn SourcePermissionGate) -> Result<AuthorizedSearchResult<'_>, GenesisError>`
  - Evaluates `SourcePermissionGate::may_read` **prior to releasing candidate hits**, tracks `unauthorized_excluded_count` explicitly (without shifting top-k silently under false completeness), and leaves zero unauthorized document IDs or score bits in returned hits.

### 3.4 Resolve
- `NativeIndex::resolve_source_slice(&self, binding: SourceBinding, requested: SourceByteSpan, permission: &dyn SourcePermissionGate, provider: &dyn SourceRevisionProvider) -> Result<Vec<u8>, SourceResolutionError>`
  - Verifies generation binding (`doc_id`, `revision_id`, `content_blake3`, full-doc span `[0, source_bytes)`).
  - Validates requested range `[start_byte, end_byte)` and checks permission **before** calling `provider.read_revision`.
  - Recomputes `blake3(&bytes)` and checks exact length, verifies UTF-8 codepoint boundaries on `start_byte..end_byte`, checks permission **a second time**, and returns only `bytes[start_byte..end_byte]`.

### 3.5 Describe
- `NativeIndex::describe(&self) -> OrganDescriptor` and `NativeIndex::capabilities(&self) -> Capabilities<'_>`
  - Reports logical `GenerationIdentity`, `PhysicalProfileId`, `activated_compiled_format_version`, `supported_compiled_format_versions`, `document_count`, `total_postings`, `retained_heap_anatomy()` (length & capacity bytes per component), `window_capacity`, and host resolution capability flags.
