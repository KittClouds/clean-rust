# Isolation and base receipt · thist-tr01-gf02-snapshot-2026-12-13

- Campaign base commit: `f307b8d4e780568a1b9c48a97723da12ff8633cf` (checkout HEAD at 2026-12-13 03:42:29 -0500; no commit since; campaign files written after that time).
- Pinned archaeological source commit `aeb190211a56f5e214672e559cd3f679ba56d631` is **not** the working base; it is the source of the frozen predecessor sources.
- Branch: `thist-tr01-gf02-snapshot-2026-12-13`, created with `update-ref` at one new commit whose parent is `f307b8d4e780568a1b9c48a97723da12ff8633cf`.
- Method: temporary Git index (`GIT_INDEX_FILE`) read from `f307b8d4e780568a1b9c48a97723da12ff8633cf`; only `experiments/thist-tr01-gf-02-growing-trees-v01/` paths staged. Main index, HEAD, the checkout's working tree and any stash were not touched.
- Unrelated changes preserved: six files under `rust-native/` (modified `phoenix-embed` and `Cargo.lock`, untracked `phoenix-jina-bench.rs` and `cuda_eurobert.rs`) remain uncommitted and unchanged. Campaign dependencies `rust-native/phoenix/crates/phoenix-hyperbolic`, `rust/phoenix/crates/phoenix-hyperbolic` and `phoenix-native/crates/phoenix-memory-embeddings` are clean and match `f307b8d4e780568a1b9c48a97723da12ff8633cf`.
- Excluded: no build outputs (cargo target directory is outside the repository), no D: data, no credentials (secret-pattern scan of the campaign found none), no file over 1 MB.
- Scope of the commit: only `experiments/thist-tr01-gf-02-growing-trees-v01/`.
- No remote push, merge or production change.
