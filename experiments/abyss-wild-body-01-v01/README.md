# ABYSS · The Wild Body · Expedition I

Campaign `abyss-wild-body-01-v01`. This isolated workspace contains the bounded real-source survey, W2 exact identity experiment, W3 diagnostic controls, independent parity code and scientist handoff. Scientific qualification remains **HOLD**.

## Reproduction

From this directory:

```powershell
cargo test --all-targets
cargo run --release
python scripts/verify_independent.py
```

`.cargo/config.toml` places Cargo output under `D:\abyss-wild-body-target-20261213`; the frozen source and evidence remain under this C: workspace. The process runner in `scripts/Invoke-WbBoundedProcess.ps1` records a sampled, named-process-family limit and wall guard. Its memory sample is not a complete OS process tree or hard kernel cap.

## Evidence identity

- Source and inherited pins: `WB-00-SOURCE-MANIFEST-V01.json`
- Frozen records and 48 W2 tasks: `WB-01-POPULATION-MANIFEST-V01.json`
- Final native run: `results/WB-PE-01-TO-05-NATIVE-RECEIPT-V04.json`
- Independent parity: `results/WB-05-INDEPENDENT-PARITY-RECEIPT-V04.json`
- Final narrative atlas: `reports/TERMINAL-WILD-BODY-ATLAS-V01.md`
- Scientist handoff: `reports/SCIENTIST-HANDOFF-V01.md`

The R02 list and graph views are bounded. Local packing, authentication roots and synthetic generations are experimental artifacts, not R02 storage claims or permanent Library binary custody.
