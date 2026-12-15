# First Breath Resource Atlas (II-02D, v01)

This atlas maps the components, executables, stores, scratch space and receipts of the First Breath component, with their measured sizes and where they live. Hashes are in `FIRST-BREATH-RELEASE-MANIFEST.json`.

## 1. Components

| Component | Location | Role | Depends on |
| --- | --- | --- | --- |
| Native numerical organ | `workspace/crates/memory-ascent-vector` | Build, publish, activate, acquire, resolve, inspect, release; wire frames; admission and identities | `memory-ascent-bc1-02`, `phoenix-memory-embeddings` (shared, unmodified), `phoenix-turboquant-owned` |
| TurboQuant engine (inherited) | `workspace/crates/phoenix-turboquant-owned` | PHXTQ001 writer and verified reader, search and exact rerank kernels | None beyond its own crates. `src/` byte-identical to the vendor copy. |
| First-breath integration | `workspace/crates/memory-ascent-first-breath` | Exercise, standalone consumer, evidence consumer, inherited probe, scale probe, line gateway, MCP server, resource sampler | Organ, BC1-02, GENESIS lexical, `memory-ascent-graph` |
| Inherited graph and lexical layers | `workspace/crates/memory-ascent-graph`, `genesis-*` | Lexical search, structural walk, provider | Read-only use |

Protected and untouched: `experiments/memory-ascent-bc1-02-20261204`, `experiments/memory-ascent-bc1-03-20261204` (the inherited gateway), the II-02A/B/C directories, and the phoenix-native shared crates.

## 2. Executables

Release build, `--jobs 1`, `CARGO_TARGET_DIR` on the scratch drive. Hashes are in the release manifest.

| Executable | Size (bytes) | Role |
| --- | --- | --- |
| `first-breath-exercise.exe` | 3,501,056 | Three-organ exercise, writes the cross-organ receipt |
| `first-breath-consumer.exe` | 2,858,496 | Standalone consumer, writes the behaviour receipt; exit 0 only if every behaviour passed |
| `first-breath-inherited.exe` | 2,858,496 | Inherited population probe; exit 0 only if every configuration passed |
| `first-breath-scale.exe` | 2,851,840 | Synthetic scale probe |
| `first-breath-gateway.exe` | 2,691,072 | Line gateway (NDJSON over stdio) |
| `first-breath-mcp.exe` | 2,805,248 | MCP stdio server with six vector tools |

Executable location: `D:\memory-ascent-ii-02d-target\release\`.

## 3. Stores

Each store is one SQLite file holding the BC1-02 records and the organ's generation records. Sizes are the on-disk sizes of the final runs.

| Store | Population | Size (bytes) | Notes |
| --- | --- | --- | --- |
| `inherited-final-02/compressed-b2.sqlite` | Inherited 4,096 × 768, 64 sources | 3,428,352 | Compressed-only, 2 bits |
| `inherited-final-02/compressed-b4.sqlite` | Inherited 4,096 × 768, 64 sources | 4,214,784 | Compressed-only, 4 bits |
| `inherited-final-02/exact-b2.sqlite` | Inherited 4,096 × 768, 64 sources | 16,416,768 | Exact-backed, 2 bits |
| `inherited-final-02/exact-b4.sqlite` | Inherited 4,096 × 768, 64 sources | 17,207,296 | Exact-backed, 4 bits |
| `final-02/scale-compressed-b2-q*/memory-ascent.sqlite` | Synthetic 4,096 × 768 | 3,436,544 | Three query counts, same size |
| `final-02/scale-compressed-b4-q*/memory-ascent.sqlite` | Synthetic 4,096 × 768 | 4,222,976 | Three query counts, same size |
| `final-02/scale-exact-b4-q*/memory-ascent.sqlite` | Synthetic 4,096 × 768 | 17,211,392 | Three query counts, same size |
| `exercise/memory-ascent.sqlite` | Cross-organ fixture, 12 topics, 60 sources | 364,544 | Three organs over one store |
| `consumer/consumer.sqlite` | Standalone consumer, 4 sources | 114,688 | |
| `consumer/consumer-backup.sqlite` | Backup of the consumer store | 114,688 | Restoration source |

The compressed stores are larger than the logical activation estimate (see the envelope, section 2) because SQLite pages, records and the passport are stored alongside the representation.

Store location: `D:\memory-ascent-ii-02d-scratch\final-02\` and `D:\memory-ascent-ii-02d-scratch\inherited-final-02\`. These are scratch stores. The receipts are the durable record; the stores can be rebuilt from the binaries.

## 4. Process residency (sampled)

Process-wide working set and private bytes, sampled at each phase of the inherited probe. Figures are for `exact-backed 4-bit`, the largest configuration, with other configurations within a few MiB of these values.

| Phase | Working set (MiB) | Private bytes (MiB) |
| --- | --- | --- |
| Dormant (harness only) | 35.6 | 29.5 |
| Sources written | 35.7 | 29.6 |
| Built and published | 68.6 | 65.1 |
| Activated | 86.0 | 83.1 |
| Approximate acquisitions done | 87.2 | 83.3 |
| Refined acquisitions done | 87.6 | 83.5 |
| Released | 69.8 | 66.2 |

Release reduces the working set and the private bytes, but neither returns to the dormant level. The organ claims no reduction of operating-system working set on release (§29).

Samples are process-wide. They include the harness, its brute-force reference and its scratch buffers.

## 5. Scratch and build space

| Item | Size | Location |
| --- | --- | --- |
| `final-02` scratch (exercise, consumer, scale stores) | 72 MB | `D:\memory-ascent-ii-02d-scratch\final-02` |
| `inherited-final-02` scratch | Four stores, about 41 MB | `D:\memory-ascent-ii-02d-scratch\inherited-final-02` |
| Cargo target directory | Grows with each build | `D:\memory-ascent-ii-02d-target` |

The workspace drive has limited free space, and the target directory is kept off it. No artifact is written into a protected workspace.

## 6. Receipts

Durable evidence, in `receipts/`:

| Folder | Contents |
| --- | --- |
| `d0-inheritance/` | Baseline logs, the inherited debug stack characterization |
| `build-logs/` | Every build, test, clippy, format and lock log, including failed runs, and the verification summaries |
| `final-02/` | Authoritative receipts from the final binaries: cross-organ exercise, standalone consumer, inherited probe, scale probes |
| `final/` | Earlier receipts from before the MCP surface and the inherited probe. Kept, not overwritten. |
| `exercise/`, `consumer/`, `scale/` | Pre-final receipts. Kept. |

## 7. Limits of this atlas

* Sizes are on-disk file sizes at the end of each run, not peak sizes.
* Working-set figures are process-wide, not per-organ.
* Store sizes depend on SQLite page layout and will vary with the SQLite version.
