[record=research_run | campaign=lg-c01 | run=c02-00-seams | attempt=a006 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T16:15:52Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: C02-00 Hard Gate PASS (10/10 checks; 298.95s = 0.08304h <= 0.100h including 2 prior failed runs logged in c02_00_failure_ledger.json; 0.042 GiB RSS). Fixed mixed-depth SCINTILLA occupancy with exact per-depth bookkeeping: d4096_k4_t4 repaired 5.71M -> 240,640 calls (5/5 exact, 0 false switches), d1024_k8 5/5 (325k-375k), d1024_k16 3/3 (611k-698k, 0 false switches), d256_dense variants cleanly distinguished (orig 685.8k, depth_scaled 587.0k, cost_aware 529.2k, all 3/3 exact). Upgraded temporal correlated-noise triage with multi-lag spectrum: 100k sticky parity matched analytical, IID retained, stationary sticky and finite bursts blocked false commits, genuine world change suspended.

Artifacts:
- c02_00_gate_receipt: experiments/lg-c01-intervention-observatory-v01/results/commission03/c02_00_gate_receipt.json | 8170 bytes | sha256 ba31e4e16538b7e19b85e0af09bbb10e33e7b41d9e0b7efe6eaa16dca257110d (client-computed)
- c02_00_seam_trials: experiments/lg-c01-intervention-observatory-v01/results/commission03/c02_00_seam_trials.jsonl | 63306 bytes | sha256 c6680f2a70939a07bed061848e0b38e512be649235fa679a36077493817545fc (client-computed)
- c02_00_failure_ledger: experiments/lg-c01-intervention-observatory-v01/results/commission03/c02_00_failure_ledger.json | 1456 bytes | sha256 5763215c022464629a50353324ce309053abbec466a18419261b45b5320f2067 (client-computed)
- c02_00_seams_mod: experiments/lg-c01-intervention-observatory-v01/acquirers/c02_00_seams.py | 17148 bytes | sha256 d2d67000e58af097deed68ccb68021b48d4d49990e676ee5ea872793435a2b7c (client-computed)
- eval_c02_00: experiments/lg-c01-intervention-observatory-v01/eval/run_c02_00_seams.py | 13805 bytes | sha256 589c0a6847830b51a1d50d3ba269dd90684574644e15d739dffa06e4e1e73cd3 (client-computed)

Related runs: looking-glass-c01-ch10-luz-forward-world-review-v01, looking-glass-c01-ch12-luz-imagination-contract-v01, research:run:lg-c01:a005:a31d80775cd80d7c753b