# IDX-COLD-01 findings (V01) — for dual-scientist disposition

Status: research flight complete, not promoted. No canonical change, no deployment, no new codec arms.
Arms: IDX-R0 (nested W1-H reference), IDX-P0 (flat CSR, exact capacities), IDX-P1 (independent span codec, selective decode), IDX-P2 (per-document compressed stream, delta-coded term ids).

## 1. Correctness (prior results preserved, not repeated)

| Check | Result |
|---|---|
| Golden verifier, 7,120 checks, final code | 0 mismatches on R0, P0, P1, P2 (`raw/idx/tests/golden_final_*.txt`) |
| Digest parity vs R0, continuous admission: dev R23, S01, LONGPROSE; SCALE 10K moderate/ubiquitous/mixed/rare; SCALE 100K mixed | identical on all arms (about 4,000 digest fields per population; comparator checked to detect a changed digest) |
| Digest parity vs R0, tiered admission: dev R23, S01, LONGPROSE; SCALE 10K all four regimes | identical on all arms |
| Round-trip (lossless logical-record contract) | 0 mismatched spans, 0 decode errors on P0/P1/P2 for SCALE 10K mixed, R23, S01, LONGPROSE; LONGPROSE: 45,289 spans, 122,531 occurrences, 44,168 spans with segment changes |
| Defect controls | each defect detected by its trigger; seg defect undetectable on SCALE (no segment-bearing trigger) and documented |
| Feature suites, final code (lib + integration tests) | R0: 47 + 11 + 5 entropy + 1 + 1 boundary + 6 + 7, all pass. P0, P1, P2: 47 + 11 + 1 + 2 boundary + 6 + 7, all pass; entropy-gate file compiled for R0 only (see §4) |

Note: parity and round-trip ran on the binaries built before the instrumentation edits. Those edits are gated behind `idx_counters` (no-op otherwise) or touch only the entropy path, so the verified logic is unchanged.

## 2. Retained memory (allocation anatomy)

Capacity-based anatomy reconciles to the measured engine live bytes within 88 B on every arm (the Stage A residual).

| Population | Arm | Positional len | Positional capacity | Engine live | vs R0 |
|---|---|---|---|---|---|
| SCALE 100K mixed | R0 | 134.83 MB | 164.92 MB | 249.74 MB | — |
| | P0 | 126.83 MB | 126.83 MB | 211.65 MB | −38.09 MB (−15.3%) |
| | P1 | 94.76 MB | 94.76 MB | 179.58 MB | −70.16 MB (−28.1%) |
| | P2 | 40.12 MB | 40.12 MB | 124.93 MB | −124.81 MB (−50.0%) |
| SCALE 10K mixed | R0 | 13.48 MB | 18.26 MB | 31.68 MB | — |
| | P0 | 12.68 MB | 12.68 MB | 26.09 MB | −5.59 MB (−17.6%) |
| | P1 | 9.47 MB | 9.47 MB | 22.89 MB | −8.79 MB (−27.7%) |
| | P2 | 3.97 MB | 3.97 MB | 17.39 MB | −14.29 MB (−45.1%) |

P2's positional storage is 40.12 MB, just above the 40 MB research ceiling. Scientist 1 directed that this is acceptable and that 25–40 MB was not an adoption threshold.

Attribution: P0 saves by removing vector slack alone (exact capacities); P2 saves a further 86.7 MB by document-stream encoding. Remaining slack outside the positional subsystem (about 22.6 MB at 100K, mostly lexical postings) is out of scope and banked for a follow-on index flight.

## 3. Construction, peak and query memory

Peak extra bytes are measured under the counting allocator (diagnostic build). They are transient conversion peaks, not retained memory.

| Population | Arm | Construction peak extra | vs R0 | Query peak extra |
|---|---|---|---|---|
| 10K mixed | R0 | 45.10 MB | — | 940 B |
| | P0 | 51.73 MB | +14.7% | 940 B |
| | P1 | 55.92 MB | +24.0% | 940 B |
| | P2 | 49.54 MB | +9.8% | 940 B |
| 100K mixed | R0 | 375.97 MB | — | 584 B |
| | P0 | 442.25 MB | +17.6% | 584 B |
| | P1 | 475.81 MB | +26.6% | 584 B |
| | P2 | 445.48 MB | +18.5% | 584 B |

