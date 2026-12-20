# MONOLITH IV-G3 Quicksilver — Confirmation Timing Protocol V01

Status: frozen before any Quicksilver candidate timing  
Directive: `MONOLITH-IV-G3-QUICKSILVER-V01`  
Classification: developmental research

## Arms and scope

The clean timing comparison is Q0 (compacted P2/raw impacts), Q1 (unchanged Alchemist A1-P hierarchical palette), and Q2 (Quicksilver direct term-local exact palette). Q3–Q5 are not included unless QS-01 diagnostic access anatomy first identifies a material opportunity and a separate append-only amendment freezes that candidate and its timing scope.

Only the experimental source copy is built. The Alchemist and Navigator & Scrooge trees remain read-only. Timing builds exclude `ig01m_instrument`, `idx_counters`, and `qs_access_counters`. Construction and cold activation are recorded separately and are not included in warm per-query latency.

## SCALE100K mixed

- Population: deterministic existing query-economics generator, regime `scale100k_mixed`, seed 102, 100,000 documents.
- Query plan: 160 measured queries, 32 warm-up queries, five lexical groups, exact candidate limit 150, menu depth 24, 24-item / 32,768-byte / 1,500-token budget.
- Each process constructs the same corpus and query sequence. Query generation and index construction are excluded from per-query timings; source generation and engine build/compaction durations are reported separately.
- Six paired blocks per arm. Within each block the three arm executions use the same source and query seeds. Order is rotated by block: `Q0,Q1,Q2`; `Q1,Q2,Q0`; `Q2,Q0,Q1`; then repeat this three-block cycle. No candidate-dependent order is selected.
- Report each block's p50/p95/p99, query vector, output fingerprint, ranked-candidate fingerprint, and paired Q1/Q0 and Q2/Q0 plus Q2/Q1 ratios. Report median and range across six block-level ratios; retain all block observations. The policy thresholds are p50 <= 1.10x Q0, p95 <= 1.10x Q0, and p99 <= 1.20x Q0. No threshold is applied to a six-block aggregate without displaying block variability.

## LONGPROSE development population

- Frozen inputs: `LONGPROSE_DEV_V01_SECTIONS.json` and `LONGPROSE_DEV_V01_SMOKE_QUERIES.json`, with SHA-256 values checked against the source-bound constants in the existing LONGPROSE harness (sections `4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb`; queries `cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c`). Expected population: 101 sections and 36 queries.
- The existing query text, order, and plan are preserved: exact candidate limit 150; menu depth 24; 24 items, 32,768 bytes, 1,500 tokens. Each block warms one full pass and measures five repeated passes (180 query executions); repetition is identified in output and does not add or alter query text.
- Six paired blocks and the same rotated Q0/Q1/Q2 order as SCALE100K. Report per-query samples and block percentiles, fingerprints over query IDs/results, paired ratios, and all failures.
- This is exposed developmental evidence only; no protected population is accessed.

## Interpretation and stopping

The p50/p95/p99 margins above are inherited practical reference margins, not inferential guarantees. Report Q1 and Q2 relative to both Q0 and Q1. For positive Q1 excess latency only, report excess-latency recovery as `(r_Q1 - r_Q2)/(r_Q1 - 1)` and label it separately from total-time reduction. A candidate that misses these margins may still qualify as a memory-specialized or bounded-domain profile if exactness and full costs support that narrower disposition.

If the six-block observations do not resolve a practical effect, report latency as unresolved. Do not expand, reorder, or repeat the confirmation workload after seeing candidate outcomes. Any additional timing requires an append-only protocol amendment and must preserve this run's results.

The workload, arm definitions, margins, order, sample counts, and output fingerprints are fixed here before Q2 implementation timing. This protocol does not itself establish exactness, memory qualification, or integration authority.
