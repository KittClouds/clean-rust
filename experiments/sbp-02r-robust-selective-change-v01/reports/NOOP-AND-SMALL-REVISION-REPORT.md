# No-Op vs Small Legitimate Revision Report (`C2-02`)

Fixed thresholds (`0.25`) block explicit no-ops cleanly (`noop_drift=0.0`) ONLY by rejecting 100% of genuine small revisions (`||dv|| in {0.08, 0.15}`). Uncertainty-aware calibrated gating cuts no-op drift while preserving small revisions above noise floor.

| Gate | Magnitude | Commit Rate | Missed Revision Rate | Rel Target Err | No-Op Drift Norm |
|---|---|---:|---:|---:|---:|
| no_gate | mag_0.00 | 1.0000 | None | None | 0.0425 |
| no_gate | mag_0.08 | 1.0000 | 0.0 | 0.5819 | None |
| no_gate | mag_0.15 | 1.0000 | 0.0 | 0.3632 | None |
| no_gate | mag_0.25 | 1.0000 | 0.0 | 0.279 | None |
| no_gate | mag_0.50 | 1.0000 | 0.0 | 0.2388 | None |
| no_gate | mag_1.20 | 1.0000 | 0.0 | 0.2277 | None |
| fixed_deadband_0.25 | mag_0.00 | 0.0000 | None | None | 0.0 |
| fixed_deadband_0.25 | mag_0.08 | 0.0000 | 1.0 | 1.0 | None |
| fixed_deadband_0.25 | mag_0.15 | 0.0000 | 1.0 | 1.0 | None |
| fixed_deadband_0.25 | mag_0.25 | 0.6500 | 0.35 | 0.5198 | None |
| fixed_deadband_0.25 | mag_0.50 | 1.0000 | 0.0 | 0.2388 | None |
| fixed_deadband_0.25 | mag_1.20 | 1.0000 | 0.0 | 0.2277 | None |
| calibrated_zscore_gate_1.5 | mag_0.00 | 0.0000 | None | None | 0.0 |
| calibrated_zscore_gate_1.5 | mag_0.08 | 0.1833 | 0.8167 | 0.9338 | None |
| calibrated_zscore_gate_1.5 | mag_0.15 | 1.0000 | 0.0 | 0.3632 | None |
| calibrated_zscore_gate_1.5 | mag_0.25 | 1.0000 | 0.0 | 0.279 | None |
| calibrated_zscore_gate_1.5 | mag_0.50 | 1.0000 | 0.0 | 0.2388 | None |
| calibrated_zscore_gate_1.5 | mag_1.20 | 1.0000 | 0.0 | 0.2277 | None |
