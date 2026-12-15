# THIST-GF01-ATTEMPT-LEDGER-V01

Every attempt keeps its own identity. Nothing listed here was overwritten to make a later run look clean. Library attempt numbers are in the last column.

| Attempt | Stage | Status | Detail | Library |
|---|---|---|---|---|
| a001 | T00 census + First Breath contract + evaluation lock | completed | 11 generations, 16,960 rows, all digests pass; lock frozen before fitting | a001 |
| A-RUN-01 | Runner first build/run | failed | OS error 87 (":" in scratch filename); fixed by sanitising | folded into a002 record |
| A-EMB-01 | Query embedding, first invocation | failed | Binary not yet built; rebuilt and rerun once; 1,149 × 2 roles in 7.1 s | folded into a002 record |
| A-FIT-01 | First B6 fit | failed (implementation) | Missing factor 2 in the gradient; refit after a finite-difference check | a002 |
| A-GRID-01 | First grid run, best-of-3 dev timing | aborted | Stopped by PID after about 18 FOX dev arms (2.7 h projected); no metrics; deviation D-01 | a003 |
| a004 | T01 grid, selection, held-out (once), shift, anatomy | completed | All deliverables; dispositions in the handoff | a004 |
