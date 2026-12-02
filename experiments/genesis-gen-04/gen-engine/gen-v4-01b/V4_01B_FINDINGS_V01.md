# V4-01B findings (V01): exact competitive scalar top-k on the frozen inventory

**Predecessor:** `research:run:genesis-fob-v4:expedition0:20261201T061631Z`
**Bound contract:** `V4-01B-BC-02` (proof: `V4_01B_EXECUTABLE_BOUND_PROOF_V02.md`)
**Isolated tree:** `experiments/genesis-gen-04/gen-engine-v4-01b` (copy of the cap-32 FOB reference; no observation hooks in the timing build)
**Scope of every exactness statement:** inventory-relative. The frozen post-acquisition inventory (K_A = 150) is the domain. Nothing here is corpus-wide, a delivery result, or a sufficiency judgement.

## 1. Dispositions

| Disposition | Result | Basis |
|---|---|---|
| `BOUND_PROOF_ESTABLISHED` | **Yes**, for the supported domain | Proof V02 sections 3–6. Constant fixed: `K = 2.0000005513448675`. Unsupported states fail closed. |
| `BOUND_PROOF_BLOCKED` | No | The rounding model holds on all admissible intermediates; subnormal keys are guarded |
| `BOUND_VIOLATION` | **Not observed** | 0 violations in 4,438 exhaustive, 2,119 competitive-10 and 3,567 competitive-24 audited candidates on R23/S01/CONTROLS; 0 in 871,654 SCALE-DEV and 3,330 LONGPROSE audited candidates |
| `EXACT_SCALAR_TOPK_CERTIFIED` | **Yes**, inventory-relative | Every answered query on every population certified (see section 2) |
| `SCALAR_PARITY_FAILED` | **No** | Top-10 and top-24 identical to exhaustive in all answered queries (identity and f64 bits) |
| `STRUCTURAL_WORK_REDUCTION_ESTABLISHED` | **Yes** | A3 evaluates 55 % fewer structural candidates than A2 across the SCALE-DEV set and R23 (1,452 vs 3,268); A4 evaluates 27 % fewer |
| `END_TO_END_RESOURCE_GAIN_ESTABLISHED` | **Partial** | A3 end-to-end p50 falls 29 % on R23 and 13 % on SCALE-DEV mixed 10 K; **no gain** on ubiquitous 10 K (−2 %). A4 shows no gain. Single host, descriptive |
| `WORK_REDUCTION_WITHOUT_LATENCY_GAIN` | **Yes** (applicable) | A4 on all populations; A3 on ubiquitous 10 K |
| `NO_INCREMENTAL_COMPUTATIONAL_BENEFIT` | No (A3 shows benefit on R23 and mixed 10 K) | |
| `EXHAUSTIVE_FALLBACK_REQUIRED` | Declared; **not triggered** on any population | Unsupported counts 0; no fallback terminations |
| `RESOURCE_LIMIT_IDENTIFIED` | Yes (scope) | K_A = 150 bounds the scored inventory on every population; the 100 K × 512 and 1 M configurations were not run |

## 2. Exactness and correctness

Scalar parity (competitive prefix against exhaustive prefix, same frozen admitted inventory; `V4_01B_SCALAR_PARITY_V01.json`):

| Population | Queries answered | A3 top-10 identical | A4 top-24 identical | Refused (all arms) |
|---|---:|---:|---:|---:|
| R23 (exposed) | 59 | 59 | 59 | 1 (`QueryTooLarge`) |
| S01 (exposed) | 40 | 40 | 40 | 0 |
| CONTROLS | 2 | 2 | 2 | 0 |
| LONGPROSE-DEV | 36 | 36 | 36 | 0 |
| SCALE-DEV (15 configs) | 2,997 | 2,997 | 2,997 | 3 (`QueryTooLarge`, groups 32) |

Every answered query has `CERTIFIED_INVENTORY_RELATIVE` for both arms. The historical arms reproduce their registered output: A0 and A1 snapshots equal the registered V3-A and V3-AB rows on 101 of 101 queries (R23, S01, CONTROLS), and the full historical verifier output is byte-identical to the registered reference (`verify_v401b_parity_final.json`).

