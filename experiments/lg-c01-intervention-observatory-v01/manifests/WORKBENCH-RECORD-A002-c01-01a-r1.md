[record=research_run | campaign=lg-c01 | run=c01-01a-r1 | attempt=a002 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T13:01:52Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: Track A C01-01a-R1 PASS (11/11 hard gate checks, 26/26 conditions, 2,035 trials, 0.15397 CPU core-h, 0.0742 GiB peak RSS). Preserved a001 untouched. Repaired FAIL-002 (LACUNA residual-gated composition achieved 20/20 1.0000 clean acc on d64_multi_law_signed_eta000), FAIL-003 (noise_tag grouping verified R3_CRN 20/20 vs R3_IND_NOISE 0/20 support), FAIL-004 (switching ablations + nonempty small-group mask ablation), and FAIL-005 (adaptive coord quiet certification 20/20 d64, 15/15 d256 eta=0.15). Zero false discoveries and zero accepted pure-noise laws across all nulls/confounded controls.

Artifacts:
- r1_gate_receipt: experiments/lg-c01-intervention-observatory-v01/results/r1_gate_receipt.json | 1377 bytes | sha256 a01f66b65a9c0edcbd81a7f1e46bf7cd4fb64d5f0c4b2e359e91f696e661d9d5 (client-computed)
- r1_summary: experiments/lg-c01-intervention-observatory-v01/results/r1_c01_01a_summary.json | 138913 bytes | sha256 d1177b53c0e568c613a72e2b07bb25153d8fab6eb3a81ec4cde912a24ca26c65 (client-computed)
- r1_trials_jsonl: experiments/lg-c01-intervention-observatory-v01/results/r1_c01_01a_trials.jsonl | 3020830 bytes | sha256 55a9edd6cd3a468c5e0833e576e08e6e820882c14d74777db4f59d57a772c254 (client-computed)
- r1_failure_ledger: experiments/lg-c01-intervention-observatory-v01/results/r1_failure_ledger.json | 2139 bytes | sha256 be99baa857ed1866badbd918ba82f51fe86b9eb732da20ed2a1a9127b2f11125 (client-computed)
- r1_resource_ledger: experiments/lg-c01-intervention-observatory-v01/results/r1_resource_ledger.json | 21879 bytes | sha256 cc7b7a1f112ddf4287225912faf56e5c616afc7dc0efc2e992183a70392ac48c (client-computed)
- learners_r1: experiments/lg-c01-intervention-observatory-v01/acquirers/learners_r1.py | 27522 bytes | sha256 703ee6bd2a5b3a8666f6806ad4a8300c8fd9ad0e78d94e99adbe8f5a1392191c (client-computed)
- eval_r1: experiments/lg-c01-intervention-observatory-v01/eval/run_c01_01a_r1.py | 37243 bytes | sha256 282a38bde043dc4c6946df85996768e0781a1e8690b9029eb22bd8b91a328409 (client-computed)

Related runs: research-run-lg-c01-c00-c01a-pilot-a001, research:run:lg-c01:a001:8587035d80f265aae65d