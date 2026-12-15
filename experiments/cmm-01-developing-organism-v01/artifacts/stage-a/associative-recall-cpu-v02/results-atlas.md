# Stage A · Associative recall reduced reference screen

**Attempt:** `A3-assoc-recall-cmm-vs-ctm-cpu-screen-20261212-01`  
**Source:** `2bdb6a4d9720aa5014cdb13fc9edcea701952fc7`  
**Frozen run-spec SHA-256:** `20E1AA303796FFF04EB0D58F1335585082680F615E20D7D317CA40D3506CFB37`  
**Status:** complete reduced-scale screen; overall qualification remains HOLD.

## Result

| Model | Seeds | Parameters | Mean model runtime | Test loss, mean ± SD | Bit accuracy, mean ± SD | Vector accuracy, mean ± SD |
|---|---:|---:|---:|---:|---:|---:|
| CMM | 3 | 44,806 | 1165.7 s | 0.3962 ± 0.0027 | 0.7987 ± 0.0013 | 0.3672 ± 0.0037 |
| CTM | 3 | 15,558 | 394.2 s | 0.3932 ± 0.0006 | 0.8023 ± 0.0015 | 0.3758 ± 0.0067 |

CTM minus CMM mean differences: test loss -0.00300; bit accuracy +0.3542 percentage points; vector accuracy +0.8681 percentage points. CMM used 2.96× the mean model runtime and 2.88× the parameters in this screen.

These are descriptive differences on one reduced task. They do not show CMM is generally inferior: each model had only three seeds, fewer samples and epochs than the upstream script, and no other Stage A task was run.

## Per-seed outputs

| Run | Test loss | Bit accuracy | Vector accuracy | Model runtime | Process-tree CPU lower bound |
|---|---:|---:|---:|---:|---:|
| CMM-seed-0 | 0.39930 | 79.7708% | 36.2917% | 1138.9 s | 4482.0 s |
| CMM-seed-1 | 0.39488 | 79.8299% | 37.0000% | 1162.3 s | 4539.4 s |
| CMM-seed-2 | 0.39429 | 80.0208% | 36.8542% | 1195.7 s | 4689.4 s |
| CTM-seed-0 | 0.39304 | 80.0729% | 36.8125% | 371.2 s | 1442.8 s |
| CTM-seed-1 | 0.39383 | 80.2431% | 37.8750% | 404.7 s | 1568.8 s |
| CTM-seed-2 | 0.39262 | 80.3681% | 38.0625% | 406.7 s | 1567.7 s |

## Limits and resource use

Observed process-tree CPU lower bound: 5.081 core-hours of the 10.75-hour attempt budget. GPU was not used. The active CUDA embedding service remained untouched. The live runner observed host RAM peak at 72.0% used, below the 75% guard. Retained input/run files before this summary was written: 7,000,188 bytes.

The upstream wrapper recorded zero-at-exit process CPU because Windows dropped counters after child exit. `process-tree-cpu-receipts.jsonl` is the corrected independent lower-bound measurement; `run-records.jsonl` is preserved raw.

Copy, priority-sort, few-shot regression, full A3 parity, and H1–H6 remain open. This result is not paper reproduction, architecture qualification, or permission to integrate/deploy.
