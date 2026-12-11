# PULSE-OPERATING-ENVELOPE-QUALIFIED-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06

**Status: qualified research envelope. Not approved production requirements.** This document states what the campaign's evidence covers for the retained policy P0. It does not set production limits. Production owners have not reviewed it. It supersedes nothing in `PULSE-PRODUCTION-ENVELOPE-V01.md`, which remains the PU-00 statement of research limits. Where the two differ, this document states what was measured.

## 1. Qualified for the retained policy (P0)

| Item | Qualified range | Evidence |
|---|---|---|
| Policy | P0 inherited: fixed buffer threshold of 10,000 adds; deletes ratio 0.30; production compaction (floor 4,096 bytes, dead strictly more than half) | `PULSE-POLICY-SELECTION-V01.md` |
| Container | `IncrementalFstSet`, single-threaded | Screening and confirmation matrices |
| Base size | 50,000 and 200,000 keys | 144 screening cells; 36 confirmation cells per policy |
| Key alphabet and length | Lowercase ASCII, 8 to 16 bytes | Harness generator (`PULSE-PRODUCTION-ENVELOPE-V01.md` section 2) |
| Workloads | W0 to W5 as defined in the harness | Screening atlas |
| Correctness | Every verify pass is `ok`: 144 of 144 screening P0–P3 passes, 144 of 144 confirmation passes, and 36 of 36 for each sensitivity arm. No fault and no failed rebuild | Confirmation summary; atlas section 1 |
| Resource (research ceiling) | No cell at or above 2 GiB sampled peak working set. Maximum sampled peak 165.9 MB on confirmation seeds and 166.6 MB across the resource-boundary runs | `PULSE-CONFIRMATION-SUMMARY-V01.json`; `PULSE-RESOURCE-BOUNDARY-RECEIPTS-V01.json` |
| Responsiveness (relative) | P0 is the reference. The gate is relative to P0 and P0 passes by construction | `PULSE-POLICY-SELECTION-V01.md` section 3 |

## 2. Observed absolute latency for the retained policy

These values are reported, not gated. Each is a median over seeds of the per-cell maximum single operation, from the timing pass.

| Base | Workloads with large maxima (P0) | Range |
|---|---|---|
| 50,000 | W0 268 ms, W2 231 ms, W5 158 ms, W3 104 ms | W1 and W4 under 0.3 ms |
| 200,000 | W0 1,131 ms, W5 767 ms, W3 604 ms, W2 554 ms, W4 345 ms | W1 0.38 ms |

Operations at base 200,000 can stall for over a second under P0. These are rebuild pauses. No absolute production limit has been set against them.

## 3. Not qualified

- **Bulk operations:** `bulk_insert` and `finish_bulk_operations_and_rebuild_if_needed` under the candidate parameters. Not run.
- **Concurrency:** no concurrent readers or writers. The harness is single-threaded.
- **Persistence and recovery:** checkpoint and restore under the policy. Not in the campaign.
- **Failure paths:** only injected rebuild failure in the controls. Refusal at a small arena limit, bulk refusal after partial application, failed finish, and retry under the policy were not run.
- **Sizes:** bases above 200,000; million-key workloads; allocations approaching 4 GiB.
- **Key shapes:** keys longer than 16 bytes, non-lowercase alphabets, and key distributions other than the campaign generators.
- **Container:** `IncrementalFstMap` (replication not run).
- **Other policies:** P1, P2 and P3 are not qualified for use. P1 with deletes ratio 0.15, and the compaction variants, are sensitivity arms and are not selectable.
- **Adaptive policy:** P5 was not built. Its gate was not opened (`P5_NOT_REQUIRED`).
- **Wall-clock compaction cost:** not measured. Byte counts are the only compaction cost recorded.
- **Hardware:** all timings are from one Windows x86_64 MSVC machine, single runs per cell.
- **Toolchain:** rustc and cargo 1.96.0 were used. The repository has no toolchain pin at the time of this campaign.

## 4. Residual operating risks

- **Pending residue.** At the production deletes ratio, workload W5 leaves about 80,000 tombstones pending at base 200,000. The rule does not bound this. The count does not fall monotonically with the ratio (8,802 at 0.15, 80,000 at 0.30, 20,000 at 0.45). Negative-data ledger N-04 and N-12.
- **Retained capacity.** Data capacity is not released after a rebuild. At ratio 0.45 the largest capacity was 3.8 MB against a largest live length of 240 KB (about 16 times). Ledger N-11.
- **Large pauses.** Section 2 above.
- **Byte totals.** The W2 base-50,000 byte totals under ratio 0.15 are provisional (`PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md`).

## 5. Conditions for use of this envelope

1. Use only inside the qualified ranges in section 1.
2. Any change of policy, threshold, ratio or compaction rule requires re-qualification, including the work and latency measures.
3. Treat the pending residue and rebuild pauses as operating facts, and decide on them explicitly before adoption.
4. Bulk, concurrent, persistent and failure-path use are not covered by this envelope. They need separate qualification, which the First Flight commission (`LEXICON-CHRYSALIS-FIRST-FLIGHT-V01`) is to address.
