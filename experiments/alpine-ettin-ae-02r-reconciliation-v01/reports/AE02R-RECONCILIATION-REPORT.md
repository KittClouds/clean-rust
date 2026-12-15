# AE-02R: targeted scientific reconciliation of AE-02

Date: 2026-12-07. Authority: proposed evidence. Qualification: HOLD.
Review: one AI agent. No human or independent scientific review has happened.
This is a reconciliation of existing artifacts. It was not preregistered.
AE02-CONFIRM was not generated, opened, hashed or read.

## Summary

AE-02's exact reference is correct. Its continuity evidence was not what its labels said.

| Question | Result |
|---|---|
| Predecessor integrity | Intact: AE-01 53/53, AE-02A 18/18 and 15/15 Library hashes match; AE-02 tree unchanged after all reconciliation runs |
| Exact posterior | Independently reproduced on 5,460/5,460 episodes (max probability difference 1.1e-16) and 13,634 small worlds |
| FX0 "ambiguous L2" failure | Not ambiguity. FX0 lacks the cross-verb exclusivity prior |
| Cold continuity (CR0–CR3) | Historical arms were mislabelled. Re-run with correct arms: only the complete bundle (CR3) is equivalent |
| Replay integrity | The H3 host treats identical replays as fresh confirmation |
| Economics | Still provisional (host CPU 15–18 %) |

## R0 — integrity and information authority

