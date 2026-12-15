# Camp VI Governing Binding — FIREFLY XVII · CA-2R

**Campaign:** `sbp-15-ca02-acquired-geometry-v02` | **Qualification:** `HOLD` | **Review:** `ai_only`  
**Execution Envelope:** 75 minutes (`R0: 12m, R1: 18m, R2: 10m, R3: 12m, R4: 16m, R5: 7m`)

## Bound Governing Documents & Immutable Ancestry

1. **CA-2R Operator Protocol:** `note_63844ac341284c8f@1`
2. **CA-2 Independent Review:** `note_4bd7d7a00521460a@1`
3. **Original CA-2 Directive:** `note_cd81aebfbca5467d@1`
4. **Acquired Geometry Research:** `note_46f7223955734415@1`
5. **CA-1R Independent Review:** `note_f2c1d375046d4e99@1`
6. **Immutable Parent (CA-2 v01):** `research:run:sbp-15-ca02-acquired-geometry-v01:firefly17-ca02-20261203t1416z:a001`
   - Preserved artifacts: `art_84dfdecfe69a64a5` (results), `art_ea28c9c45a88b220` (freeze), `art_990eb99aa29f0fc9` (amendment diff), `art_52404e25ab59fb1c` (worker ABI), `art_b0c94de3892149b9` (Stage 0), `art_bced01b4f614c0e4` (Stage E), `art_7edfa75cca52a242` (Stage F), `art_89f0e4d861dad5d4` (Stage D atlas), `art_1e621e51537dae2a` (Stage D contrasts), `art_1e3955b895555544` (resource ledger).

## Resource & Governance Safeguards

- CPU only (`CUDA_VISIBLE_DEVICES=-1`), max 2 aggregate compute threads (`OMP/MKL/OPENBLAS/NUMEXPR=1` per process across evaluator + worker IPC = 2 total), Windows below-normal `0x4000` verified.
- Process-tree OS peak WSS `<= 2 GiB`, host available memory `>= 2 GiB`, sampled `<= 1.0 s` + startup/end.
- Monotone `EXPOSURE-LEDGER.jsonl`: never reset prior EVAL exposure; any post-EVAL defect halts and returns to owner without auto-refreeze.
- Non-excluded module and companion filenames throughout (avoiding `stage-b`, `stage_b`, `r3-`, `r3_`, `holdout`, `sealed`, `unblind` substrings in indexed paths).
