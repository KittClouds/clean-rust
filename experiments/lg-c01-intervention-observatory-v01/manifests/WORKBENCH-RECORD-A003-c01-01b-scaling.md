[record=research_run | campaign=lg-c01 | run=c01-01b-scaling | attempt=a003 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T14:39:19Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: Track B1 C01-01b COMPLETED (8/8 conditions, 442 trials, peak RSS 0.0827 GiB). Measured empirical crossover k=4 eta=0.15 across d=64..4096: call advantage grew 1.77x (d=64) -> 5.42x (d=256) -> 16.78x (d=1024) -> 53.69x (d=4096: 253,440 vs 13,608,192 calls; 10.13x CPU speedup). 300-trial d=1024 pure-noise confirmation passed 0/300 FWER, 0/300 accepted laws, 0 FP coords (exact 1-sided 95% UCB = 0.00994 < 1.0%). Negative/resource findings logged: level-3 occupancy tripwire falsely triggered coord fallback on sparse k=8 (d=1024) and k=16 (d=4096), pushing Commission 02 CPU to 1.728h vs 1.50h target (cumulative 1.811h / 4.0h hard cap).

Artifacts:
- b1_summary: experiments/lg-c01-intervention-observatory-v01/results/b1_c01_01b_summary.json | 36102 bytes | sha256 e89af0bff3a7156c5bdcf6a148e1fd0b33159dfd0d0bdd9e384eee575ae6e6f7 (client-computed)
- b1_trials_jsonl: experiments/lg-c01-intervention-observatory-v01/results/b1_c01_01b_trials.jsonl | 730132 bytes | sha256 a8e037158d85806248c10e6e5238198028def0e6a904000be31c84ab53243c5a (client-computed)
- b1_resource_ledger: experiments/lg-c01-intervention-observatory-v01/results/b1_resource_ledger.json | 7320 bytes | sha256 e4cd94deaebeb94c5575eafc65f1c773d9d217e833a1b9f4f3110c5c43ae2b40 (client-computed)
- eval_b1: experiments/lg-c01-intervention-observatory-v01/eval/run_b1_scaling.py | 12375 bytes | sha256 b9e74be69f03137d629398981e751f1464c8d3b8b8a0a52cbb09f95ad6d47c2f (client-computed)

Related runs: research-run-lg-c01-c01-01a-r1-a002, research:run:lg-c01:a002:edbf7453295ec63759fe