campaign: ff-ub-greenfield-ii-chimera-v01
run: chimera-first-light-cpu-v07
attempt: chimera-first-light-cpu-v07
status: completed
authority: proposed
retention: metadata-only
review_kind: AI-only single reviewer; no independent review
produced_by: Fabbi lab Codex agent

summary: CPU-only synthetic first-light pipeline connected pinned GLiNER2.5 JointIE and constrained classification, Qwen3 embeddings, and direct G-reasoner graph scoring. Five entity nodes, two raw relation claims, four directed/inverse edges, five raw scores. The graph adapter matched a separately assembled direct GraphReasoner.forward call bit-for-bit (max absolute deviation 0). v06/v07 structured outputs and raw model scores also matched exactly. Raw top rank is Alice; exact public organization-type filtering ranks Acme first. Duplicate Acme mentions remain separate. This is a synthetic engineering smoke, not task accuracy or qualification.

artifacts (client-computed SHA-256):
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/result.json | 24495 bytes | 39039883e17765385b4d292d6f4f037127c017e63bc7c3b296b3eedf687169dc
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/result.jointie-stage.json | 8400 bytes | f84502bc6f8f381cae1964b8111aef693242ea706e995c3d415fe661c5a05322
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/EXECUTION-IDENTITY.json | 8507 bytes | 9523c21568a0a29386be3cd546d497bdc543d183369e961aac70b9d157df35cf
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/TEST-RESULTS.json | 1418 bytes | 4799bfb634f554d515c0b44a96d219b927e6d955c65eeb2526ec1ca5c77fa438
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/RESOURCE-LEDGER.jsonl | 676 bytes | c3858b1f4c30ee96fddcff1ab3f60c5d3daa255cd885d5bf94da9ea9c773d2d9
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v07/RESULT-SUMMARY.md | 2007 bytes | 6a0a16aa38a9696729ebceeb9b2ea53d5eda304dd0b8c02a118db06444e86b93

Limitations: the Rust projector and native ONNX runner remain uncompiled because G: has 245760 bytes free. CPU only; Qwen Transformers/vLLM and portable/fused RSPMM parity pending. Qualification remains HOLD.
