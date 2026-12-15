# G0 admission-loss table, exposed Gate 4 V02 population (R23)

Discovery only. Descriptive counts over the 59 questions that the engine profiles answered (Q43 refused by all engine profiles and excluded here). Strong = grade >= 2 (101 pairs). Stage = first stage that drops the document before delivery. Not scoring, not qualification.

## 1. Strong-relevance documents by first losing stage

| Stage | GEN (frozen) | GEN-ACQ v02 |
|---|---:|---:|
| `S1_coverage_floor` | 7 | 0 |
| `S1b_backfill_df_gate` | 0 | 2 |
| `S1c_backfill_quality_gate` | 0 | 1 |
| `S1d_backfill_slot_cap` | 0 | 6 |
| `S2_menu_not_selected` | 2 | 0 |
| `delivered` | 92 | 92 |
| total strong pairs | 101 | 101 |

## 2. Per-query means (59 answered questions)

| Quantity | GEN | GEN-ACQ v02 |
|---|---:|---:|
| touched | 175.559 | 174.763 |
| tier1_pool | 62.017 | 8.186 |
| tier2_pool | - | 3.051 |
| pool | 62.017 | 11.237 |
| menu | 22.271 | 11.237 |
| delivered | 20.508 | 11.169 |
| mean delivered bytes (title+text, UTF-8) | 9069.6 | 5219.4 |
| eligible Tier-2 documents (df and quality passed) | - | 35.356 |
| slot-capped Tier-2 documents | - | 32.305 |

## 3. Strong-relevance documents by stratum (GEN-ACQ v02)

| Stratum | Stage | Count |
|---|---|---:|
| ambiguous | `S1b_backfill_df_gate` | 1 |
| answerable | `S1b_backfill_df_gate` | 1 |
| answerable | `S1d_backfill_slot_cap` | 5 |
| complementary | `S1c_backfill_quality_gate` | 1 |
| directional | `S1d_backfill_slot_cap` | 1 |

## 4. GEN-ACQ v02 Tier-1 demotion decomposition (strong pairs)

| Class | Count |
|---|---:|
| `below_floor_under_every_weighting` | 4 |
| `transport_demoted_from_tier1` | 2 |
| `v02_tier1_under_visible_weights` | 90 |
| `weighting_demoted_from_tier1` | 5 |

## 5. Tier-2 bound

Tier-2 bound for GEN-ACQ v02 = 10 documents per query (slot cap 10 against K_target 24).

## 6. GEN to GEN-ACQ v02, change in first losing stage (strong pairs)

| Class | Count |
|---|---:|
| `both_delivered` | 89 |
| `both_lost` | 6 |
| `gen_lost_v02_delivered` | 3 |
| `v02_lost_gen_delivered` | 3 |

## 7. Descriptive slot-budget curve over the backfill-eligible set (GEN-ACQ v02)

Descriptive mechanism curve on the exposed R23 population. Not a proposed parameter, not an evaluation. Totals: strong 8, contextual 88, non-relevant 2689 backfill-eligible pairs.

| Total pool cap | Strong admitted / available | Contextual admitted | Non-relevant admitted | Mean pool per query |
|---:|---:|---:|---:|---:|
| 10 | 2 / 8 | 22 | 156 | 11.237 |
| 12 | 3 / 8 | 29 | 238 | 12.763 |
| 16 | 5 / 8 | 41 | 429 | 16.237 |
| 20 | 5 / 8 | 51 | 642 | 20.017 |
| 24 | 5 / 8 | 61 | 865 | 23.966 |
| 32 | 7 / 8 | 68 | 1311 | 31.678 |
| unbounded | 8 / 8 | 88 | 2689 | 55.39 |

## 8. Checks

- GEN: Tier-2 pool order equals recomputed ranking: PASS
- GEN: gate counters equal engine AcqCounters: PASS
- GEN: ledger tier equals pool tier: PASS
- GEN: ledger covers exactly the touched set: PASS
- GEN: no touched-and-admissible document left unpooled: PASS
- GEN: strong pair counts equal frozen scorer per question: PASS
- GEN: delivered strong counts equal frozen scorer per question: PASS
- GEN-ACQ v02: Tier-2 pool order equals recomputed ranking: PASS
- GEN-ACQ v02: gate counters equal engine AcqCounters: PASS
- GEN-ACQ v02: ledger tier equals pool tier: PASS
- GEN-ACQ v02: ledger covers exactly the touched set: PASS
- GEN-ACQ v02: no touched-and-admissible document left unpooled: PASS
- GEN-ACQ v02: strong pair counts equal frozen scorer per question: PASS
- GEN-ACQ v02: delivered strong counts equal frozen scorer per question: PASS
- GEN: identity with frozen R23 raw run, both passes: PASS
- GEN-ACQ v02: identity with frozen R23 raw run, both passes: PASS
- GEN-ACQ v02: descriptive curve at cap 10 reproduces engine pool size and Tier-2 strong count: PASS

