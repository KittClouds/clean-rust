# CBWA v2.2.1 · Accounting Follow-up

**Attempt:** `cbwa-v2-a004`  
**Baseline:** sealed `cbwa-v2-a003`  
**Disposition:** completed engineering correction; proposed evidence, scientific qualification HOLD

## Correction

The a003 implementation did not distinguish one-time admission verification from per-use attempt cost in each law's cumulative ledger. The T10 arm's global cash flow did charge the admission verification, but a law record did not. A004 now tracks acquisition cost, admission cost, per-use attempt cost, probe cost, and re-admission verification separately. The T10 rent-arm ledger is checked against the sum of per-law lifetime ledgers in both regimes; the sums match exactly.

The active router still uses the eight-observation marginal window. It does not consult lifetime credit for eviction. Dormant laws receive a rent probe every eight observations and need two consecutive positive probes before re-admission.

## Results

| Regime | Fixed core | Equal budget | Always-on learner | Rent-gated CBWA | Evicted | Readmitted | Stale active | Useful active | Ledger equals net |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| Stationary | 2,000 | 780 | -43,012 | **13,588** | 40 | 0 | 0 | 4 | Yes |
| Shift at task 250 | 2,000 | 780 | -43,012 | **12,964** | 44 | 4 | 0 | 4 | Yes |

The shift result is 24 units below a003 because four readmissions now correctly charge the eight-unit verification cost rather than the two-unit attempt cost. The probe uses scenario-known savings in this deterministic synthetic harness; this does not qualify a live predictor.

## Verification

- Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:cbwa_v2`; bounds checks remain enabled.
- **17/17 tests passed**, including exact equality between per-law cumulative net and the rent arm's cash-flow total; no leak report.
- Benchmark exit 0. The A004 executable is isolated at `G:\cbwa-v2-target\cbwa_v2_rent_bench_a004.exe`; A004 no longer writes to the A003 executable path.
- No model contact, no commits or pushes, and no sibling package edits.

## A003 executable custody note

The A003 receipt and Notebook registration remain unchanged. During the A004 correction, the benchmark executable at A003's previously recorded path was overwritten before attempt-specific output paths were added. The original recorded executable digest (`fa6c370ff9be46a1f9bf325ce5c0481aa1d7a67a4788e05a97b20364c16f77cc`) is unavailable. Rebuilding from source files whose hashes match A003 produced `3be1223514c1cb191ae7f8d6239ab6c4a17645997c9d102af4eface72315ce53`; a second build produced `5e30dd767a3a1e155b6d295ec2f2e099a65f0c9cedc6f7329065447b02aa45a6`. The different executable digests show that this Odin build is not byte-reproducible. Both rebuilds are retained with explicit rebuild names. They are not represented as the original A003 binary.

## Remaining limits

The routing and rent tests remain synthetic. Probe savings are supplied by the scenario rather than estimated by a live proposer. Epoch rotation preserves ancestry and active queries but does not reclaim event-history memory. The Layer 2 bridge remains a narrow deterministic intake test, not a full inductive learner.
