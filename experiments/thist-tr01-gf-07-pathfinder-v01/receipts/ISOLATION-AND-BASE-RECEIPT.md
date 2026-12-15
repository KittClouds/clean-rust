# Isolation and base receipt · thist-tr01-gf07-snapshot-2026-12-13

- Base commit: `f0a3a27779a8801ceecf2e558d26d30c49c64903`, the GF06 preservation tip. It carries the phoenix-turboquant-owned crate that this
  campaign uses by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work
  (`refs/heads/lab-snapshot-2026-12-06` at `dd6dae03708efe238be75a7e1bc4ee4d64923cab` at preservation time), shared with another session.
- Branch `thist-tr01-gf07-snapshot-2026-12-13`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `experiments/thist-tr01-gf-07-pathfinder-v01/` added. This campaign wrote neither the main
  index nor HEAD; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Excluded: build targets and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no held-out or protected (H1) evaluation data read or scored.
