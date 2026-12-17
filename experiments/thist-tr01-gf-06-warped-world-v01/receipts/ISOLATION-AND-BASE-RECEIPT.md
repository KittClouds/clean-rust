# Isolation and base receipt · thist-tr01-gf06-snapshot-2026-12-13

- Base commit: `5c83f92993ee480052860ca4d797fca5eb83352a`, the GF05 preservation tip. It carries the GF03 crate and the Phoenix TurboQuant crate that
  this campaign uses by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work
  (`refs/heads/lab-snapshot-2026-12-06` at `bbbe0905c1b7bbecef54009009e3acf757b41020` at preservation time), shared with another session.
- Branch `thist-tr01-gf06-snapshot-2026-12-13`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `experiments/thist-tr01-gf-06-warped-world-v01/` added. This campaign wrote neither the main
  index nor HEAD; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Excluded: build targets and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no held-out or protected evaluation data scored.