Finding: every compressed layout raises construction peak by 10–27%, because the nested build is still resident while the compact layout is produced. This is a real cost of the present conversion path. The steady-state retained saving is unaffected. A streaming builder that never materialises the nested form would remove it; that is a follow-on implementation question, not tested here.

## 4. Entropy PCI compatibility boundary

- Under every IDX layout, `GenEngine::build_v3` returns a typed refusal, `EntropyArmUnsupported: …`, for each of the five entropy arms (PCI-C, PCI-L, ADD-UNIT, ADD-MEAN, RESO-ENT). A direct builder call panics with an explicit message as a backstop. Nothing builds silently without the requested channel.
- The nested reference still builds the channel normally.
- Verified by `tests/idx_entropy_boundary.rs` (all five arms refused under P0/P1/P2; the IDX default build carries no entropy index).
- The unadopted entropy mechanism was not rewritten.
- `tests/entropy_gates.rs` (5 tests exercising entropy channels) is compiled for the nested reference only. Under IDX layouts those tests cannot run, because their subject is out of scope; the refusal above is the IDX-side coverage.
- `tests/v401b_controls.rs::additive_entropy_arm_falls_back_with_declared_status` accepts the refusal as a declared outcome. It passes on IDX layouts because refusal is now a typed `Err`.

## 5. Decode work and scratch (SCALE 100K mixed, per query, mean over 200 queries)

| Arm | Occurrences | Spans | Bytes read | Directory probes | Decoder scratch |
|---|---|---|---|---|---|
| R0 | 178.1 | 106.6 | 1,425 B (pool) | 640 | 0 B |
| P0 | 178.1 | 106.6 | 1,425 B (pool) | 640 | 0 B |
| P1 | 178.1 | 106.6 | 513 B (encoded) | 640 | 128 B |
| P2 | 178.1 | 106.6 | 513 B (encoded) | 2,003 | 128 B |

- Materialised occurrences and spans are identical across arms, which cross-checks the counters against the parity result.
- P2 performs about 3.1× as many directory probes as the others. It walks document block headers linearly rather than binary-searching a directory. This is the decode-side cost of its memory saving.
- Decoder workspace is 128 B for P1 and P2 (16 entries, grown once).
- Warm retrieval allocation is identical across arms: 35.05 calls and about 1.53 KB per query at 100K; 35.19 calls at 10K. No arm adds per-query allocation.
- Observation path: 1.00 allocation call per query on every arm.

## 6. Construction time (clean timing binary, A1 V3-AB engine, median of six blocks)

| Population | R0 | P0 | P1 | P2 |
|---|---|---|---|---|
| SCALE 10K mixed | 505.5 ms | 518.2 ms (+2.5%) | 494.5 ms (−2.2%) | 593.3 ms (+17.4%) |
| SCALE 100K mixed | 5,965 ms | 6,012 ms (+0.8%) | 5,923 ms (−0.7%) | 6,315 ms (+5.9%) |
| LONGPROSE dev | 68.7 ms | 72.9 ms (+6.1%) | 68.2 ms (−0.7%) | 71.7 ms (+4.4%) |
| R23 dev | 18.7 ms | 19.3 ms | 17.9 ms | 18.8 ms |
| S01 dev | 11.8 ms | 10.5 ms | 10.0 ms | 10.7 ms |

P2 has the largest construction overhead at SCALE 10K (+17%), and +6% at 100K. The developmental differences are within the run-to-run noise seen below.

## 7. Paired timing (six alternating blocks, five sweeps, continuous admission)

Effect is the median over blocks of arm/R0 on end-to-end p50. Decision threshold = max(5% minimum effect, locked replicate variability where one exists (mixed 10K: 3.6%), observed contemporaneous R0 block spread). Using the reference's own spread as the threshold is the conservative reading of the locked classifier, applied uniformly; it is disclosed here because the lock names it only for 100K mixed. Ratios per block are in `raw/idx/timing2/timing_analysis_v2.json`.

