# Isolation and base receipt · thist-tr01-gf03-snapshot-2026-12-13

- Scientific base commit: `f307b8d4e780568a1b9c48a97723da12ff8633cf` (checkout HEAD; the campaign is untracked in the checkout and was written after this commit).
- Branch `thist-tr01-gf03-snapshot-2026-12-13`: created with `update-ref` at commit 1 (scientific), whose parent is the base. Commit 2 (receipts) follows it. Identifiers are in `receipts/PRESERVATION-COMMIT.json` (written after commit 1 and carried in commit 2).
- Method: temporary Git index at `GIT_INDEX_FILE` read from the base; only `experiments/thist-tr01-gf-03-moving-forest-v01/` staged. The main index, HEAD and the working tree were not written.
- Unrelated changes preserved: the checkout's other modified and untracked files (including `rust-native/`) are not in either commit.
- Excluded: build output (cargo target directory is in the scratchpad, outside the repository); D: data (custody manifest only); credentials (scan found none); files over 1 MB (none).
- No remote push, no merge, no production change, no protected evaluation data used.
