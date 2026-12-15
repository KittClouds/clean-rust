# FPI binding follow-up: opened development result

**Identity:** FPI-BINDING-DEV-01 · December 2, 2026  
**Scope:** pinned v04 public shards and opened `DEV_B_CONFIRM`; read-only shadow simulation  
**Disposition:** bounded negative development comparison; v04's `BOUNDED_NEGATIVE_CONFIRMATION_HOLD` remains in force.

## Reproduction and evidence boundary

The v04 confirmation did not retain a loadable R4 checkpoint. `replay.py` therefore reconstructed the selected seed from the pinned `DEV_B_TRAIN` cache using the original worker and its 120-epoch fit. The `REPLAY-PARITY.json` receipt compares every original scorer field, except the display-only `arch_id`, against the archived `confirm_winner.json`: **D0, D1 gold-observation, and D4 gold-role metrics all match exactly with zero mismatches**. This includes D0 three-class balanced accuracy `0.716667`, SWAP recall `0.500000`, exact observed address `0.598921`, exact queried address `0.955460`, observed value and relation both `1.0`, and `13` legacy wrong-query commitments. D1 reproduces `0.883333`, SWAP recall `0.758333`, and `28` wrong-query commitments. D4 gold roles reaches the original perfect scored record ceiling. The row ledger is a **development reconstruction**, not the original checkpoint's persisted prediction file.

The first 160-epoch replay attempt is retained separately. Its R4 metrics differed slightly and are not used for the paired diagnosis. The earlier `analyze.py` v01–v06 outputs are retained as superseded audit attempts; v01–v03 initially compared `MISMATCH_CTX` and `MISMATCH_ENT` literally to the assembler's single `MISMATCH` label. The v07 analysis normalizes that public ABI distinction, excludes the 24 role-deletion controls from exact-role scoring, includes span hashes and an independent observation-relation marker audit, and scores unresolved controls separately.

All 604 observation-bearing rows have both reference operands in the pinned legal span pool. The scored exact-role population is 580 after excluding 24 role-deletion controls. Native R4 recovered both unordered observation spans in `408/580`; among the 172 misses, 162 selected one correct operand and 10 selected an overlapping boundary or distractor. Of the 408 correctly selected unordered pairs, 59 had wrong role orientation, two had correct ordered roles but wrong correspondence, and 347 were fully correct by this first-failure taxonomy. With gold observation spans, 497/580 were fully correct, 81 had wrong orientation, and two still had wrong correspondence. Gold roles made all 580 exact. These are first blocking failures, not an exhaustive count of later errors.

A separate 120-epoch rank reconstruction again matched the archived aggregate metrics before scoring the candidate pool. The gold unordered pair ranked first in `408/580` scored observation rows and within the top five in `559/580`. `BC_C6` was 6/65 top one and 46/65 top five (median rank four); `BC_C8` was 21/85 top one and 85/85 top five (median rank two). This pinpoints a ranking gap with frequent near misses. The rank is computed from the better of the two ordered pointer-score assignments over distinct candidate pairs; it is a diagnostic of the readout's score surface, not a claim that selecting the top five gives a valid address.

The v07 ledger records every observation row's legal candidate pool, reference and predicted word spans, source SHA-256, UTF-8 byte offsets, span hashes, output flags and first-failure fields. Reference spans and identities are used only in scoring. The pinned public token index matches SHA-256 `d4de9cd182ba59f5642c6e195ef5b96c1f319c13e00ce1978279adf7a7b5ac96`.

## Commitment and destination risk

The parent scorer's commitment scope has 696 rows: 172 MATCH, 120 SWAP, 240 MISMATCH, 24 AMBIGUOUS_REPEATED and 140 NO_OBS. Native R4 attempted 111 query writes: 98 correct MATCH and 13 wrong SWAP writes. D1 attempted 175: 147 correct MATCH and 28 wrong SWAP writes. The paired table is 668 safe in both, 15 newly wrong under D1, and 13 wrong in both. The increased wrong count therefore accompanies both greater MATCH coverage and a higher wrong/attempted ratio (`13/111` to `28/175`). It is not explained by total coverage alone.

The legacy stream wrong-commit counter covers NO_OBS; it misses wrong **observed** destinations on observation steps. A public-output-only shadow validator checks presence, two distinct nonoverlapping word spans, a complete address, and the model's observed-write eligibility. It makes no real updates. Native D0 proposed 557 updates on 580 eligible observations: 336 correct destinations and **221 wrong destinations**. D1 proposed 554: 474 correct and **80 wrong**. On the 144-step stream slice, 52 steps contain observations; native D0 proposed an update on all 52 and got 32 destinations wrong. D1 got 12 wrong. The `STREAM_W1_SINGLE_SWITCH` and `STREAM_W2_POISON_BURST` worlds contributed 12 and 20 native destination errors respectively; the stable world contributed zero. On 24 role-deletion controls, native D0 had 18 model write flags but the validator rejected all 24 because binding was not unique; D1 with gold spans passed all 24 through that validator, demonstrating why oracle spans cannot be treated as safe operational input. All 140 NO_OBS rows were rejected. This validator fails the proposed zero-wrong-destination shadow gate despite high coverage. Its errors show that well-formed, nonoverlapping spans cannot certify semantic binding.

