# II-02B · Failure and Deviation Ledger

All attempts are append-preserved under `runs/`; V05 is the terminal measured candidate.

| Identity/event | Classification | Result and disposition |
|---|---|---|
| V01 | Implementation defect | The active-generation compare-and-swap used the generation revision where the active-pointer revision was required. The run stopped after the first generation; binary, DB, and failure receipt retained. Fixed in V02. |
| V02 | Successful exploratory run; reporting defect | Main integration completed. The source dedup field reported logical bytes as though they were bytes saved. No raw V02 receipt was edited; V03 schema reports logical, unique, and saved bytes separately. |
| V03 | Superseded measurement | Added lifecycle timings and explicit current/historical/retirement controls; all passed. Restore correspondence was not yet asserted, and the run did not establish that the fixture released its exact vector oracle. Retained as exploratory evidence. |
| V04 | Superseded measurement | Added restored exact/correspondence checks and ordinal resolution. Later review found the fixture retained the full exact vector slab while P2 ran, confounding the claimed memory lifecycle. Preserved; not used as final P2 memory evidence. |
| Initial BC1-02 parent test command | Harness/configuration omission | Interruption tests could not launch `bc1-interruption-child` because `test-fault-injection` was not enabled. Corrected invocation with `--features test-fault-injection` passed all 16 inherited tests. The failed invocation remains in the regression log. |
| V04 debug rebuild | Environmental interruption | G: ran out of space while Cargo compiled debug dependencies in parallel. Cleared only the dedicated disposable II-02B target directory (954.2 MiB); reran serialized. No archived run artifact was changed. |
| V05 first test compile | Implementation defect | Explicitly dropping the exact revision exposed one later reference in hash accounting. Saved the payload length before drop and used that scalar; tests then passed. |
| Inspector compile attempt | Implementation defect | `RevisionRef` is not `Ord`; membership validation was changed to a sorted tuple key. No schema or parent was changed. |

## Terminal V05 status

The final frozen executable completed with exit code 0. All 10 publication/currentness/restore/retirement controls and all interruption controls passed. V05 fixes the earlier dedup accounting and P2 lifetime confounds; no further fit or optimization was performed. See the exact process and test receipts, not this summary alone.