- Hash attestations and Library-registered hashes match (`receipts/R0-INTEGRITY-RECEIPT.json`).
- Static audit: no model method reads `evaluator_only`, targets or parser hints.
- Splits train/dev/select/stress hold 3000/1000/1000/460 episodes with no shared skeleton, vocabulary, nonce verb or episode id.
- Verb position carries a weak association with primitive identity (primitives only, Cramér's V < 0.06). The strong raw association is composite verbs always sitting at index 0 in L1.
- Locator `note_fb61480fd6a94d5d` is a typo. The note is `note_fb61480fd6a945d5`.
- Freeze order: contracts 16:23, precommitment 16:29:16, first checkpoints 16:35:41. `equivariant_organ.py` was written at 16:38, after flat-model checkpoints that had exposed the SELECT L1 `Clear(2)` failure. **C7 results are development results on an already-exposed selection population.** Timestamps do not prove cause. `functional_factorial.py` and the verifier were also edited after results (17:17, 17:19).
- Denominators: FX0 L0 516 = 1.0, L1 200 = 1.0, L2 with all-lawful support 67 = 1.0, L2 including withheld support 100 = 0.75. C7 (FX1, seed 20261207): 0.8806 on 67, 0.67 on 100.

## R1 — continuity

### What AE-02 actually measured
- Its "CR0" was a zero state, not an uninterrupted process. There was no uninterrupted arm.
- Its "CR2" was a rolled and corrupted memory, not execution plus developmental state. The reported 0.40 and 0.20 are corruption controls.
- The signed capsule held only two norms. The state itself sat in an unauthenticated file.
- The delay "distractors" were CONFLICT/SHAM events, which are filtered out before any update. They were not delayed feedback.
- Horizon updates touched only other verbs' keyed slots, so retention was guaranteed by construction.
- The developmental-necessity inputs `d_A`, `d_B` were hand-assigned.

### Re-run (frozen H3_SEAM, 3 seeds, 120 tasks, process killed after step 3, real delayed feedback pending)

Trajectory mismatches against the uninterrupted arm (task × step), by feedback delay D:

| Arm | D=0 | D=1 | D=2 | D=4 | D=8 |
|---|---|---|---|---|---|
| CR3 complete bundle | 0/1800 | 0/2160 | 0/2520 | 0/3240 | 0/4680 |
| CR2 execution + developmental, no pending queue | 0/1800 | 12/2160 | 1619/2520 | 2064/3240 | 2065/4680 |
| CR1 execution only | 1239/1800 | 1203/2160 | 2172/2520 | 2563/3240 | 2551/4680 |
| control: stale developmental state | 1157/1800 | 1124/2160 | 1095/2520 | 1005/3240 | 1070/4680 |

CR3 restores both states bit-for-bit. CR1 keeps newly acquired competence but loses retention of earlier verbs (all-correct task rate about 0.12–0.16 against 0.93 uninterrupted): developmental state is needed for future learning even when present execution looks equal. 15/15 tamper cases were rejected.

A first run of this instrument reported 100 % mismatch for every arm. The cause was a tuple-versus-list comparison in the new harness, fixed before the numbers above.

## R2 — experience integrity (same verb, horizons to 32)

| Condition | Observation |
|---|---|
| Identical replay | Accuracy flat at 0.994; state moves (L2 2.5 → 6.2) and trust climbs 0.58 → 1.00. **Confidence is manufactured from repetition** |
| Entailed / independent corroboration | Accuracy → 1.0, trust → 1.0; not distinguishable from replay in `d` |
| Correlated noise replay | 0.997 after 1, 0.156 after 4 |
| Independent noise | 0.992 → 0.186 |
| Alternating conflict | 0.983 / 1.0 / 0.947 |
| Semantic change | New truth 0.05 after 1 observation, 0.98 after 4, 1.0 after 32 |
| Internal ticks | No state change (correct) |
| Authorized change vs unannounced drift | Identical input to this host, so indistinguishable by construction |

## R3 — exact inference

- `expected_world_states` in the AE-02 populations were produced by ExactS0v2 itself (`population_gen.rs::solve_episode_fields`). The historical "2460/2460" agreement was circular.
- An independent Python solver (source-coordinate denotations, no shared code) reproduces ExactS0v2's full posterior on all 5,460 episodes, 512 one-observation worlds with unknown cells, and 13,122 two-observation worlds.
- Breaking the circularity: on all 5,044 episodes where truth is defined, the hidden program's result lies in the set and is the unique mode. All 60 noisy composites included; there the set has 10 members although the true world holds nearly all the mass, so exact-set and point accuracy are different measures.
- **FX0 reconciliation.** All 25 FX0 failures have a one-member exact set. Removing the rule that distinct verbs are distinct primitives makes every one of those sets two-member. FX0 decodes verbs independently, so it cannot deduce a withheld verb by elimination.

### Defects and limits found in the reference (defaults unaffected)
- Contradictory lawful evidence and out-of-grammar evidence both return an empty set with no flag. `conflict_flag` is set only by the CONFLICT authority label.
- `UniformOverPrograms` does not weight by program count. It counts breadth-first edges (1,170 against 11.7 billion programs; total variation 0.49). The MAP answer on the 60 noisy composites is unchanged.
- With `correlation_rho > 0`, a later observation with the same instruction and input is discounted even when its outcome disagrees.
- With `rho = 0` (the default), fresh event ids multiply identical noisy evidence. Only a repeated event id is deduplicated.
- Under a search cap of 24 or 60 the MAP answer is wrong on 60/60 noisy composites; the budget flag and abstention are raised correctly.

## R4 — economics (PROVISIONAL, busy host)

| Operation | Median | p95 |
|---|---|---|
| ExactS0v2, one request, in process | 0.035 ms | 1.06 ms |
| C7 CPU, one request, end to end | 5.2 ms | 6.0 ms |
| C7 CPU, batch 64 (per episode) | 2.3 ms | — |
| C7 GPU, one request | 18.0 ms | 22.2 ms |
| H3 update CPU, one / batch 64 per episode | 1.34 / 0.032 ms | 1.70 ms |
| State serialise / restore (32.8 KB) | 0.27 / 0.50 ms | |
| Fresh process to restored state | 3.9 s | |

AE-02's "0.21 ms per episode" for C7 was a batch-amortised model pass. It is not comparable with a request latency. On this task the exact solver is far cheaper than the learned organ. Per-model fit time was not recorded by AE-02 and cannot be recovered.

## Entry decision for AE-03

No information-authority violation and no predecessor-integrity failure were found. The continuity defect is identified and its corrected instrument is in `src/r1r2_continuity.py`. **AE-03 open development may proceed.** Carried forward:

1. Do not cite AE-02's CR0/CR2 numbers or its trust-history evidence as continuity or acquired trust.
2. Never label a reference's own output as independent ground truth.
3. Replays must be deduplicated by content, not only by event id.
4. Joint constraints between functions are information; per-item decoders throw it away.
5. No custodian and no quiet host exist. Confirmation and economics remain open.

## Reproduce

```
set PYTHONDONTWRITEBYTECODE=1
python src/r0_integrity.py
python src/r1r2_continuity.py
cargo build --release --manifest-path s0probe/Cargo.toml
s0probe/target/release/ae02r-s0probe <split.jsonl> D:/Kinetic-Kammi/Research-Banks/AE-02R/s0probe_<split>.jsonl
python src/r3_independent.py
python src/r3_semantics.py
python src/r3_fx0.py
python src/r4_economics.py
```
