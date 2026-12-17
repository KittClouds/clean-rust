# Isolation and base receipt · thist-tr01-gf05-snapshot-2026-12-13

- Base commit: `98b972fd8da0bb30c3ab195fb57d70571804daae`, the GF04 preservation tip. It carries the GF04 crate that this campaign depends on by path, unmodified. It is not the checkout HEAD; the checkout is on another line of work (`refs/heads/lab-snapshot-2026-12-06` at `43d9a78726f8659d0029229547f9b4791f0cc567` at preservation time).
- Branch `thist-tr01-gf05-snapshot-2026-12-13`: created with `update-ref` at commit 1 (scientific). Commit 2 (receipts) follows it.
- Method: temporary Git index read from the base; only `experiments/thist-tr01-gf-05-multiple-realities-v01/` added. The main index, HEAD and the working tree are not written; digests before and after are in `receipts/PRESERVATION-COMMIT.json`.
- Unrelated checkout changes are untouched and are not in either commit.
- Excluded: `native/target/` and `__pycache__/`; D: data (custody manifest only).
- No remote push, no merge, no production change, no protected evaluation data used.