Fixed depth is not exhaustive. A0 (K_R 10) equals the exhaustive top-10 on only 12 of 59 R23 queries and 13 of 40 S01 queries; A1 (K_R 24) matches the exhaustive top-24 on 11 of 59 and 25 of 40. The historical fixed-depth top-k is therefore a different scalar answer on most queries, not a cheaper approximation of the same one. This is a finding about the historical policy, not about the competitive arm.

## 3. Envelope validity

Audit (every structurally scored candidate; `V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json`):

- Maximum observed ratio `final / cs` = 1.7000001, consistent with V01 D4. Maximum `final / (K·cs)` = 0.85. Minimum slack `K·cs − final` = 0.065 (R23/S01/CONTROLS), 0.038 (LONGPROSE), 0.125 (SCALE-DEV).
- Zero candidates with a zero stored key; zero unsupported evaluations.
- Smallest positive stored key observed on R23/S01/CONTROLS: 0.188 (303 audited candidates with a positive key), far above f32::MIN_POSITIVE; the subnormal guard was not triggered (no fallback terminations on any population).
- Adversarial control: forcing the envelope to `0.5·cs` is detected by the audit (violations > 0) and the certificate becomes `NOT_CERTIFIED_BOUND_VIOLATION` (`adversarial_envelope_is_detected_by_audit_and_certificate`).

The empirical absence of violations is consistent with the proof; the proof is the basis of the claim, as the directive requires.

## 4. Structural work (exact counts; `V4_01B_COMPETITIVE_RESULTS_V01.json`)

| Population | A2 exhaustive | A3 competitive-10 | A4 competitive-24 | A3 saved | A4 saved |
|---|---:|---:|---:|---:|---:|
| R23 | 3,268 | 1,452 | 2,522 | 55.6 % | 22.8 % |
| S01 | 1,161 | 658 | 1,036 | 43.3 % | 10.8 % |
| LONGPROSE-DEV | 1,570 | 641 | 1,119 | 59.2 % | 28.7 % |
| SCALE-DEV (15 configs) | 401,501 | 179,120 | 291,033 | 55.4 % | 27.5 % |

Terminations (R23, S01, CONTROLS): A3 — `BoundExclusion` 97, `InventoryBelowK` 3, `Exhaustive` 1. A4 — `BoundExclusion` 75, `InventoryBelowK` 18, `Exhaustive` 8. The stop rule is the operative mechanism; the `Exhaustive` cases are those where the k-th exact score did not exceed the next envelope.

Admitted versus eligible: on R23, S01 and CONTROLS the eligible inventory is below 150 and fully admitted. On SCALE-DEV, eligible inventory exceeds the cap on 2,316 of 2,997 queries (maximum 60,906); in every one of the 2,997 queries the admitted set equals the smaller of eligible and 150. K_A therefore determines the scored domain, and the certificate says nothing about candidates beyond it.

## 5. Latency (clean timing build; single host; `V4_01B_RESOURCE_MEASUREMENTS_V01.json`)

Protocol: 5 repeats, rotated arm order, 31 sweeps per repeat, warm samples pooled, one cold sample per arm per process. Medians in microseconds.

| Dataset | Arm | Acquisition p50 | End-to-end p50 | Scored / sweep | Allocs / sweep (calls) |
|---|---|---:|---:|---:|---:|
| R23 (60 queries) | A0 V3-A | 46.1 | 46.4 | 590 | 5,903 |
| | A1 V3-AB | 62.5 | 80.1 | 1,401 | 5,903 |
| | A2 exhaustive | 81.1 | 107.6 | 3,017 | 5,903 |
| | A3 competitive-10 | **60.6 (−25 %)** | **75.9 (−29 %)** | 1,466 | 5,962 |
| | A4 competitive-24 | 80.4 (−1 %) | 106.3 (−1 %) | 2,403 | 5,962 |
| SCALE-DEV mixed 10 K × 64 | A2 exhaustive | 617.9 | 621.2 | 28,746 | 7,038 |
| | A3 competitive-10 | **540.7 (−13 %)** | **537.6 (−13 %)** | 9,510 | 7,238 |
| | A4 competitive-24 | 628.3 (+2 %) | 630.0 (+1 %) | 18,397 | 7,238 |
| SCALE-DEV ubiquitous 10 K × 64 | A2 exhaustive | 1,236.8 | 1,250.3 | 30,000 | 7,037 |
| | A3 competitive-10 | 1,213.3 (−2 %) | 1,224.3 (−2 %) | 24,864 | 7,237 |
| | A4 competitive-24 | 1,222.0 (−1 %) | 1,230.4 (−2 %) | 27,165 | 7,237 |

