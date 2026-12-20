# MNEMOSYNE BC-01 a006

**Disposition:** completed engineering attempt; proposed / `HOLD`.

- **Build and inherited suite:** Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01`, bounds checks on. Two separate full test builds each passed 49/49; the canonical final binary also replayed 49/49. The inherited a001–a005 suite contributes 34 checks. Test runner reported zero failures, leaks, or bad frees.
- **Unified v2 wire:** v1 fixed records remain supported; v2 variable records use the flagged MWAL/Cold-H framing and the a009-compatible chunk digest `SHA-256(chunk_header[0:24] || payload)`. Tests cover tamper refusal. No unbound fiber sidecar is created.
- **Continuation replay:** 8 generations, 2,048 records, 4 clusters, 50 cross-generation retractions and 67 as-of cursors passed replay parity with zero mismatches or hindsight leaks. Cross-stratum combination is refused.
- **HMM and curvature:** K=2/4/8/16, 1,000-step streams passed containment with zero overflow and a maximum observed width of 6 Q40 units. The d=32/r=8 fixture kept at least 80/100 in-distribution queries on the hot certificate; all 24 orthogonal OOD axes requested unified Cold-H reconstitution and remained fail-closed. Gain-bound violations: zero.
- **Lawvere-ALT and KAIROS:** 200 queries on 1,024 nodes and 3,968 directed edges matched Dijkstra with zero distance or admissibility mismatches; landmark routing settled at least five times fewer nodes. Tick staleness and action-denial/reconstitution controls passed.
- **Crash and memory controls:** C1–C5, midstream WAL corruption, and tampered post-rename seals passed fail-closed checks. The tested hot paths recorded zero warm allocations, leaks, and bad frees.
- **Determinism:** the two independently generated functional receipt JSON files are byte-identical. Timings are isolated in `A006-TIMING-SIDECAR.json`.

**Implementation limit:** reopening the store validates and loads sealed generation records into a fixed-capacity in-memory slab. Query-time reconstitution uses validated resident records; this does not establish per-query positional Cold-H reads or cold-storage throughput. Results are engineering and synthetic-control evidence only; qualification remains `HOLD`.

Receipt SHA-256: 0b1837fec0051519b99f35386614b795520c89cd6d46552efcede1bd54f666a9  
Source manifest SHA-256: 19b8c982918e4a7d5844787c4f3edbcfcefc1d1ddb1d4d106e7f5a53a43379e6  
G0 frozen rows reverified before and after execution: 211