# THIST-GF01-SCIENTIFIC-HANDOFF-V01

**GREENFIELD I · The Anatomical Observatory** · campaign `thist-living-atlas-gf-01-v01`. Executed 2026-12-13 under the OWNER GO. Qualification **HOLD**. Authority **proposed**. Review: one AI engineer (Claude), not independently verified and not human-adjudicated. Repository commit at execution: `2f843f44` (campaign files uncommitted).

## 1. One-paragraph result

On the real admitted population, the incumbent wins outright: 16,960 jina-v5-nano vectors in one space, with Hall 15,932 and Library and Notebook 512 each. First Breath refined at depth 32 returns the exact top-10 on every held-out query at 2.0 ms (FOX), 2.3× faster than an f32 scan and 8× smaller in hot storage.

The reference Residual Atlas works as mathematics. There were zero bound violations in 97.4 M audited (query, row) pairs and zero certified omissions on held-out. But it is 6× slower than First Breath, because its bound is about 30× the true error and the rank-10 decision margin (p50 0.002) is 5–9× smaller than even the true reduced-rank error. As approximations, reduced coordinates up to rank 192 lose a third of the top-10. Charts and query-aware bases help by a few points only, and a shared atlas across habitats fails under shift.

**No candidate earns a promotion request.**

## 2. Candidate disposition matrix

| Candidate | Disposition | Decisive evidence |
|---|---|---|
| Certified Residual Atlas (global PCA, B2 cert) | **Mathematically valid but practically unfavorable** | 0 violations, 0 omissions; refined fraction ≥ 0.976 at r ≤ 192; 12 ms vs 2.0 ms incumbent |
| Certified regional Atlas with chart envelopes ("small observer", B7/B7q8) | **Mathematically valid but practically unfavorable** | Envelopes never skipped a chart; no measurable difference from `cert_noenv` |
| Shared + chart-specific basis (B8) | **Rejected within measured scope** | Below plain charts (B4) on held-out; same certificate economics |
| Shared Atlas across habitats | **Rejected within measured scope** | Top-32 overlap 0.29–0.51; −11% to −47% Recall@10 under shift |
| Query-aware representation (B6) | **Promising but economically unresolved** | Joint spectrum: 2.7–4× fewer dimensions for 99% of average score fidelity; held-out +5 points R@10 vs PCA, no held-out RMS gain; far below the incumbent |
| Regional charts, approximate (B4) | **Rejected within measured scope** | +4 to +7 points R@10 but lower known-item hit@10, slower; inadmissible at 512 rows |
| Reduced coordinates + First Breath codec (B3/B5) | **Rejected within measured scope** (as retrieval) | Fastest arm (0.54 ms) but R@10 0.645–0.675 vs First Breath approx 0.929 |
| int8 certified coordinates (B2q8/B7q8) | **Supported within measured scope** (as a component) | No ranking loss vs fp32, exact ‖z−ẑ‖ certificate, 4× fewer coordinate bytes. Useful only if a future atlas is economic |
| First Breath refined (B1, incumbent) | **Supported within measured scope** | Exact top-10 on all held-out families, fastest exact arm |
| First Breath as a certified compressed scorer | **Unavailable due to missing evidence** | No error bound in code (8-bit LUT, Gaussian codebook) |
| Human-relevance quality of any arm | **Unavailable due to missing evidence** | No human judgements exist; title known-item proxy is exploratory |

## 3. What a scientist should check first

1. **The margin-vs-error table** (decision-margin atlas §2). If it is right, every reduced-rank route at these ranks is closed for top-10 on this encoder. That is the strongest and most falsifiable claim in this campaign.
2. **The query families.** Titles as queries are an AI-free proxy. A real user query log would replace TQ.
3. **The 512-row cap.** Library and Notebook numerical generations hold 2.2% and about 50% of their sources. Any LIB/NB result is a statement about the capped sample.
4. **Anatomy over all rows.** The spectral/query/decision atlases are descriptive over all rows and queries, including held-out, and were computed after held-out scoring. They selected nothing.

## 4. Questions this campaign leaves open (no work is authorised by listing them)

- Does a non-linear or per-query adaptive certificate (for example, bounds on q⊥ᵀr using stored sketches) close the 30× gap without exceeding First Breath's 397 B/row?
- Does First Breath refined depth 32 stay exact at the 4,096-row generation cap and on uncapped Library populations? Measured here: 751–3,386 rows per generation.
- Would a reranker on First Breath's shortlist (not a geometry change) move known-item quality, which is the real remaining gap (FOX hit@10 0.73)?

## 5. Deliverables

1. `THIST-POPULATION-CENSUS-V01.md`
2. `THIST-FIRST-BREATH-CONTRACT-V01.md`
3. `THIST-EVALUATION-LOCK-V01.md` (+ addendum A)
4. `THIST-SPECTRAL-ATLAS-V01.md`
5. `THIST-QUERY-PARTICIPATION-ATLAS-V01.md`
6. `THIST-RESIDUAL-ATLAS-V01.md`
7. `THIST-DECISION-MARGIN-ATLAS-V01.md`
8. `THIST-SUBSPACE-OVERLAP-ATLAS-V01.md`
9. `THIST-CERTIFICATE-ECONOMICS-V01.md`
10. `THIST-BASELINE-FRONTIER-V01.md`
11. `THIST-NEGATIVE-RESULTS-LEDGER-V01.md`
12. this handoff

Plus:

- `THIST-GF01-ATTEMPT-LEDGER-V01.md` and `REPRODUCE.md`;
- raw results in `results/`;
- source in `scripts/` and `crates/thist-atlas/`;
- manifests with client-computed SHA-256 in `manifests/`;
- Rust test receipt `results/T01-RUST-TEST-RECEIPT-V01.txt`.

## 6. What was not done (GO exclusions honoured)

- No production integration or promotion.
- No change to First Breath, the encoder, or any live service: every store was read `mode=ro`, and the live encoder was used only to embed the 1,149 query titles once.
- No new model and no downloads; no PHOENIX H1.
- TR01 and T02–T05 not started.
- Working vectors live outside the repository on D: and are not registered (metadata-only retention).