Interpretation, bounded to these measurements:

- Structural work falls by about half for A3 but latency falls by 13–29 % in two regimes and not at all in ubiquitous. The non-scoring stages (touched-document accumulation, acquisition, menu and pack) are not separately timed in this flight; they are the likely explanation for the smaller latency effect where touched fractions are high, but that is a hypothesis, not a measurement.
- A4 reduces work by about a quarter and does not reduce latency: the per-candidate saving is absorbed by the scheduler's top-k maintenance and by the larger scored set.
- Competitive arms add about 59 allocation calls per sweep on R23 and about 200 on SCALE-DEV (the per-query top-k vector and its growth). Retained workspace was not separately measured for these arms.
- Cold first-query samples are single observations per arm and carry no statistical weight; they are recorded, not interpreted.
- A3 and A4 delivery is outside the certificate and was not measured; the competitive arms return the scalar prefix of the evaluated set, so menus and packed evidence can differ from the exhaustive arm. No delivery claim is made.

## 6. Controls (directive section 7.4)

Seven control tests pass (`tests/v401b_controls.rs`): empty inventory, single candidate, inventory below k, identical records (ties), single-group varied counts, phrase coherence mix, a 300-document random corpus at 1–4 query groups, and a pruning-exercised exact check. Unsupported states are verified to fall back with declared status: tiered admission, additive entropy arm, and the adversarial envelope. The proven multiplier lies in `(2, 2.00001)`. StageTelemetry is 512 bytes with 8-byte alignment (the ceiling itself; measured, not inferred). The beta attachment identity-collision instrument is covered only by the identical-records tie control: it confirms identical records gain no advantage from envelope ordering, which is the property the directive requires.

Historical gates: golden verifier 7,120 checked, 0 mismatches. Existing suites: library unit tests 31, ACQ gates 11, entropy gates 5, historical parity 1 (7,200 checks), V3 math gates 6, all pass.

## 7. Source and canonical state

- Canonical GEN source: 25 files, identical per file to the Expedition 0 PRE manifest (`canonical_post_identity.json`). Unchanged.
- Isolated tree: 27-file identity recorded before patching; patch scripts applied in order (`patch_v4_01b.py`, `patch2_v4_01b_controls.py`, `patch3_v4_01b_guard.py`); combined diff `V4_01B_SOURCE_PATCH_V01.diff`. The patched historical path is byte-identical to the reference on the registered verifier output.
- No M_e index field, no normalization, no block skipping, no sparse winners, no V4-01A, no H19, no new eligibility or ranking formula, no neural computation, no promotion.

## 8. Unresolved items and exclusions

1. **Source references unresolved:** `art_fbba9edeb5442f68`, `art_ea46610edad7f13c` and `art_375298964d84a8c6` return `node not found` in the Library. The proof binds to source hashes and line numbers instead.
2. **Cardinality-tightened envelope:** not registered or used. Proof section 8 shows the tightening needs positional occupancy; no positional-free tightening exists.
3. **Delivery:** not evaluated under matched budgets (the competitive arms do not produce the exhaustive menu). Outside the certificate.
4. **Registered populations not run:** GEN-V02 (1,200 items) and G-E (144 items). No corpus path for them was verified this session.
5. **LONGPROSE acceptance:** the directive makes the 101 Python documentation sections usable "upon owner acceptance of the source". The owner's `owner go` was treated as acceptance for developmental use only. Please confirm; if not accepted, the LONGPROSE rows are excluded from the findings above (the SCALE-DEV and registered-population results do not depend on them).
6. **Refusals:** three queries are refused with `QueryTooLarge` on the groups-32 SCALE configurations, identically in all arms.
7. **Single host:** all timing is descriptive. No cross-host claim.

## 9. Hard stop

No V4-SCALE or Phase II work. The proof, measurements, certificate contract and receipts are returned for dual-scientist review. The certificate is a future V4-05 input, not a sufficiency judgement.
