# Output-Parity and Resource Contract V02 · RG01 native census

Status: **FROZEN AS PREPARATION. NOT EXECUTED.** No pass has been run.

## 1. Native binding (verified against parent source, gen-engine-scale-w1)

| Element | Binding | Source |
|---|---|---|
| Build | `GenEngine::build_v3(passages, true, V3Config::v3_ab())` | `src/pipeline.rs` (`build_v3`); `src/bin/rob03a_run.rs` |
| Arm | V3-AB, continuous admission, gamma 0.25 | `src/v3_math.rs` (`v3_ab`, `arm`) |
| Acquisition | `AcqV01Config::gen_acq_v02()`: VisibleOnly OOV, Tier-2 backfill, STEM_DEFAULT, COMPOUND_V02 | `src/v3_math.rs:107`; `src/acq_v01.rs` |
| Structural depth | 24 | `src/v3_math.rs` (`v3_ab` depth argument) |
| Pool | `CandidatePoolPolicy::ExactLimit(150)` | `src/bin/rob03a_run.rs` plan |
| Menu depth | 24 | plan |
| Delivery | items 24, bytes 32,768, tokens `Some(1500)` | `DeliveryBudget` in plan |
| Raw query tokens | refusal above 32 raw tokens (`QueryTooLarge`) is the engine's own boundary; no parameter exists to set it | `direct_runtime.rs` / `engine.rs` (per ROB-03A contract §2) |
| Index | IDX-R0 / `NestedIdx`: `PosSel = NestedIdx` when no `idx_p*` feature | `src/pos_store.rs:692` |
| Features | `w1_active` only; no default features | `census-w1h32/Cargo.toml` |
| Tokenizer | `tokenize_qps_exact` semantics; packets verified token-by-token | `src/pack_eval.rs:153` |

**Not bound by any external truncation or substitute tokenization.** The token limit is the engine's own `DeliveryBudget.tokens`.

## 2. Passes

Each pass runs the 96 development formulations exactly once, on 12 root worlds (one workspace per world, listed order). No retries and no automatic reruns.

- **Pass A (uninstrumented):** stage observation off. Delivery identities recorded.
- **Pass B (deterministic repeat):** identical schedule to A.
- **Pass C (instrumented):** stage observation on (candidate tiers, touched coverage, admitted inventory, structural selection).

Total: 288 invocations. The runner asserts exactly 96 per pass and refuses any run above 288.

## 3. Output-parity contract

- Compared fields: `qid`, `refusal`, `menu`, `delivered`.
- A vs B: must be identical for all 96 queries.
- A vs C: must be identical for all 96 queries. Stage fields are compared only as recorded in C and are not part of the A-C identity check.
- Timing fields are excluded from parity.
- Any mismatch fails parity. It is recorded, not repaired, and not rerun.
- `census_run compare` produces the parity record.

## 4. Timers and resource measurement

- Monotonic wall time: `std::time::Instant`, per query for acquisition, observation and select/pack; per root for index build; total per pass.
- Counting allocator: a global allocator in the census binary tracking allocation calls, cumulative allocated bytes, live bytes and peak live bytes.
- The counting allocator is present in every pass. This is a **constant overhead**, disclosed here. Pass A and B do not read stage observations. Pass C does.
- **Overhead disclosure:** the allocator's own overhead cannot be measured separately in this build, because there is no non-counting build of the same binary. The A-versus-C wall-time difference includes stage observation and is not an allocator overhead measure. This is recorded as a limitation.
- Private and resident memory: **UNAVAILABLE** (no platform memory query in this build). Marked explicitly, not inferred.
- Posting visits, per-token identities and feature-gated counters: **UNAVAILABLE**. Not enabled in this build.
- Separate reporting of index construction, query execution, source reads and evaluator overhead. Source reads are excluded from pass timing by construction (packets are loaded before timing starts).

## 5. Build and identity

- Release builds, offline, `--locked`. Toolchain rustc/cargo 1.96.0, matching the RG01 rebuild.
- The census crate's `Cargo.lock` is seeded from the parent lock. Its only change is the census root and the pruning of parent-only dev dependencies. Hashes are in the readiness receipt.
- The parent is not modified. Its source manifest (42 files) is verified before and after the census build.
