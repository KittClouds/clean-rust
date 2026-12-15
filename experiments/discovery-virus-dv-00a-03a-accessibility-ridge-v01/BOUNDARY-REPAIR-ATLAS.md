# Boundary Repair Atlas (`P5`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json` (`p5_boundary_repair_audit`), `HYPOTHESIS-DISPOSITION.json`

## 1. Bounded Non-Recursive Repair Design

Inspired by Shen et al. (2021), `P5` applies single-step bounded edits (`expand_left_1..2`, `expand_right_1..2`, `contract_left_1`, `contract_right_1`, `shift_±1`, `recombine_endpoints` via sorted `partition_point` within `1..=6` tokens and same sentence) around seed spans, gated by `BF3` compatibility without recursive chaining or longest-span greedy suppression.

## 2. Measured `P5_REPAIR_ON_P0` Audit (`AR-H04: NOT_SUPPORTED`)

| Metric | `R5_EXPOSED` (`P5_REPAIR_ON_P0`) | `AR_FRESH` (`p5_boundary_repair_audit`) |
|---|---:|---:|
| Partial-to-exact recovered | `0` | **`0`** |
| Expand/shift/recombine-to-exact recovered | `0` | **`0`** |
| Total non-P0 repaired proposals generated | `280` | `68` |
| Newly introduced false alternatives | `280` | **`68`** |
| Duplicates eliminated | — | **`1,584`** |
| Leave-one-out impact (`P6_FULL` vs `P6_LOO_NO_REPAIR`) | `0` (`320` vs `320`) | **`0` (`930` vs `930`)** |

## 3. Explanation & Disposition

Even though `80` `R5_EXPOSED` misses possessed partial `P0` overlaps (`START_MISSING`/`END_MISSING`), isolated `P0` slot matches on unseen text often fall outside or straddle adjacent non-entity phrases rather than clean `-1..+2` boundary offsets scoring above `-4.5` under `BF3`. Meanwhile, in `P6_UNION`, `BF5` and `G1_SHAPE` already expose those exact boundaries directly, leaving `P5` completely redundant (`P6_LOO_NO_REPAIR` ties `P6_UNION_FULL` at identical `930/960` accessible entities). **`AR-H04` is classified `NOT_SUPPORTED`.**
