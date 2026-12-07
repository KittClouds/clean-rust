# REFINERY III · Scrooge exact-capacity transfer

## Result

The compaction treatment transfers to native W1-H / IDX-P1 for the measured populations. Query digests, artifact SHA-256 values and fresh-open results matched exactly. Compaction changes capacity, not logical records or serialized bytes.

| Population | Docs | Capacity saved | Compaction median | Query p50 raw → compacted | Open median raw → compacted |
|---|---:|---:|---:|---:|---:|
| S01 | 150 | 67,868 B | 475.6 µs | 12.8 → 12.0 µs | 3.885 → 5.094 ms |
| LONGPROSE | 101 | 147,776 B | 718 µs | 126.9 → 144.5 µs | 15.444 → 14.231 ms |

Each summary uses three alternating paired blocks. S01 ran 100 repeats of the frozen Q01. LONGPROSE ran 36 queries with five repeats each. The initial S01 exploratory run used a broader query schedule and is retained separately; it is not used for the corrected paired estimate.

The SCALE100K native anatomy provides the larger absolute result: exact-capacity compaction saved 19,640,232 bytes in the raw state. These findings support retaining the additive compaction treatment where construction cost and lifecycle measurements justify it. Small-corpus timing changes are mixed and should not be interpreted as a speedup.

## Evidence and boundary

Machine-readable paired result: measurements/scrooge-capacity-transfer-v01.json. SCALE100K source: measurements/scale100k-c0-r02.json. This does not establish that every workload benefits, nor does compaction change GNRF v1 artifact size.
