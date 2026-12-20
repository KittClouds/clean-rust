# Dependency manifest · v01

Direct dependencies are locked in `Cargo.lock` and compiled with Rust 1.96.0 / Cargo 1.96.0. No dependency performs semantic encoding or training.

| Dependency | Use and admission reason |
|---|---|
| `phoenix-turboquant` (local path, unmodified) | Inherited TQ4 reader and approximate candidate search; its source is hash-pinned by the campaign source manifest. This remains an experimental comparator, not authority. |
| `memmap2` | Read-only mapping of the frozen f32 vector source; the mapping owns its file handle. |
| `memchr` | SIMD-optimized newline scanning over mapped JSONL inputs. |
| `simdutf8` | SIMD UTF-8 validation before JSON decoding. |
| `bytemuck` | Checked cast of aligned little-endian f32 byte slabs after shape/length validation. |
| `hashbrown` | Dense identity-to-row index for graph and vector joins. |
| `serde`, `serde_json` | Typed source manifests, frozen task contract and receipts. |
| `sha2` | Runtime verification that frozen task definitions still bind the same object, relationship and query-manifest bytes. |
| `criterion` (dev) | Exact f64 scan microbenchmark; its timings are host/workload-specific. |

The campaign uses safe Rust except the minimal read-only mmap call. It does not enable native CPU flags for the whole binary. The inherited TQ4 comparator chooses an available runtime kernel through its own API. Rayon is present only through the pinned TQ4 dependency and is not used by the campaign's exact scan. There is no custom allocator, custom cryptography, zero-copy archived-object format or parallel candidate selector: the admitted corpus is small, and no measurements justify those mechanisms. `Cargo.lock` pins transitive crates; dependency licenses/source remain in the local Cargo cache and cited checkout.

The TQ4 path dependency is under the existing repository at `rust-native/phoenix-spikes/phoenix-turboquant`; no source file there was modified. Its shared format contract crate is `phoenix-native/crates/phoenix-memory-embeddings`. Per-file source hashes and package versions are in `source/WBII-PE-D01-SOURCE-AND-INHERITANCE-MANIFEST-V01.json`.

The independent Python binary32 lane oracle uses `numpy==2.5.3`, pinned in `requirements-research.txt`; standard-library Python implements the remaining controls. The independent parity receipt records `measurement.numpy_version` so a replay can compare the runtime version. Rust crates are pinned by `Cargo.lock`.
