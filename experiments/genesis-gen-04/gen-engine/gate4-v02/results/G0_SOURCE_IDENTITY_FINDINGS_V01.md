# G0 source identity: findings (item 5, owner-confirmed)

**Status.** Preserved, isolated, not promoted. No scored execution. Parity used exposed developmental material only (GEN-00, GEN-04 and S01 golden digests, and the R23 exposed population). The original `gate4/` folder was not opened.

**Receipts.** `G0_SOURCE_IDENTITY_RECEIPT_V01.json` (file-by-file accounting), `G0_CANONICAL_RESTORATION_RECEIPT_V01.json` (restoration actions), `g0_isolation/preserved_post_g0_state/PRESERVED_STATE_MANIFEST.json` (dated copies), `G0_INSTR_R23_IDENTITY_REPRO_V01.json` and `G0T2_ARM_CONFIG_DIFF_INSTR_R1.json` (instrumented-tree outputs).

## 1. Which source is the R23 engine

The R23 engine is the **GEN-V3 entropy flight 04** source set as registered in the Library and in `GEN_V3_ENTROPY_ARTIFACT_INDEX_V01.json`. Three independent lines of evidence:

- The pre-accessor `direct_runtime.rs` and `pipeline.rs` are byte-identical to the entropy-registered artifacts (`51138eb2…`, `0e5ffdeb…`). The other engine sources registered in that flight (`entropy_math.rs`, `v3_math.rs`, `lib.rs`, `gen_acq_v01_bench.rs`, `tests/entropy_gates.rs`) match exactly, as do the unchanged references `engine.rs` and `pack_eval.rs`.
- The instrumented build of that source, with only additive G0 code, reproduces the registered R23 raw run for all nine profiles: every menu, delivery, candidate tier, touched set, refusal and V3 inventory and selection field, 0 mismatches. Latency is excluded because it varies by host.
- E3b ADD-MEAN, one of the R23 profiles, is the entropy flight 04 arm (the registered entropy report lists it).

The GEN-ACQ v02 package registration (`98585d67…` for `direct_runtime.rs`, `3a67e79f…` for `pipeline.rs`) describes an **earlier** engine state that predates the V3 and entropy arms. It is not the R23 engine for those two files. No Library record was changed. Its description should be read with that in mind.

## 2. Three-way comparison for `direct_runtime.rs` and `pipeline.rs`

| State | `direct_runtime.rs` | `pipeline.rs` |
|---|---|---|
| Registered R23 engine (entropy flight 04) | `51138eb2…` (158,708 B) | `0e5ffdeb…` (26,948 B) |
| Pre-accessor snapshot | `51138eb2…` identical | `0e5ffdeb…` identical |
| Post-accessor (G0) | `e5a3a979…` (161,877 B) | `f33f947c…` (27,246 B) |
| GEN-ACQ v02 registration, for reference | `98585d67…` (104,071 B) | `3a67e79f…` (22,677 B) |

The post-accessor difference from the pre-accessor snapshot is additive only: the accessor and its struct in `direct_runtime.rs`, the wrapper in `pipeline.rs`, and one import line. The full patch is `G0_ENGINE_ACCESSOR_PATCH_R23.diff`.

## 3. `acq_v01.rs` and the other engine files

- The post-G0 `acq_v01.rs` (`dc07cf93…`) is the GEN-ACQ v02 registered file (`1d5430ca…`, 27,718 B) plus the two G0 Tier-2 blocks. Removing those two blocks and restoring CRLF line endings reproduces the registered digest exactly. An earlier reconstruction attempt failed only because of line-ending handling in my script.
- All 25 canonical source, test, example and Cargo files now have a registered reference: 19 in the local indexes and 6 in Library records. The six are `bench.rs`, `open_library_benchmark.rs`, `stage0_diag.rs`, `semantic_guard.rs` and `Cargo.lock` (ARMORFORGE flight 00), and `gate4_v02_run.rs` (R23 scored-evaluation record).

## 4. Isolation and what changed

- **Canonical engine (`gen-engine/`)** now matches its registered bytes for `direct_runtime.rs` (entropy flight 04), `pipeline.rs` (entropy flight 04) and `acq_v01.rs` (GEN-ACQ v02). It has no accessor, no Tier-2 arms and no G0 bins. The two G0 bins were removed from canonical. Their dated copies are preserved, and the instrumented tree holds working copies.
- **Instrumented tree (`gen-engine-g0-instr/`)** is canonical plus seven differences, and nothing else. Two are modified: `direct_runtime.rs` and `pipeline.rs` carry the accessor, and `lib.rs` gains one module line. Five are new: the arms module `g0_t2_arms.rs`, the admission diagnostic, the arm config-diff bin, and the R23 identity-repro runner. The repro runner writes to a new output file and refuses to overwrite. In the diagnostic copy, the output path was redirected for the same reason. It has its own target directory.
- **No registered artifact was overwritten.** The Library records for the G0 diagnostic bin (`53d86bc4…`) and the arm receipt (`520153a9…`) remain valid. The bin's canonical path has moved to the instrumented tree, which is recorded here and not in a new Library record.
- **Not promoted.** The instrumented tree is not the canonical engine. Any future use of the accessor needs its own registration and decision.

## 5. Behavioural parity

| Check | Canonical | Instrumented |
|---|---|---|
| Golden outputs, pre-V3 (7,120 digests) | 0 mismatches | 0 mismatches |
| Unit tests (lib) | 31 passed | 31 passed |
| `acq_v01_gates` | 11 passed | 11 passed |
| `entropy_gates` | 5 passed | 5 passed |
| `historical_parity` | 1 passed | 1 passed |
| `v3_math_gates` | 6 passed | 6 passed |
| R23 identity reproduction, nine profiles | not run separately | 0 mismatches, every field except latency |
| Admission ledger identity, GEN and GEN-ACQ v02 | n/a | 0 mismatches, with and without ledger |
| Arm config-diff receipt | n/a | byte-identical to canonical receipt |

The canonical R23 reproduction was not run separately. The instrumented build differs from canonical only by the additive accessor and the arms module, so the reproduction covers both. A byte-identity check of the R23 raw file is not possible, because latency is recorded in it.

## 6. Incidents disclosed

- A restoration script stopped after restoring `direct_runtime.rs` and `pipeline.rs`, before its receipt was written. The state was verified against the expected digests, and the receipt was corrected to say so.
- A mis-pathed write created a stray folder under `experiments/genesis-gen-04/gate4-v02/`. It held only my reconstructed file. I checked its contents before removing it.

## 7. Not verified, and open items

- Compiled-binary hashes for the registered Gate-2 harness were not re-verified.
- Latency is host-dependent and was not compared.
- The GEN-ACQ v02 package description still reads as if its `direct_runtime.rs` and `pipeline.rs` were the R23 engine. A labelled note would clear that up. It was not written, since no registered record was to be changed without your say-so.
- Owner decision needed for any future accessor use: register the instrumented tree as its own engineering artifact, or keep it local.
