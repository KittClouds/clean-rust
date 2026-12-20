# FDR-03 Frozen Structural Record & Extractor Contract

**Campaign:** `orraenix-foundry-fdr03-v01`
**Authority:** `proposed` (`Qualification: HOLD`)
**Predecessor Dependency:** Frozen FDR-02 (`../orraenix-foundry-fdr02-v01`)
**Native Crates:** `foundry-syntax`, `foundry-structure`

---

## 1. Compact `#[repr(C)]` Binary Storage Layout (`foundry-structure`)

All records sit in 16-byte aligned sections inside immutable `mmap` sidecar shards (`structure-shard-NNNNNN.bin`), indexed by sorted 32-byte `ContentId.blake3` + `parser_version`:

| Struct | `size_of` (bytes) | Alignment / Key Fields | Responsibility |
|---|---:|---|---|
| `PackFileHeader` | 160 | Magic `"FDR03STR"`, format version `1`, parser version, section counts & 64-bit offsets | File-level header verified on `MappedPack::open` |
| `PackedContentEntry` | 96 | `blake3: [u8; 32]`, `parser_version`, `byte_len`, slice offsets into symbols/refs/docs/rels/chunks/lines | Binary-searched `O(log N)` content entry |
| `StringSpan` | 8 | `offset: u32`, `len: u32` into contiguous UTF-8 byte arena | Identifier & context-header interning (`NONE_ID = u32::MAX`) |
| `SymbolRecord` | 28 | `name_id`, `parent_id`, `content_id`, `start_byte`, `end_byte`, `signature_end`, `kind: u16`, `flags: u16` | Symbol definitions (`1M` records = `26.70 MiB`) |
| `ReferenceRecord` | 28 | `name_id`, `qualifier_id`, `enclosing_symbol_id`, `content_id`, `start_byte`, `end_byte`, `kind: u8`, `resolution: u8` | Syntax-observed calls, method calls, imports, traits, macros |
| `DocSpanRecord` | 16 | `symbol_id`, `content_id`, `start_byte`, `end_byte` | Exact byte coordinates of Rust `///`/`/**` docs & Python docstrings |
| `RelationCandidateRecord` | 20 | `src_symbol_id`, `target_name_id`, `qualifier_id`, `content_id`, `kind: u16`, `resolution: u8` | Downstream Pharos graph candidate edges |
| `ChunkRecord` | 32 | `symbol_id`, `content_id`, `context_header_id`, `start_byte`, `end_byte`, `line_start`, `line_end`, `kind`, `flags` | AST-boundary chunks with container/signature headers for First Breath |

---

## 2. Explicit Resolution Levels (`ResolutionLevel`)

`foundry-syntax` and `foundry-structure` enforce strict epistemic honesty between syntax observation and compiler/runtime certainty:

| Variant | Code | Emitted by FDR-03? | Semantics |
|---|---:|:---:|---|
| `SyntaxObserved` | 1 | Yes | Directly present in syntax (scoped/direct calls, imports, decorators, trait names, macro calls) |
| `StructurallyResolved` | 2 | Yes | Resolved via enclosing lexical AST hierarchy (`Contains`, `HasField`, `HasVariant`) |
| `Candidate` | 3 | Yes | Ambiguous/dynamic target candidate (`obj.method(...)`, `self.field(...)` without type inference) |
| `CompilerResolved` | 4 | **No** | Reserved strictly for compiler-backed analysis (e.g., future selective `rust-analyzer` / Pyright) |
| `RuntimeObserved` | 5 | **No** | Reserved strictly for execution traces |
| `Unresolved` | 6 | Yes | Insufficient lexical target information |

---

## 3. Parser Versioning & Incremental Execution Contract

1. **Reuse Key:** `(ContentId.blake3, ParserConfig.version, LanguageId)`. Any bump to `ParserConfig.version` automatically bypasses older shards/delta entries (`contains_compatible == false`) and triggers clean re-extraction.
2. **Three Acquisition Paths:**
   - **Cache hit:** Zero Tree-sitter invocation (`100%` duplicate reuse).
   - **Changed active file with cached `Tree` in bounded `SyntaxTreeCache`:** Applies `SourceEdit` (`tree.edit(...)`) -> incremental `parser.parse(new_bytes, Some(&old_tree))` -> single-file SQLite/overlay delta update (`StructureStore::upsert_delta`).
   - **Unseen changed file:** Fresh single-file or Rayon parallel parse -> immediate extraction + `Tree` drop (never retained outside bounded active-edit cache).
3. **Span Guarantee:** Every emitted byte interval `[start_byte, end_byte]` satisfies `0 <= start_byte <= end_byte <= bytes.len()` and valid UTF-8 character boundaries (verified interoperable with frozen FDR-02 `SourceCatalog::read_span`).
