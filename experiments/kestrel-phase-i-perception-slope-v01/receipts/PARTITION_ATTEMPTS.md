# IA01 partition attempts

These are retained preparation artifacts; none contacted the model or read semantic targets.

| Attempt | Outcome | Disposition |
|---|---|---|
| V01 | 800 roots grouped, but hash buckets left family B1 with zero TRAIN-validation roots. | Preserved at `D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\TRAIN_ROOT_PARTITION_IA01_V01_UNSTRATIFIED_SUPERSEDED.json`; not used. SHA-256 `99e1b43227e9841f4d2bc2d8823b3656e7ba3517415235fd6905d9e5dd02187a`. |
| V02 | Per-family assignment for pure components still left B1's family distribution skewed by cross-family linked components. | Preserved at `D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\TRAIN_ROOT_PARTITION_IA01_V02_UNSTRATIFIED_SUPERSEDED.json`; not used. SHA-256 `34a7ea92835815711f2c8075bbb47c415de4088bbb0c52c35bc728159bf70a75`. |
| V03 | Allocated source-root IDs as if each were an independent unit. | **Superseded before model contact.** The source map contains multi-root documents, so root IDs linked by one document cannot be split independently. V03's root counts overstated the independent allocation units, especially for B1. Preserved at `D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\partitions\TRAIN_ROOT_PARTITION_IA01_V03.json`; SHA-256 `02fc3bdf3b23e2150fca928332174f7a42a9bd71473e5f172de0bb676ab6b5a5`. |
| V04 | Connected-component allocation after joining roots linked by source-map rows and exact duplicate text. | **Current candidate.** 706 components: 494 fit, 106 calibration, 106 validation. B1 has only six components (4/1/1), B2–B8 each have 100 (70/15/15). No TRAIN/DEV root-ID overlap or exact-text overlap. See `TRAIN_ROOT_PARTITION_IA01_V04_RECEIPT.json`. |

All attempts used public source-map metadata and input hashes only. V01–V04 are preparation outcomes; no model was contacted. V04's component counts, rather than root-ID counts, govern independence reporting.
