# II-02C · Precision Economy

**Directive:** `MEMORY-ASCENT-II-02C-V01`  
**Candidate:** `II-02C-DEV-V04`  
**Disposition:** `II_02C_PRECISION_ECONOMY_ESTABLISHED__READY_FOR_NATIVE_VECTOR_ORGAN`  
**Scope:** bounded synthetic development evidence; no production integration

## Finding

The existing TurboQuant kernels and SQLite integration support a useful, workload-conditional precision policy. Exact refinement is valuable when the approximate shortlist contains the required items; it cannot repair acquisition omissions. Q4 needed a depth-32 shortlist to recover all 1,280 exact top-10 positions in this fixture. Q2 reached 1,265/1,280 at depth 64 and 1,279/1,280 at depth 128. These are four synthetic geometries with 32 queries each, not semantic retrieval or independent qualification.

Compressed-only persistence is viable for approximate candidate search: eight SQLite-backed Q2/Q4 indexes replayed 512/512 file-backed query traces after reopen and backup restore, with their exact vector payloads absent. That mode does not support exact refinement, complete exact scans, or recovery of the original vectors. The exact-page digest is provenance, not recoverable numerical information.

The optional per-vector integrity directory passed 7/7 controls and reduced logical exact-vector bytes hashed by about 66x (3,321,987,072 to 50,331,648 bytes over 256 query cases). Median-of-case-median reranking latency improved about 1.58x, not 66x. It verifies acquired rows only; untouched corruption remains outside the selective operation's guarantee and requires a full audit to detect.

## Work-package dispositions

| Area | Result | Interpretation |
|---|---|---|
| C0 integrity directory | PASS, 7/7 controls | Useful optional selective-verification path; keep whole-payload verification for full integrity claims. |
| C1 precision frontier | Measured | Q4 had lower score error and stronger direct top-10 delivery on these fixtures; Q2 uses less persistent space. |
| C2 refinement | Measured | Refinement improved top-10 membership without regressions in the tested comparisons; shortlist omissions remained unrecoverable. |
| C3 compressed retention | PASS | SQLite-only compressed operation persisted and replayed without exact backing. |
| C4 policy synthesis | Complete for bounded development scope | Recommend explicit capability contracts and workload-conditional policies; no automatic policy controller. |

## Recommended policy envelope

- Use exact scan where populations are small and exact ranking is required; this investigation did not establish a universal crossover threshold.
- Consider Q2 compressed-only when compact retention dominates and its observed approximate delivery is acceptable. Here its raw top-10 set contained 857/1,280 exact positions (66.95%).
- Consider Q4 compressed-only for stronger numerical acquisition when approximate delivery is permitted. Here raw top-10 contained 1,136/1,280 positions (88.75%); raw complete top-10 sets occurred for 30/128 queries.
- For exact top-10 output on these fixtures, Q4 at shortlist depth 32 attained 128/128 complete sets. Q2 attained 113/128 at depth 64 and 127/128 at depth 128. These are diagnostic observations, not recommended universal settings.
- Retain exact backing when exact refinement, complete exact scan, or original-vector recovery is a required capability. Activate it only when the selected operation needs it.
- Consider the integrity directory when exact-backed selective refinement is common enough to justify roughly 131 KB of added per-generation directory data and added implementation complexity. Keep the full audit path.

## Integrity and scope

The SQLite database remained authoritative. No existing II-02A/II-02B exact payload was deleted. All newly created vector and database fixtures are synthetic and isolated. The experiment reused the existing TurboQuant implementation and numerical semantics; it added no quantizer, model runtime, production data, external service, or second authoritative store.

The selective-read contract is narrower than a whole-payload audit: directory activation validates the directory and its binding; each selected numerical range is checked against its per-row digest in a bounded SQLite read snapshot. It makes no statement about untouched rows. The directory's provenance binding does not itself prove currentness; current and explicitly historical access are checked separately.

The process memory readings are whole-process Windows working-set and private-byte samples, not isolated allocator measurements. SQLite logical bytes are not physical disk-I/O measurements. Search, refinement, activation, and lifecycle figures are descriptive observations from one frozen executable and small synthetic populations; no broad timing threshold was imposed.

## Reproducibility

Workspace: `experiments/memory-ascent-ii-02c-precision-economy-20261204`  
Frozen measured executable: `artifacts/ii-02c-dev-v04/ii-02c.exe`  
Executable SHA-256: `a681f9bf1fd1c5fabcec3e87d5ceccbc95edb2f7bdbfd1cf9d5fdd0311354dda`  
Run receipt: `runs/ii-02c-dev-v04/II-02C-RUN-RECEIPT.json`  
Run receipt SHA-256: `476e0bddcd205ca41a10d5a9537c7940ff06eecd5217ebdcc920f31ffc65215f`

Build used one Cargo job and `G:\memory-ascent-ii-02b-target`. The complete test suite, formatting check, and scoped release Clippy passed; see `II-02C-VERIFICATION-RECEIPT.json`. The immutable run outputs and synthetic databases remain under `runs/ii-02c-dev-v04`.

## Residuals and stop boundary

Evidence is limited to the opened II-02A deterministic development fixtures. No independent fresh-source qualification, semantic retrieval test, hardware-independent benchmark, selective-corruption detection of untouched rows, or production workload economics were established. R0/R2/R3 lifecycle byte counts are explicit payload accounting and reuse prior P1/P2 evidence where stated; they are not all newly measured end-to-end activation runs.

The result is ready for scientific review of the Native Vector Organ policy. It does not authorize or start II-02D, production ingestion, external MCP deployment, model inference, destructive history compaction, or promotion of an automatic policy controller.
