# IG-01M bounded-storage remedy and synthetic gate

**Disposition:** The local bounded-storage remedy is implemented and its synthetic control suite passes on the isolated diagnostic source copy. This is a bounded engineering result, not a full IG-01M campaign pass.

## Storage design

The original failure mode was unbounded build/temp growth on the system volume. The remedy puts all compiler target, Cargo cache, and temporary writes on a dedicated build volume, with diagnostic outputs on a second dedicated volume. Both are dynamic VHDX files with explicit maximum capacities and NTFS filesystems; the volume capacity, not the sampled disk monitor, is the hard write ceiling.

| Volume | Purpose | Maximum virtual capacity | Observed filesystem size |
| --- | --- | ---: | ---: |
| `G:` `GENIG01M_BUILD` | `CARGO_TARGET_DIR`, Cargo home, temp | 6.5 GiB / 6,979,321,856 bytes | 6,961,491,968 bytes |
| `H:` `GENIG01M_OUTPUT` | diagnostic output and resource receipts | 768 MiB / 805,306,368 bytes | 788,459,520 bytes |

Combined virtual capacity is 7.25 GiB / 7,784,628,224 bytes, leaving 0.75 GiB under the 8 GiB temporary-disk ceiling for VHDX metadata and small repository receipts. The separate process-tree Job Object limit is 4 GiB. The supervised elapsed-time ceiling is 5,400 seconds.

The non-destructive `-CheckOnly` readback passed. It verified the expected volume labels, NTFS/fixed-volume properties, partition bounds, and capacity limits. `Get-VHD` metadata inspection was unavailable from the non-elevated session, so the check does not claim privileged VHD metadata verification; the storage ceilings are independently enforced by the attached filesystem capacities. Do not use or resize the adjacent `camp-iv-ig01m-20261204-a002` I:/J: attempt as part of this remedy.

## Synthetic measurement controls

The final bounded run passed 12 controls: 9 library controls, 1 allocator integration control, and 2 persistence/source-binding controls. The gate includes the actual high-level retrieval call, which emits ordered diagnostic access events that reconcile with native counters. The allocator test includes known allocation-positive and allocation-free controls, plus reallocation/free accounting. Durable output is written, flushed, synced, reopened, and compared exactly; a deliberately mismatched source identity is rejected.

The first compiler failure and first malformed P2 restart fixture are retained, not overwritten. After their isolated repairs, an 11-control pass was followed by the final 12-control pass. The append-only resource ledger records all five invocations, effective memory and disk ceilings, wall time, process-tree commit, and sampled disk growth.

Across the five invocations: cumulative supervised wall time was 242.71 seconds; peak observed process-tree commit was 468,946,944 bytes; maximum sampled disk growth was 2,258,417,039 bytes. In the final 12-control pass alone, peak process-tree commit was 367,427,584 bytes and sampled disk growth was 2,258,417,039 bytes. The 4 GiB process-tree cap was read back from the Windows Job Object on each run. The sampled disk stop is supplementary; fixed-capacity volumes enforce the hard disk bound.

## Scope and handoff

No SCALE100K, LONGPROSE, golden population, or developmental corpus query was run. The result qualifies only the tested synthetic instrumentation and storage controls on this diagnostic copy. It does not establish corpus-level performance or mechanism utility.

The adjacent A002 attempt was found in `m_qc_in_progress`, with its own I:/J: volumes and source copy. It was not read for protected data, modified, or superseded. Keep its execution lineage separate. Before any corpus work, designate one authoritative source/attempt so two copies do not produce ambiguous evidence.

Evidence files:

- `IG01M-MQ-CONTROL-MATRIX-V01.json`
- `IG01M-MQ-EXECUTION-RECEIPT-V01.json`
- `IG01M-DIAGNOSTIC-SOURCE-INVENTORY-V01.json`
- `IG01M-RESOURCE-LEDGER-20261204.jsonl`
