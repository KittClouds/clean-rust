# IA04 Comparison Provenance Correction V01

**Disposition:** Versioned provenance-only correction; scientific predictions and metrics unchanged.

`IA04-RESULTS-AND-COMPARISON-V01.json` is preserved. Review found that its `pipeline_score_sha256` fields for the P0, P1, and P2 baseline rows repeated each prediction-lock hash instead of the hash of the corresponding scored pipeline JSON. This was a provenance locator error; it did not affect predictions, scores, labels, aggregation, or any reported metric.

`IA04-RESULTS-AND-COMPARISON-V02.json` supersedes V01 for those provenance fields. The three-seed summaries for all four models, candidate comparison, resource totals, and all prediction-lock hashes are byte-value identical after excluding the corrected locator fields and version metadata. IA04 V02 hashes were already pointed at their actual pipeline score files.

## Correct baseline pipeline-score hashes

- P0, seed 101: `2a1a2b09168c204cbe9a4c3234642310dcb2a4a6785e454a7cdfb65bfe94c85e` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P0/seed-101-SCORED.json`).
- P0, seed 202: `6fbc1b556789d73142e797fc3803e127175cc8eb3072695ff8805f4ada37bd81` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P0/seed-202-SCORED.json`).
- P0, seed 303: `43b5e5f03f51c74dffe0216f2d6bd9d18cbaed5225f1e809f4ba1cfd5c8ce5f5` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P0/seed-303-SCORED.json`).
- P1, seed 101: `a59f0d37d9980ecd5deb2905eb25599f7b6bc583e9595598961227f81466419c` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P1-lambda-1.5/seed-101-SCORED.json`).
- P1, seed 202: `042ec736d7f58ceb2a31342e55c6ca3d8db967e5c4e334cfedab12a863a96a03` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P1-lambda-1.5/seed-202-SCORED.json`).
- P1, seed 303: `e277a9c639e624757014615a1ee5e3adef367e35f8d4b211059560ad6dab03cd` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P1-lambda-1.5/seed-303-SCORED.json`).
- P2, seed 101: `e2d2f13125d139294e75f5b60df8ebfcac64a9f2b45ef002ac0d601dd1de53f5` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P2/seed-101-SCORED.json`).
- P2, seed 202: `bb598ecda1f11edade4a27ab4f0c6b0971f10dde944af27534773aa178d4c48c` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P2/seed-202-SCORED.json`).
- P2, seed 303: `dcc5de42c13a9972937032ce1e1de32e5da89ff9bff22c96c1f1965142c7952d` (`experiments/kestrel-phase-i-perception-slope-v01/IA03/results/dev/pipeline/P2/seed-303-SCORED.json`).

- V01 comparison SHA-256: `51b772858787c548161c7f5d1b48c2c3266bb926a9f8348ba49432118c1c3602`.
- V02 comparison SHA-256: `e028f1a10e56c1c5f38f9653419832221d2d2626279dcfc7bc9b9db50a565a5e`.
- Correction note SHA-256 is recorded in the final Phase I manifest.
