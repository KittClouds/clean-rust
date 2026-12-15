# Library metadata record · chimera-first-light-cpu-v08

- Campaign: `ff-ub-greenfield-ii-chimera-v01`
- Run: `chimera-first-light-cpu-v08`
- Status: completed
- Authority: proposed developmental evidence under OWNER:GO
- Retention: metadata-only
- Review: AI-only; no human reviewer
- Producer: Fabbi (Codex engineering agent)
- Summary: Native Rust GLiNER query extraction fed the Qwen3/G-reasoner graph path on one synthetic example. Native/Python entity spans and types matched 5/5 in the document and 1/1 in the query. Graph, start candidates, rankings, typed filter, request classification, and bitwise G-reasoner adapter/reference parity matched v07. No task-performance or qualification claim; relation extraction remains Python JointIE only.
- Artifact: `runs/first-light-smoke-v08/result.json`; 24,831 bytes; client-computed SHA-256 `9c2dd0c8a0b400a7b6bc8ab329638aeb539995a1bd3ab00dd9a361687f6d53ec`.
- Artifact: `runs/first-light-smoke-v08/EXECUTION-IDENTITY.json`; 9,121 bytes; client-computed SHA-256 `e1d0a56587095943f532a9d35a192ca2abfafbaf98361ed9bb94e2cc2ee99259`.
- Artifact: `runs/first-light-smoke-v08/TEST-RESULTS.json`; 1,399 bytes; client-computed SHA-256 `1de58654f8c7dda5a4db368ecd752ecd1017cd9432567b059c6677c34902958a`.
- Artifact: `runs/first-light-smoke-v08/RESOURCE-LEDGER.jsonl`; 692 bytes; client-computed SHA-256 `cc8390dff61ef8aabd25ce93d356accd4ff29b7180edeaf68a4a379374952db2`.
- Artifact: `runs/first-light-smoke-v08/RESULT-SUMMARY.md`; 1,939 bytes; client-computed SHA-256 `d80d33722526ff00f07c676557ce6a632b5b6b19b28a180e225d46564897051b`.
- Related native artifacts: `runs/native-gliner-v01/ATTEMPT-02.json` and `runs/native-gliner-v01/comparison.json`; both are hash-bound in `EXECUTION-IDENTITY.json`.
- Resource: CPU-only; 45.31 seconds total; 3,490,021,376-byte peak working set; no CUDA.
- Qualification remains HOLD.
