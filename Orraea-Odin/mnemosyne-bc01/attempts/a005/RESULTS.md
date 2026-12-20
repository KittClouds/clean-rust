# MNEMOSYNE BC-01 a005

**Disposition:** partial engineering attempt; proposed / `HOLD`.

- 34/34 package tests passed, including 24 inherited a001–a004 tests.
- HMM K=2/4/8/16 ran 1,000 steps each with zero interval containment violations and maximum width 6 Q40 units.
- d=32/rank=8 curvature enclosed all reference gains; rank 8 bounded 224/256 queries versus 0/256 at rank 0; zero bound violations.
- ALT matched Dijkstra on 200 queries over 1,024 nodes and 3,968 directed edges; 10,013 settled nodes, zero heuristic admissibility violations.
- Fiber integration covered 8 generations, 2,048 records, and 50 cross-generation retractions, including 25 curvature targets. Exact replay/reopen parity, cluster read isolation, sidecar tamper refusal, and orphan-tail recovery passed.
- Warm HMM, curvature, ALT, and fiber queries recorded zero allocations; tests reported zero leaks and bad frees. Two canonical bench runs were byte-identical.

**A5-G6 is partial.** The inherited a004 C1–C5 crash tests and a005 sidecar recovery controls passed, but crash injection at the combined WAL-plus-sidecar commit boundary was not completed.

**Wire limit:** `fiber_v2.events` is a checksummed companion because the frozen a004 payload is 24 bytes. Its root is not committed into the a007 envelope or `cold_H.bin` root. **Routing limit:** ALT cost uses caller-supplied `base_cost`; radius controls tick validity only. Qualification remains `HOLD`.

Receipt SHA-256: 
7a53a76898d0547fe7fb67615be1a3d9249ab8e65a70d6f685ec292789362ffe
Source manifest SHA-256: 
45e4ca1b99b369b23430896409127690adae44229b9a4f2dd93ffc3ef6a15a53
G0 rows independently verified: 
203
Prior binaries independently verified: 7