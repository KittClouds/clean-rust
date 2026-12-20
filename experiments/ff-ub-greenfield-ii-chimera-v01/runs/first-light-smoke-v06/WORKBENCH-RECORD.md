campaign: ff-ub-greenfield-ii-chimera-v01
run: chimera-first-light-cpu-v06
attempt: chimera-first-light-cpu-v06
status: completed
authority: proposed
retention: metadata-only
review_kind: AI-only single reviewer; no independent review
produced_by: Fabbi lab Codex agent

summary: CPU-only synthetic first-light pipeline connected pinned GLiNER2.5 JointIE and constrained classification, Qwen3 embeddings, and direct G-reasoner graph scoring. One synthetic query/document yielded five entity occurrences, two raw relation claims, four direct/inverse edges, and five raw node scores. The raw top rank was Alice; a separate exact public organization-type filter ranked Acme first. Duplicate Acme occurrences remain distinct. v05/v06 downstream outputs were identical. This is an engineering smoke only; no accuracy, qualification, truth, or generalization claim.

artifacts (client-computed SHA-256):
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/result.json | 24274 bytes | 091fef255e15dac96d9a54fb27c82679d9136cb274eaaed4979d03011d172aa3
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/result.jointie-stage.json | 8400 bytes | f84502bc6f8f381cae1964b8111aef693242ea706e995c3d415fe661c5a05322
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/EXECUTION-IDENTITY.json | 8505 bytes | 9ca37c892011e8c65cc386a51e56a84f1d194ce6add297059868b134df4709be
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/TEST-RESULTS.json | 1677 bytes | a18e9d7a2bfc369a183782186e280af74e5bb06538dc33340f22ffe631605381
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/RESOURCE-LEDGER.jsonl | 655 bytes | dacf12abab23b3a776d88046e9b707c1cfc395fc3ac758ab31c83131d69d9690
- experiments/ff-ub-greenfield-ii-chimera-v01/runs/first-light-smoke-v06/RESULT-SUMMARY.md | 2934 bytes | fe54dd882ddaf104081973f77dbbd5db763d1c4a7ebc7f9520b40a526e413934

Limitations: Python first-light path ran; Rust projector and native ONNX comparison are not compiled because G: has 245760 bytes free. No CUDA. Qwen Transformers/vLLM and portable/fused RSPMM parity remain pending. Greenfield I remains paused.
