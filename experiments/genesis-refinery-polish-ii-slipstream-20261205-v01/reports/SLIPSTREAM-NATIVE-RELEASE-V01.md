# Slipstream native release V01

## Candidate

The releasable candidate is the isolated source workspace at `workspace/`, with the feature-gated raw-exact Slipstream path. It is not installed and does not replace the parent release. The dense C0 path remains the default. The GNRF v1 storage format and Cargo.lock are unchanged.

The retained executable `release/genesis-refinery-golden-slipstream-v01.exe` is the compiled-reopen golden verifier used to exercise the candidate at multiple window sizes. It is a verification executable, not a standalone production serving binary. SHA-256: `55b2083681dfc1078fd0d95414d9f8e73d0f34884dd4d334b32a4ee851568d47`. Size: 1,198,592 bytes.

## Rebuild and invocation

From the isolated workspace, use the locked parent dependency set and the Slipstream feature. Builds in this attempt used `--locked --offline`, with C: target and temporary roots and the supervised wrapper. The feature implies the existing compact W1 and IDX-P1 feature set; it adds no dependency.

The golden verifier accepts `--window-docs 256`, `--window-docs 2048`, and `--window-docs 16384`. Each invocation checks the same W1-H / IDX-P1 compiled-reopen suite. The retained logs and generated golden artifacts are linked from the exactness receipt and release manifest.

## Compatibility and use boundary

Treat Slipstream as an explicit opt-in execution profile for the tested configuration. Requests that exceed its retained-survivor/window cap or use unsupported V3/competitive modes are refused. The ordinary touched inventory is not complete. The total workspace remains population-dependent. Continue to use the dense path where exact feature support or operating requirements are not qualified.
