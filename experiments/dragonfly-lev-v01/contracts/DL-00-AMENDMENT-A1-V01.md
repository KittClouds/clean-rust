# DL-00 · Amendment A1: performance thresholds, Dragonfly III

**Directive:** DRAGONFLY-III-DL-01-V01 · **Campaign:** dragonfly-lev-v01 · **Date:** 2026-12-06
**Amends:** DL-00 section 13 only. Sections 1–12 and 14–17 are unchanged.
**Status:** written after calibration 02 and before the authoritative screen. The values below are the ones compiled into the harness as `A1_*` constants. They are not revised after the screen runs. The frozen harness hash is recorded in section 7 at the freeze step, before any screen.

## 1. Basis

- Calibration receipt: `receipts/DL-CALIBRATION-02.json`, SHA-256 `213D71EEF8DB363FAC67595E5CBE86776D7CC5213A3269B35A0F02D93F4F7AA1`.
- Calibration source: `harness/src/main.rs`, SHA-256 `82748649BAE39C5DE8BBB7A3658E5CF9E32FD3856633BAAD42B2F83375DCEC3B`. Its modification time (20:14:58) precedes the receipt (20:18:10), so the calibration ran on this source.
- The calibration run evaluated no gate. Its receipt says so.
- `DL-CALIBRATION-01.json` was taken before the verdict cache was added. It is superseded and is not used for any threshold. Its 55.021 s still counts toward the budget.

Calibration medians and the spread of the timed samples (max divided by min):

| Metric | Median | Sample spread |
|---|---:|---:|
| PF-A2 kernel throughput | 17.49 M transitions/s | 1.06 (7 samples) |
| W0 latency (25k, radius 1) | 1619.7 µs/query | 1.25 (7 passes) |
| W1 latency (25k, radius 2, rare and no-match) | 4681.1 µs/query | 1.04 (7 passes) |
| W4 latency (200k, 5 samples) | 3809.3 µs/query | 1.08 (5 passes) |
| PF-B1 pruned / unpruned scan ratio | 0.234 | (medians 0.335 s / 1.432 s) |
| PF-B3 dirty / base ratio (W3 vs W0) | 1.49 | reported only |

## 2. Frozen thresholds

| ID | Metric | Frozen rule | Frozen value |
|---|---|---|---|
| PF-A1 | Heap allocations per kernel and byte transition | Exactly zero | 0 and 0 |
| PF-A2 | Kernel throughput, median of 7 after 3 warm-ups | Two thirds of the calibrated median, rounded down to 0.1 M/s. This allows about 1.5× the time per transition. | ≥ 11,600,000 transitions/s |
| PF-B1 | Pruned integrated search, divided by the unpruned full-dictionary scan on the same queries | A fixed bound: pruning at least halves integrated search time. This is a round value, not derived from calibration. | ≤ 0.50 |
| PF-B2 W0 | Query latency, median of 7 after 3 warm-ups | 1.5 times the calibrated median, rounded up to 100 µs | ≤ 2,500 µs/query |
| PF-B2 W1 | Query latency, median of 7 after 3 warm-ups | 1.5 times the calibrated median, rounded up to 100 µs | ≤ 7,100 µs/query |
| PF-B3 | Dirty-buffer cost ratio | Reported only, as §13 requires. No threshold. | none |
| PF-B3-correct | W3 dirty-buffer results checked against the logical model | Exactly zero mismatches and zero incomplete | 0 and 0 |
| PF-B4 | W4 latency, median of 5 | 1.5 times the calibrated median, rounded up to 100 µs | ≤ 5,800 µs/query |
| CORRECTNESS | Reference scan checks on W0, W1 and W2 | Exactly zero mismatches and zero incomplete | 0 and 0 |

## 3. Rationale, fixed before the screen

1. DL-00 section 13 names no absolute targets, and the owner has supplied none. These thresholds are regression bounds calibrated to this machine. They are not production targets and must not be cited as such.
2. The latency ceilings and the throughput floor each allow about a 50% time regression. The largest spread inside one calibration run is 1.25 (W0). A 1.5 headroom clears that spread. Calibration was one run, so variance across sessions is not measured. This is disclosed.
3. The PF-B1 bound is not calibrated. It is stated now so that it cannot be chosen after a screen result. The calibrated ratio of 0.234 passes it with margin.
4. PF-B3 has no threshold because §13 requires it to be reported as a measured ratio. Its correctness is still gated (PF-B3-correct), because a fast but wrong dirty buffer is a correctness defect under §14.
5. No threshold may be lowered after an unfavourable result. A failed gate is reported as a failure. The single permitted correction does not change these values.

## 4. Measurement conditions as frozen

- Kernel (PF-A2): 3 warm-ups, 7 timed samples, median.
- PF-B2 W0, W1, W2 and W3: 3 warm-ups, 7 timed samples, median.
- PF-B4 W4: no warm-up, 5 timed samples, median. §13 names no warm-up for PF-B4. A warm-up pass over 200k keys would double the query cost. The median absorbs one cold first pass. Calibration used the same setting, so the two runs are comparable. This is disclosed.
- Latency samples time only query work. Setup inside a measured run (dictionary builds, the dirty build, query generation) counts toward the aggregate wall-clock. The receipt reports that total.
- PF-B1 compares the pruned search with the unpruned full-dictionary scan on the same queries and outputs, as implemented by `compare_with_scan`.

## 5. Comparison references

- Full-dictionary scan with the independent reference distance. Implemented. Used for PF-B1.
- Legacy first-character comparator (§13). Not implemented in the harness, and not exercised in this screen. §16 treats an unexercised optional comparison as not a failed mandatory gate. This is disclosed. Alex admission is verified by the profile unit tests and the Alex cross-check in `tests/oracle.rs`.

## 6. Budget and correction policy

- Measurement budget: 900 s of aggregate monotonic wall-clock (15 minutes).
- Calibration 01: 55.021 s, superseded, counted.
- Calibration 02: 46.272 s, counted.
- Remaining at this amendment: 798.707 s, for the screen and at most one correction.
- The authoritative screen includes W4 at 200k, which is the final confirmation in this run. A separate confirmation run is needed only after a correction.
- A correction is one isolated mechanism, its correctness checks, and a re-measurement of the affected workload only. Its receipt is recorded alongside the failed screen receipt, which is never overwritten.

## 7. Harness freeze

- Calibration source SHA-256: `82748649BAE39C5DE8BBB7A3658E5CF9E32FD3856633BAAD42B2F83375DCEC3B`.
- Frozen source (`A1_FROZEN = true`, constants as in section 2): SHA-256 `D17A74AAF8DFC4113BBEFCE1A9433F2F7E316199BAC0DB83EC220CEBF815BCA8`, recorded before the screen.
- Verified by diff against the saved calibration copy: the frozen source differs only in `A1_FROZEN` and the five `A1_*` constants.
