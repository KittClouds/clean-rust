# Stage 0 · Local scratch retention clarification

This append-only note clarifies the retention wording in `OPEN-GENERATION-LOADER-COMPARISON-ADDENDUM-v01.md` and its receipt. “No corpus text or parsed payload was submitted” refers to the metadata-only Library registration and measurement outputs; it does **not** mean all local scratch data was removed.

## Local scratch still present

- Exact directory: `D:\phoenix-target-overgraph\kammi-gateway-stage0-profile-scratch\run-01`
- Inventory at closeout: 102 files, 1,370,879,701 bytes.
- It contains generated Library-index generations, including `corpus_snapshot.json`, `corpus_spans.phxsp`, QPS feeds, mapped embedding files, and WILD-02 artifacts.
- No contents from those files were copied into the report, registration payloads, or Library records. The profile outputs contain counters, timings, manifest identity, and paths.
- The temporary source instrumentation was restored to the saved source SHA-256; the example probe source was removed from the runtime crate.

The scratch directory remains because the earlier recursive cleanup attempt was rejected by the execution policy. No alternate deletion path was used. Treat the directory as locally retained derived corpus/index data until it is removed through an allowed cleanup action.

## Correct retention interpretation

- **Library registration:** metadata-only; the registered artifacts are identifiers, file paths, sizes, hashes, summaries, and provenance. No corpus or parsed payload was uploaded.
- **Local machine:** the 1.37 GB scratch generation remains. This clarification supersedes any broader reading of the prior “not retained” wording.
- **Production:** live gateway and production binaries were not modified.