| Population | R0 spread (threshold) | P0 p50 | P1 p50 | P2 p50 | Classification |
|---|---|---|---|---|---|
| LONGPROSE (dev) | 65% | −1.4% | +14.3% | **+83.8%** (p95 +88%, p99 +80%) | P2 slower, 6/6 blocks; exceeds threshold |
| R23 (dev) | 47% | −2.8% | +8.1% | +14.4% | no difference at threshold |
| S01 (dev) | 46% | +9.9% | +2.2% | +6.2% | no difference at threshold |
| SCALE 10K mixed | 15% | +2.6% | +0.7% | +5.4% | no difference at threshold |
| SCALE 100K mixed | 35% | −4.0% | −9.5% | −5.7% | no difference at threshold |

Earlier independent six-block run on SCALE 10K mixed (before the timing binary changed; environment noise was lower, R0 median 418.7 µs, spread about 5%): P0 +0.07%, P1 +0.02%, P2 +3.3%, all below threshold, P2 slower in every block.

Interpretation:
- The only resolved latency effect is P2 on LONGPROSE: about 1.8× R0 at the median, in every block, with the tail also slower. LONGPROSE documents carry about 448 spans each, which is the regime where P2's linear header walk costs most (§5).
- On SCALE and the other developmental populations no latency effect exceeds the measured noise. These populations cannot distinguish a small effect (under 5–15%) from zero with this protocol.
- Environment noise was high in this session: the R0 median on SCALE 10K moved from 419 µs to 470 µs between runs, and block-to-block spread reached 65% on LONGPROSE. The conclusions above are limited by that noise.
- Position within the block (order stratum) shows no consistent pattern; per-position means change sign across populations.

## 8. Frontier (descriptive, not a winner)

| Arm | Retained memory | Construction | Query latency | Decode work | Verdict |
|---|---|---|---|---|---|
| R0 | baseline | baseline | baseline | baseline | reference |
| P0 | −15% | ≈ | no measurable change | same | simplest; memory-only gain |
| P1 | −28% | ≈ or faster | no measurable change on SCALE, +14% unresolved on LONGPROSE | half the bytes read | latency-neutral candidate |
| P2 | −50% | +6–17% | +84% resolved on LONGPROSE; no resolved change on SCALE | 3× directory probes | memory candidate; latency risk on long documents |

Frontier members: P0 (simplest), P1 (latency-neutral with a large saving), P2 (largest saving, resolved latency cost on long documents).

## 9. Recommendation for disposition

- No canonical promotion. The owner's directive is to return findings for dual-scientist disposition.
- Parent recommendation: keep IDX-R0 as the experimental parent. Carry P1 forward as the latency-neutral candidate. Carry P2 only if the LONGPROSE latency cost can be reduced or justified for the target workload.
- Follow-on questions (not tested here): streaming construction to remove the conversion peak; a block-header index for P2 to cut directory probes; the 22.6 MB of residual postings slack.

## 10. Limits and disclosures

- Timing binary rebuilt after the entropy refusal change. The change touches only the entropy path, which the timing configurations do not use.
- Decode counters, allocation and peak measurements run in diagnostic builds (`idx_counters` plus the counting allocator), not in the timing builds.
- Construction peak is transient conversion memory under allocator accounting; it is not the retained figure.
- Round-trip, defect and parity results are from earlier runs; they were not repeated. 100K round-trip was not run (optional in the directive).
- Decode counters were measured on SCALE 10K and 100K mixed only.
- Entropy PCI remains unimplemented for IDX layouts by design.
- Library registration: registered as a proposed `research:` run record, key `research:run:genesis-idx-cold-01:findings-v01:20261202T211557Z`, content_sha256 `dcb039231dfbad0f7b6346d5470c1425b90129ef5ddb23cacb5301e7969d2bfe`. Metadata only, with the file hashes above. Review label: AI-only single-reviewer exploratory evidence.

## 11. Scientist 1 final disposition (recorded as received)

