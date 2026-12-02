# `gen_engine` — GEN Engineering Flight 00

This crate is an isolated, non-production computational instrument. It preserves the
GEN-02 lexical/scoring core and GEN-03 `DirectDenseScratch` path in a standalone crate,
then exposes acquisition/scoring, menu selection, and evidence packing as typed stages.
It does not replace QPS, change any frozen contender, or establish a serving default.

## Frozen profiles

`QPS` is the exact incumbent profile. `POOLED`, `GEN`, `GEN+META`, and the two remaining
GEN-04 metadata brackets are explicit immutable profile constructors. The mechanism
catalog retains historical and unsuccessful operators; a mechanism is enabled only
when the selected frozen profile says so.

## Execution and observation

The execution surface uses reusable `DenseScratch` and caller-owned output buffers.
The observation surface writes scalar counters into a fixed-size `StageTelemetry` value.
Optional event traces write into a caller-provided slice; overflow is counted, not
allocated. Telemetry is diagnostic state, not an inference of answer sufficiency.

Allocation measurement is supplied by the caller because a library crate must not install
or replace an application's global allocator. `StageTelemetry::record_allocation_delta`
accepts measured whole-query deltas or per-stage deltas; the recorded scope is explicit.
`TraceTelemetrySink` mirrors those measurements into the bounded caller-owned trace.
Allocator-free telemetry collection was verified with a global counting allocator in the
benchmark harness; end-to-end query execution still performs inherited tokenizer/alias
allocations.

The compatibility core still has known per-query allocations in exact tokenization and
compound-alias parsing. “Zero-allocation telemetry” means the telemetry collector adds
no heap allocation; it is not a claim that the full query path is allocation-free.

## Lineage and boundaries

See `SOURCE_LINEAGE.md` for exact upstream source hashes and the byte-preserved baseline.
Historical files, V01/V02 evidence, canonical QPS, protected evaluations, and production
systems are not modified by this crate.

## Engineering benchmark

`cargo run --release --bin gen-engine-open-library-benchmark` runs the matched local
comparison over the open 150-document NEON S01 corpus and all 40 pre-existing queries.
It records FTS5, canonical QPS, POOLED, and GEN with identical top-24 and 32-KiB delivery
budgets. The query and judgment set is previously exposed development material; results
are not a new independent evaluation. The existing 3-way hybrid Library endpoint does not
accept a corpus scope, so its global result must not be compared to this local menu.

See `INTEGRATION.md` for the two-surface call contract and the optional LAMPlight adapter
boundary.


## GEN-ACQ v01 descendant (Engineering Flight 01, NAKED ASCENT)

`GenEngine::build_acq(passages, multi_field, AcqV01Config)` builds an engineering descendant of
frozen GEN or GEN+META. It adds four separately switchable Stage-1 acquisition operators, all in
`src/acq_v01.rs`:

- `M07.1a` information-weighted coverage, with explicit OOV policies;
- `M07.1b` bounded Tier-2 backfill, with an existential rarity condition and an explicit tier rank key;
- `M04.2b` symmetric inflection keys;
- `M04.1b` raw-span compound identity.

`FrozenProfile` and the six frozen profiles are unchanged. With every operator off, the descendant
reproduces its parent bit-for-bit. `cargo run --release --bin gen-acq-v01-bench` runs Gates 1–3; its
results file is append-only, and `--posthoc` writes the separate post-hoc diagnostic. See
`ARMORFORGE_GEN_ACQ_V01_REPORT.md`.

The registered v01 composite failed Gate 3 and the precision criterion. It is not a default or a
recommendation.
