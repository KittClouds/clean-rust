# GENESIS REFINERY RF04/RF05 · POLISH evaluation freeze

Status: frozen before new candidate-versus-incumbent measurements. The protected Temper measurements remain historical evidence and are not re-run as a substitute for this study.

## Pinned operating reference

- Incumbent: copied Temper release `rf03-rf04-v01:8af29c76b2b59272efe431b425e07175231f5b3feba999e7cae6e78488f979ad`.
- Configuration: W1-H / IDX-P1, GNRF v1, raw exact posting impacts, current NativeIndex lifecycle.
- Scrooge source: exact-capacity change is treated as an independently attributable physical-allocation treatment; six listed changed-file hashes are verified. The inherited tree-count mismatch is open; no whole-tree identity is claimed.
- A1-P source: the 52-file Alchemist source manifest and each listed file are verified. A1-P is exact IEEE-754 impact-bit storage, developmental and P2-derived; it is not a persistent-format contract.

## Frozen workloads

1. **S01:** 150 synthetic NEON documents, corpus SHA-256 `91a005caf0b5b5643e9c9daac66cad9a9a02a02da9194646610629f2d451fd2f`; use Q01 from the pinned query file, SHA-256 `3f8e735e38b97667bae478a128ea06685f05788c8a0a2424a90410e5b82b03f4`. This is the small lifecycle and anatomy control.
2. **SCALE100K mixed:** seed 102, 100,000 documents, 64 tokens per document, burst `0.1`, identifier rate `0.05`; corpus binding `76e1c56f6b0accf7b278b257215d39409f86e8f72e02401dbdeadcc49f8f67ef`. Recreate only with the pinned diagnostic generator. If the regenerated binding differs, stop this comparison; do not relabel another population as the inherited fixture.
3. **LONGPROSE:** pinned synthetic section fixture SHA-256 `4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb` and its 36-query file SHA-256 `cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c`. Preserve the ordered 36-query schedule.

Input copies are under `reference/workloads`; raw source and query fixtures remain local and are not Library artifacts.

## Matched comparison rules

- Keep the copied GNRF v1 release untouched as C0. Do not modify its output expectations or release binaries.
- Run C0 versus exact-capacity Scrooge transfer as a separate C1 treatment. Do not combine it with an encoding treatment until each has independent results.
- Study A1-P only against a raw exact native P1 comparator. Keep persistent encoding and serving representation as separate conditions. Do not claim transfer if the native P1 adapter cannot preserve posting/impact association and exact score bits.
- For the SCALE100K A1-P transfer screen, retain the inherited A5 schedule unchanged: six paired release blocks, 160 fixed queries per block, telemetry off, alternating order, exact output and ranked-candidate fingerprints, and the unchanged general-purpose margins (paired median p50/p95 ratio at most 1.10; p99 at most 1.20). A failure remains a failed general-purpose screen; it may be described as memory-specialized only with the absolute latency and measured memory tradeoff shown.
- For all representations report absolute p50/p95/p99, throughput where measured, build, encode/write/sync, validation, activation, first/warm query, reader workspace, retained allocation, peak requested allocation, process commit/working set, mapped residency and artifact size separately. Preserve raw repetitions and cache conditions.
- No candidate is adopted as default by size alone. A memory-specialized candidate is reported as such; without a declared service latency SLO, do not claim operational suitability.

## Correctness and release gates

Exact result order, score bits, source bindings, posting/occurrence association, positional behavior, and generation/configuration identity must match C0. Run W1-H / IDX-P1 golden through each affected activation path. Preserve W1-E as inherited unless the change reaches that responsibility. A format change requires an independently implemented decoder and malformed/rehashed structural controls. Keep the incumbent usable if a treatment fails or is uneconomical.

## Resource containment

Owner-approved ceilings for this attempt: 16 GiB process-group commit, 32 GiB additional D: volume growth, 2 GiB combined receipts/measurements/log output, and 5,400 supervised execution seconds. Cargo uses one build job. The Windows Job Object hard-caps each launched Cargo process group; D: growth and output size are sampled during execution, with cumulative time enforced by the supervisor. Volume-wide disk growth is not exact per-file attribution.

## Exclusions

No production/Memory Ascent integration, protected corpus access, new retrieval math, P2 representation tournament, additional codec family, navigator treatment, semantic extraction, authority publication, or Phase II execution.
