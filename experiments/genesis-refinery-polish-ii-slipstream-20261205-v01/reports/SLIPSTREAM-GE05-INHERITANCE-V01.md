# Slipstream GE-05 inheritance V01

## Measured observations

- Dense and windowed workspaces were measured with allocator-live and peak-live probes on S01, synthetic 10K, 100K, and 1M populations.
- One/two/four/eight windowed workspaces were measured for concurrent allocation; query execution itself was not concurrent.
- Default query timings exclude source acquisition and use reused workspaces. Opt-in complete touched-inventory timings are separate.
- The owner-approved Job Object commit cap was active and read back for each supervised command. Filesystem growth and diagnostic-output limits were sampled.

## GE-05 responsibilities still open

Measure actual concurrent query throughput, thread scheduling and contention, independent reader create/reuse/drop under execution, shared immutable serving-state costs, workspace release and allocator reclamation, generation coexistence, source resolution, complete end-to-end request cost, cold and warm activation, crash/interruption recovery, and persistent artifact size. Add hardware cache counters only where legitimate instrumentation is available. Distinguish any future measured process memory from allocator-live and Job Object commit.

Do not infer these results from the Slipstream allocation ladder or sequential timings. No lifecycle architecture or persistent host behavior was implemented under this attempt.
