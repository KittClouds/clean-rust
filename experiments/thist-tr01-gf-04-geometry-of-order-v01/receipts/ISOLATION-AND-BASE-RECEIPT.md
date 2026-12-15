# Isolation and base receipt · thist-tr01-gf04-snapshot-2026-12-13

- Base commit: `7b32ffaf2a1f4b73612ce3d47bede4f7bf69955f`, the GF03 preservation tip. It carries the GF03 crate that this campaign depends on by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work (`refs/heads/lab-snapshot-2026-12-06` at `de99f46d6b6341b1e1da663f32abffa490bfcb33` at preservation time).
- Branch `thist-tr01-gf04-snapshot-2026-12-13`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `experiments/thist-tr01-gf-04-geometry-of-order-v01/` added. The main index, HEAD and the working tree are not written; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Unrelated checkout changes are untouched and are not in either commit.
- Excluded: `native/target/` and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no protected evaluation data used.
