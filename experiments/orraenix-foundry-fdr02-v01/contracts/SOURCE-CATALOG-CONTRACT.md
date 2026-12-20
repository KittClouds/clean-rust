# FDR-02 Frozen Source Catalog Contract (`foundry-contract`)

**Campaign:** `orraenix-foundry-fdr02-v01`
**Authority:** `proposed` (`Qualification: HOLD`)
**Scope:** Native Rust crate contracts for `foundry-contract` (`crates/foundry-contract/src/*.rs`)

---

## 1. Separated Identity Model

Seven distinct identities prevent cross-worktree, cross-checkout, and byte-deduplication aliasing:

| Identity | Format / Derivation | Invariant |
|---|---|---|
| `RepositoryId` | `repo:<blake3_prefix16(kind, canonical_anchor)>` | Shared across linked/branched worktrees of one repo; standalone roots use canonical path |
| `WorktreeId` | `wt:<blake3_prefix16(repository_id, volume_identity, normalized_path)>` | Isolated per checkout AND storage volume serial (`GetVolumeInformationW`); copy folders get distinct `WorktreeId` |
| `RevisionId` | `rev:<blake3_prefix24(worktree_id, head_commit, index_digest, working_tree_digest, generation_id)>` | Immutable observed source state combining Git state and working tree state |
| `FileId` | `u64` monotonic per-worktree file lineage ID | Preserved across content edits and detected `Rename`/`Move` operations within a worktree |
| `ContentId` | `{ blake3: [u8; 32], sha256: [u8; 32], byte_len: u64 }` | Content-addressed immutable payload key deduplicated physically across all repositories and worktrees |
| `SpanId` | `span:<blake3_prefix24(content_blake3, byte_start..byte_end)>` | Exact byte-range coordinate within immutable bytes (UTF-8 boundary validated) |
| `GenerationId` | `u64` strictly monotonic published catalog pointer | Coherent snapshot boundary incremented atomically inside SQLite WAL commit |

---

## 2. Primary Read & Governance API (`SourceCatalog` Trait)

```rust
pub trait SourceCatalog: Send + Sync {
    fn resolve_revision(&self, request: RevisionRequest) -> Result<RevisionHandle, SourceError>;
    fn list_files(&self, request: FileQuery) -> Result<FilePage, SourceError>;
    fn read_span(&self, request: SpanRequest) -> Result<SourceReceipt, SourceError>;
    fn changes_since(&self, request: ChangeRequest) -> Result<ChangePage, SourceError>;
}
```

### Key Behavioral Guarantees

1. **Permission Re-check on Live DB:** `ActorContext` (`PrincipalTier::{Owner, LocalEngineeringAgent, LabAgent, AutomatedRetriever, Guest}`) is verified against `access_scopes` live on **every** `list_files`, `read_span`, and `changes_since` call (order: worktree -> repository -> source_root -> `"*"`). Historical generation pins never bypass live revocation (`SourceError::AccessRevoked`).
2. **Scoped Access Enforcement:** `MetadataOnly` permits `resolve_revision` and `list_files` while rejecting `read_span` (`SourceError::AccessDenied`). `ReadSource` permits current generation only; historical generations require `ReadHistorical` or `Owner`.
3. **Byte-Exact Provenance Receipt:** Every `read_span` returns `SourceReceipt` carrying `repository`, `worktree`, `revision`, `generation`, `content_id`, `span_id`, resolved byte/line bounds, `text`, `integrity_verified: true`, and `completeness: Exact`.
4. **Offline Worktree Honesty:** Missing/unplugged worktree markers or offline flags never drop prior catalog bindings and report `ReceiptCompleteness::UnavailableOffline`.
5. **Deterministic Span Boundary Rule:** `read_span` enforces valid UTF-8 `char_boundary` start/end offsets and returns `SourceError::InvalidRequest` on split multi-byte UTF-8 sequences.

---

## 3. Downstream Incremental Event Stream (`FoundryEvent`)

Coalesced, generation-committed events written atomically to `downstream_events` with durable per-consumer cursor tracking in `consumer_watermarks`:

- `SourceAdded { generation, worktree, file_id, path, content_id }`
- `ContentChanged { generation, worktree, file_id, path, previous_content, new_content }`
- `SourceMoved { generation, worktree, file_id, from_path, to_path, content_id }`
- `SourceDeleted { generation, worktree, file_id, path }`
- `WorktreeChanged { generation, worktree, branch, head_commit }`
- `RevisionPublished { generation, repository, worktree, revision, changed_bindings }`
- `AccessRevoked { generation, principal_id, scope_id }`
- `GenerationRetired { generation, retired_before }`

---

## 4. Exclusion & Secret Boundaries (`ExclusionPolicy`)

Evaluated **before** file open or content ingestion:
- **Directories:** `.git`, `target`, `node_modules`, `__pycache__`, `.venv`, `venv`, `dist`, `build`, `tmp`, `.tmp`, `.cache`, `foundry-fdr02-target`, `artifacts`, `secrets`.
- **Extensions:** `.exe`, `.dll`, `.pdb`, `.lib`, `.so`, `.dylib`, `.a`, `.rlib`, `.rmeta`, `.obj`, `.o`, `.bin`, `.dat`, `.db`, `.sqlite`, `.sqlite3`, `.wal`, `.shm`, `.onnx`, `.gguf`, `.safetensors`, `.pt`, `.pth`, `.key`, `.pem`, `.p12`, `.pfx`, `.dpapi`, `.token`, `.zip`, `.tar`, `.gz`, `.7z`, `.png`, `.jpg`, `.jpeg`, `.webp`, `.pdf`.
- **Sensitive filenames/substrings:** `.env`, `secret`, `token`, `credential`, `private_key`, `owner-hello`, `worker.token`, `antigravity.token`, `custody.token`, `local-owner.json`.
- **Max file size default:** `2 MiB` (`2,097,152` bytes).
