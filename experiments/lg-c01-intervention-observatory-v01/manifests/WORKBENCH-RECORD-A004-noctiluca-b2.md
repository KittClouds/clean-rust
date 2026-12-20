[record=research_run | campaign=lg-c01 | run=noctiluca-b2 | attempt=a004 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T14:42:04Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: Track B2 NOCTILUCA (explicit R3) COMPLETED across 6 scenarios (d=64). Adaptive confirmation recovered 18/20 targeted rare-context dependencies vs 1/20 fixed (0 FPs), and 15/20 sparse eta=0.22 parity vs 0/20 fixed (0 FPs). Lagged repeat calibration detected sticky noise deflation (q_imm=0.052 vs q_lag=0.253) in 20/20 trials at rho=0.80 (0/20 FWER). Pure-noise null persistence control: 0/40 FWER. CPU: 27.20s, peak RSS 0.035 GiB.

Artifacts:
- b2_summary: experiments/lg-c01-intervention-observatory-v01/results/b2_noctiluca_summary.json | 14792 bytes | sha256 0413e2e26e8cd521c3bc85420c1434f386e3c44588263d5dfb3bd08751318184 (client-computed)
- b2_trials: experiments/lg-c01-intervention-observatory-v01/results/b2_noctiluca_trials.jsonl | 132672 bytes | sha256 89236598a730e6bc541772fdcde9a306a264ddbe30ba91014f205de9931e7681 (client-computed)
- b2_ledger: experiments/lg-c01-intervention-observatory-v01/results/b2_resource_ledger.json | 5653 bytes | sha256 c5e8599b1bc4739a8f25e1539924e8cdc10a07519706ffdc86a53513358c3709 (client-computed)
- noctiluca_mod: experiments/lg-c01-intervention-observatory-v01/acquirers/noctiluca.py | 13190 bytes | sha256 107e4071caf4799bdae6991a15839ecbf70cf6a09fb49cdc3b36debbbccd3d83 (client-computed)
- eval_b2: experiments/lg-c01-intervention-observatory-v01/eval/run_b2_noctiluca.py | 7798 bytes | sha256 12701f594ca187d2c4a2d9e9bfe00ab1f0c34eb48f3be9158dbbb62e7fd6f966 (client-computed)

Related runs: research-run-lg-c01-c01-01a-r1-a002, research:run:lg-c01:a003:851a014c9ae2cea26ab4