`ACCEPT_FLIGHT_FINDINGS__RETAIN_W1_H_PARENT__PRESERVE_P1_P2_FRONTIER__NO_PROMOTION`

- Accepted: allocation anatomy, exact positional representation findings, tested retrieval parity, measured resource trade-offs.
- W1-H / IDX-R0 retained as the general-purpose experimental parent.
- IDX-P0 preserved as the flattened representation alternative.
- IDX-P1 preserved as the preferred compressed candidate. It removes 70.16 MB at 100K while keeping selective access. It is **not** described as latency-neutral: its LONGPROSE slowdown (+14.3% p50) remains unresolved.
- IDX-P2 preserved as the memory-specialized alternative. Not adopted as a general-purpose representation because of the LONGPROSE latency regression signal (+83.8% p50, 6/6 blocks).
- Entropy compatibility: all three layouts explicitly refuse the five entropy configurations (typed `EntropyArmUnsupported`). This establishes a narrower supported domain than full historical compatibility. Camp III robustness work stays on W1-H, which carries no such restriction.
- Timing qualifications preserved as stated in §7.
- Future research directions banked: residual capacity opportunity (about 22.6 MB of lexical/stem postings and dictionary slack at 100K), streaming construction (to remove the conversion peak in §3), and indexed P2 header access (to reduce the 3× directory probes in §5).
- No additional closure run, codec tournament or index optimisation flight required.
- No canonical promotion. Return to the agreed expedition roadmap.

**Status:** closure is conditional on Scientist 2 concurrence, which is not yet recorded here. IDX-COLD-01 is not closed until that concurrence is received.

## 12. Scientist 2 final concurrence (recorded)

`CONCUR_CLOSE_FLIGHT__ACCEPT_FLIGHT_FINDINGS__RETAIN_W1_H_PARENT__PRESERVE_P1_P2_FRONTIER__NO_PROMOTION`

Scientist 2 independently reviewed this file, the four final golden logs (7,120/7,120, 0 mismatches each), and the earlier raw anatomy and round-trip artifacts. Scientist 2 concurs with every point of §11. Scientist 2 recorded the concurrence in the Kammi Scientist Notebook (`note_a5db5bc556f746b0`), and Scientist 1's final disposition is `note_0e0807efc3aa45ed`.

Closure: IDX-COLD-01 is closed. No further IDX-COLD-01 runs, no codec tournament, no canonical promotion. Return to the Camp II exit / Camp III roadmap.

### Qualifications addressed

1. **LONGPROSE candidate spread and order strata** (previously reported only for R0). LONGPROSE p50 per block, end-to-end, A1 V3-AB:
   - R0: spread 65% (threshold), median 77.2 µs.
   - P0: spread 21%, median 77.4 µs (effect −1.4%, no difference).
   - P1: spread 69%, median 87.5 µs (effect +14.3%, unresolved inside its own spread).
   - P2: spread 19%, median 135.6 µs (effect +83.8%). Every P2 block (125.9–151.7 µs) lies above every R0 block (63.8–114.0 µs), so the P2 separation is complete, not marginal.
   - Order-stratum median effect for P2 is positive in all four positions (+0.52 to +1.09), so the slowdown does not depend on arm order.
   - Order-stratum median effects for P1 are mixed (−0.08 to +0.75), consistent with the unresolved status.
   - SCALE 10K mixed candidate spreads are 12–24%, and the reference spread is 15%. No candidate effect there exceeds its own spread.

2. **Causal attribution of the LONGPROSE slowdown.** Decode counters were collected on SCALE 10K and 100K mixed only. The attribution of P2's LONGPROSE slowdown to linear block-header scanning across about 448 spans per document (§5) therefore remains a mechanistic hypothesis. It is not a counted LONGPROSE measurement. This is stated as an open limit, not resolved here.

### Library record

The run record `research:run:genesis-idx-cold-01:findings-v01:20261202T211557Z` was registered against the earlier file hash `3fb51995…`. The file has since changed with the §11 and §12 appends. Those appends are the current state and do not alter the earlier sections. The current file hash is recorded in the linked disposition note, and the run record itself is not overwritten.
