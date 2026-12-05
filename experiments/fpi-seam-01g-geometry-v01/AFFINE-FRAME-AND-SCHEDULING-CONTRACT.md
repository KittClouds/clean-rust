# Affine Frame & Label-Free Scheduling Contract (`Gates 03, 04, & 05`)

- **Zero Solver Guarantee:** Frames `(t, B, B_inv)` (`36 B` deterministic descriptor) depend strictly on the `8` public operands `x` (`32 B` coordinate buffer). Zero feedback labels `y`, rule IDs, or coefficients are read.
- **Buffered Non-Streaming Boundary:** Policies `G01, G02, G03, G07, G08, G09` inspect the complete `8`-operand geometry (and `G03/G05/G07` additionally reorder emission into `(0, e0, e1, e2, e3, r1, r2, r3)` before emitting event 0). **Buffered scheduled acquisition is explicitly distinct from streaming-online execution.**
- **10 Principal Roster Arms (`G00–G09`):** Unnormalized raw (`G00`, `G01`), Lex frame (`G02` orig order, `G03` canonical first), Arrival frame (`G04` orig order, `G05` canonical first), Fixed Scramble (`G06`), `4` fixed axis permutations (`G07_p0..p3`, `G07_FIXED_PERMS`), Prelocked shuffled unit order (`G08`, `G08_SHUFFLE_ORDER`), and Exact Canonical Reference (`G09`).
