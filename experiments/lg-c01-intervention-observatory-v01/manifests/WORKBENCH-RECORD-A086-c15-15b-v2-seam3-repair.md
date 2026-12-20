[record=research_run | campaign=lg-c01 | run=c15-15b-v2-seam3-repair | attempt=a086 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-17T07:33:18Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: 15B-v2 completed within 0.080h cap (15B-omega stays HOLD). 244-LOC Rust arc_hybrid_v2_rs (Zhang-Nivre 2011 + dynamic oracle) passed 50-sent exact parity (6954/6954 steps, 50/50 arcs/robust). 6-epoch fit + Perceptron UPOS + UD tokenizer: Gold UAS/LAS 0.7765/0.7577 (EWT dev), 0.7751/0.7552 (EWT test), 0.7502/0.7321 (GUM dev); Raw aligned 82.01% EWT / 91.24% GUM, UPOS 93.37%/94.22%. LemmaValidatedFST morphology 0.9833 EWT / 0.9870 GUM test. Downward-monotone NatLog (no local WordNet): MED cov 47.83% (acc 0.7613, 322/432 downward), FraCaS cov 15.76% (acc 0.7586). Luz 10-seam unavailable. 2674/2674 custody intact. Qual=HOLD.

Artifacts:
- lib.rs: c:\code land\clean-rust\experiments\c15-15b-v2\arc_hybrid_v2_rs\src\lib.rs | 15248 bytes | sha256 ce7a1bc2681b997c4306e562adeb05b2be8f0c7407754b90c2a0b116c53cd586 (client-computed)
- 15B-V2-PARITY-A001.json: c:\code land\clean-rust\experiments\c15-15b-v2\results\15B-V2-PARITY-A001.json | 481 bytes | sha256 94dafe337c678db67c3b0cf9dfefbe99ad0277b37c937cc06789d7651dc576e5 (client-computed)
- 15B-V2-MORPHOLOGY-A001.json: c:\code land\clean-rust\experiments\c15-15b-v2\results\15B-V2-MORPHOLOGY-A001.json | 575 bytes | sha256 defd966309f912c3c6622269f1c9ab23ef15d6951837635250fbf86f6320c65e (client-computed)
- 15B-V2-RESULTS-A001.json: c:\code land\clean-rust\experiments\c15-15b-v2\results\15B-V2-RESULTS-A001.json | 8930 bytes | sha256 8e58b49d260b509e9fd053551b968211f242c539d34ce3a855c7d79017ae7d6b (client-computed)
- C15-15B-V2-LEDGER-V01.json: c:\code land\clean-rust\experiments\c15-15b-v2\results\C15-15B-V2-LEDGER-V01.json | 1085 bytes | sha256 0cca4bc74f44399fa56527c0cd9657ecc48d67ad78cd469ca2333c32e14a980a (client-computed)
- 15B-V2-NEGATIVE-RESULTS.md: c:\code land\clean-rust\experiments\c15-15b-v2\reports\15B-V2-NEGATIVE-RESULTS.md | 2809 bytes | sha256 d6f84dd06d8b1b31be41d50ea81995ed338679b48df1ad14aafc1706745a4f22 (client-computed)

Related runs: research-run-lg-c01-c15-15b-rs-a085