# REFINERY III · GE-05 inheritance

## Measured facts to carry forward

- The GNRF v1 SCALE100K fixture is 282,103,911 bytes; 90.71% is query-state JSON. Open rebuilds owned runtime structures and made zero source-builder calls in measured opens.
- In the matched raw/A1-P comparison, the same artifact and exact results were used. A1-P lowered adjusted live bytes by 19,198,066 bytes and post-query private memory by about 31.2 MiB, while query p50/p95/p99 increased by approximately 30.6%/59.8%/45.8%.
- Mapped open avoided about 270 MiB of temporary private peak versus a whole-file byte buffer on a warm cache, with an estimated prehash-plus-open cost 3.8% to 9.9% higher. It did not keep serving state mapped.
- Exact-capacity compaction reduced measured SCALE100K capacity by 19.64 MB in C0; smaller fixture savings were 67.9 KB and 147.8 KB.

## Questions left for GE-05

Measure cold and warm activation with a defined storage protocol; bind expected whole-artifact identity to the exact stable bytes consumed; compare source build/write and reopen over repeated reuse counts; measure allocator-live, process commit, working set, mapped residency and logical I/O independently; hold old and new readers during replacement; test interruption and retry; and observe release and reclamation with independent workspaces.

The exact identity/race behavior, atomic publication, simultaneous reader economics and lifecycle reclamation were not qualified here. A1-P should be included only as an explicitly memory-specialized profile if the host's latency budget allows it. Keep raw C0 as the general-purpose baseline until matched host-level evidence changes that choice.

This is inheritance, not GE-05 execution or Memory Ascent integration authority.
