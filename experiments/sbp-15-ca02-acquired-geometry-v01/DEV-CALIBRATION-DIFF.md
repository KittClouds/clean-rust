# DEV Calibration Diff & Sensitivity Report

- **Rule:** Selected minimum bounded loss across DEV noisy cells (`tie -> smallest regularization/cutoff`), ZERO EVAL seed contact.

## `d=4` Ridge `alpha_mult` Grid (`trace(Z Z^T)/d * mult`)

- `0.0`: mean bounded loss `0.268253`
- `1e-06`: mean bounded loss `0.241617`
- `0.0001`: mean bounded loss `0.179781`
- `0.01`: mean bounded loss `0.275977`
- `0.1`: mean bounded loss `0.406686`
- **Selected `d=4` Ridge `alpha_mult`:** `0.0001`

## `d=4` TSVD Relative Cutoff Grid

- `1e-12`: mean bounded loss `0.268253`
- `0.0001`: mean bounded loss `0.268771`
- `0.001`: mean bounded loss `0.279515`
- `0.01`: mean bounded loss `0.390092`
- `0.05`: mean bounded loss `0.639414`
- **Selected `d=4` TSVD cutoff:** `1e-12`

## `d=8` Selected: Ridge `alpha_mult=1e-06`, TSVD cutoff=`1e-12`

## `F4` Condition Threshold Grid (`[10, 30, 100, inf]`)

- `10.0`: mean bounded loss `0.008169`
- `30.0`: mean bounded loss `0.013722`
- `100.0`: mean bounded loss `0.062659`
- `inf`: mean bounded loss `0.357604`
- **Selected `F4` threshold:** `10.0`