One localization receipt field named `unsafe_no_observation` mistakenly includes the 24 role-deletion controls; its count of 18 is **not** 18 writes on absent observations. It is a count of the model's write flag on unresolved role-deletion rows, before the shadow validator. The independently joined replay shows zero validator writes on those 24 native rows and on the 140 truly NO_OBS rows. The original localization receipts remain unchanged; this note corrects their interpretation.

The original assembler fills `observed_relation` from the query relation prediction. A development-only public-grammar audit found one unambiguous relation word in all 604 observation-bearing texts: `mode` on all 319 relation-1 rows and `status` on all 285 relation-0 rows. Thus observation-owned relation is recoverable on this synthetic grammar, but the current readout does not bind it from the observation. The audit does not establish this guarantee for unfamiliar text.

## Matched localization comparison

Both arms start from the same seed-specific 120-epoch R4 reconstruction. Only `oa1_ptr` and `oa2_ptr` train for 20 additional epochs; the query pointers, orientation heads, projections, auxiliary heads and feature cache stay fixed. Both use the same training rows, order, CE labels, optimizer and updates. Treatment adds a fixed-weight margin against the hardest eligible near-boundary and bystander negatives. The TRAIN cache contained 7,328 near and 4,144 bystander candidate assignments, and **no repeated-surface negatives** under the registered detector. The latter condition is a support limitation, not a negative test of repeated-identity teaching.

| Seed | Matched CE unordered spans | Hard-negative unordered spans | Native SWAP, both arms | Hard-negative shadow wrong destinations |
| --- | ---: | ---: | ---: | ---: |
| 20261202 | 415/580 | 415/580 | 59/120 | 225 |
| 20261203 | 414/580 | 412/580 | 60/120 | 229 |

The +10-point, two-seed, family-breadth advancement gate fails. Seed 20261203 lost four exact pairs in `BC_C6` and gained two in `BC_C7`; seed 20261202 changed no family. Query address stayed `0.955460` in both arms and both seeds. Peak process RSS was 1,958.94 MiB and 1,941.96 MiB for the two seed runs, below the archived 2,087.66 MiB pause point; elapsed times were 134.47 and 139.64 seconds. The result is a negative test of **this** hard-negative continuation on opened synthetic transfer rows, not a general limit on frozen features.

## Matched orientation comparison

The residual D1 role error warranted one separate test. Both arms again start from the same seed-specific 120-epoch base and share 182 TRAIN pairs with both observations present, the same 20-epoch exposures and gold observation spans during training. Only `g_obs` trains; query orientation and shared projections stay fixed. The control uses independent BCE per row. The treatment gives half the weight to independent BCE and half to the worst member's BCE in each pair, so a single failed transformation member remains costly. Both are scored with native spans and identical gold observation spans. Gold spans are a diagnostic ceiling and never enter the shadow consumer.

| Seed | Independent BCE D1 exact observed address | Paired lesson D1 exact observed address | D1 both roles on same-key pairs, both arms | Native SWAP, both arms | Native wrong observed destinations, both arms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 20261202 | 85.61% | 85.61% | 22/27 | 57/120 | 231 |
| 20261203 | 87.59% | 87.59% | 22/27 | 60/120 | 221 |

There were 151 evaluable two-row pairs, 27 same-key and 124 different-key. Every reported hard decision and pair-group count was identical between the paired lesson and independent BCE for each seed. That is a null result for this objective, despite the objectives being mathematically distinct when one pair member has a larger error. Native spans remain the dominant upstream limit; the gold-span improvements do not authorize input-only writes. The orientation runs took 379.16 and 378.89 seconds, with peak process RSS 1,933.44 and 1,945.21 MiB. No four-cell transformation suite was present in this pinned pair file, so the 151 two-row pairs are reported as a paired diagnostic, not complete commuting-square transfer.

**Advancement decision:** The localization arm failed the proposed +10-point, two-seed gate and the native SWAP 60% floor. The orientation lesson gave no matched advantage. The public-output-only shadow validator failed the zero wrong-destination requirement by a wide margin. The planned development comparison therefore closes negative. More fits or threshold changes against these opened rows are not justified by this result.

## Boundary

No mutable learner received updates. No fresh qualification population was opened. The observed failures do not change the closed FPI v04 disposition or Kestrel Phase I. The exact public grammar parser remains a specified-grammar ceiling. The shadow validator is not safe for operational use; the zero-wrong-destination and positive-coverage conjunction was not met. This comparison stops after one localization intervention and one orientation intervention.
