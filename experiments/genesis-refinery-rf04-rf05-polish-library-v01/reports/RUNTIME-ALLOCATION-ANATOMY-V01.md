# REFINERY III · Runtime allocation anatomy

## SCALE100K build and serving

The raw-exact W1-H / IDX-P1 construction reported 3,502,983 gross allocator calls, 3,218,275,510 bytes cumulatively requested, 137,391,073 bytes live above the pre-build baseline after construction, and a 431,903,762-byte peak above baseline. Construction took 4.593 seconds in the recorded run. These are allocator-instrumented bytes, not process private memory.

The artifact write/sync took 4.801 seconds in that run. The measured source-input-adjusted live total after snapshot writing was 137,558,581 bytes. A separate query workspace retained 4,367,316 bytes while in use and 145,724 bytes after drop. This workspace result is a harness observation, not a public API guarantee.

Exact-capacity compaction reduced measured component capacity from 165,394,677 to 145,754,445 bytes in the raw serving state, a 19,640,232-byte reduction. The A1-P treatment reduced the comparable compacted serving capacity to 126,525,227 bytes.

## Process memory and mapped activation

In the six-block SCALE100K query comparison, post-query private bytes had medians of 212,238,336 for raw C0 and 179,494,912 for A1-P. Working set medians were 206,772,224 and 173,641,728 bytes. These process counters do not equal allocator-live bytes.

The three-run mapped activation comparison measured median private memory after open of 252,903,424 bytes for C0 and 259,055,616 for A1-P. In the matched byte-buffer path, the private-memory peak during open was 535,832,576 and 542,318,592 bytes. Mapping avoided about 270 MiB of transient private peak in this fixture. After querying, the process settled near the same owned-state range as the byte-buffer path.

The engine reports no complete per-field reconciliation between process private bytes, allocator-live bytes, mapped residency and operating-system page cache. That gap remains unattributed; these quantities are not interchangeable.

## Practical interpretation

The large transient activation buffer is avoidable for this open path. The owned serving state remains substantial. A1-P lowers retained serving allocation but costs query latency. Neither result establishes a universal memory floor or lifecycle advantage.

## Evidence

Primary measurements: measurements/scale100k-c0-r02.json and measurements/scale100k-native-a1p-paired-summary-v02.json. Mapped comparison: measurements/mapped-open-comparison-v02.json.
