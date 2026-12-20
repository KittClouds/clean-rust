# CV-02 Observatory Output Addendum V01

Status: append-only correction; does not rewrite the frozen `CV-02-OBSERVATORY-PROTOCOL-V01.md` or earlier run outputs.

During output validation, the first diagnostic executable version was found to serialize the four full-stream layers and channel census but omit the computed `access_regimes` array. The underlying subset measurements ran, but their results were discarded at serialization. Therefore the initial files `cv0-scale.json` through `cv3-longprose.json` are preserved as **partial diagnostic attempts** and are not evidence for the short/long, sparse/dense, 4/5-bit, repeated-active, or rotating-set access comparisons.

The source correction adds `access_regimes` to the serialized output and advances the diagnostic output schema to `genesis.convergence.cost-observatory/v2`. A new source/executable identity will be recorded. The affected eight workload-arm diagnostic invocations will be rerun to distinct `*-r02.json` paths. No clean timing result has been inspected; no principal timing protocol or candidate has been selected from these partial diagnostic files.

The already serialized full-stream layer outputs remain retained as development evidence but will only be used if their source identity and checksums match the corrected runs; otherwise the corrected runs are authoritative for cross-arm observatory comparisons.
