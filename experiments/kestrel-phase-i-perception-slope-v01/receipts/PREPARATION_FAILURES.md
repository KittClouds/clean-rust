# IA01 preparation failures

No failed preparation attempt in this ledger contacted UltraBERT, trained a head, or scored DEV.

| Attempt | Failure | Correction |
|---|---|---|
| Train-pack preparation V01 | The preparation script treated the existing `train-index.json` JSON array as JSONL and stopped at the input/target/source/index row-count guard. No output pack was created. | Read the index using its declared JSON-array format, then rerun as the current candidate. |
| Partition allocation V03 | The split treated source-root IDs as independently allocatable. Eighteen training documents link multiple root IDs, so this could split linked source material; B1's root-ID counts also obscured that the family has only 18 documents and six connected components. No model or targets were contacted. | Preserve V03 and its derived pack as superseded engineering artifacts. Rebuild using V04 connected components; report the component and document counts by family. |
| Pre-contact freeze assembly attempt 01 | The hash-list builder referenced a nonexistent data-freeze receipt path and emitted an incomplete artifact list. It was not used as a freeze; no model was contacted. | Preserved as `IA01_PRECONTACT_FREEZE_ATTEMPT01_INCOMPLETE.json`; rebuilt the candidate artifact list against the actual `PILOT_DATA_FREEZE_R13.json` path before model contact. |
