# SR-PHAROS-00 · engineering artifact

## What this is

An isolated, second copy of the Pharos Three Eyes state (PH-03, `experiments/pharos-ph03-three-eyes-v01`), packaged as an engineering artifact. The owner has merged the original into Memory Ascent and asked that it be left alone. This folder is a snapshot for engineering use. It is not production, it promotes nothing, and it does not change `rust/`.

- Source folder: `experiments/pharos-ph03-three-eyes-v01` (not modified by this step).
- Copy: `workspace/`, `receipts/` and the PH-03 documents, copied byte-for-byte. The copy was checked with `diff -rq`: no differences outside excluded build output and the Library request sidecar.
- Excluded on purpose: `target/` build output, the `*.kammi-request.json` sidecar, and the Library registration receipt, which carries machine identity fields (moved out of the repository).
- The merge into Memory Ascent is the owner's statement. It was not verified from this folder.

## Verification performed on this copy

Each command was run inside `workspace/`. Receipts with explicit exit codes are in `receipts/SR-*.txt`.

| Check | Result | Receipt |
|---|---|---|
| `cargo fmt --check` (workspace) | exit 0 | `SR-fmt-check.txt` |
| `cargo clippy --workspace --all-targets --offline -- -D warnings` | exit 0 | `SR-clippy.txt` |
| `cargo test --workspace --offline` | 136 passed, 0 failed, exit 0 | `SR-tests.txt` |
| `ph03_three_eyes_demo` example | "All 10 PH-03 native consumer demonstrations passed cleanly", exit 0 | `SR-demo.txt` |
| Source manifest (57 workspace files) | 57 of 57 SHA-256 match; covers exactly the workspace files | `PH03-SOURCE-MANIFEST-V01.sha256` |
| `rust/` untouched | `git diff --stat -- rust/` is empty | repository check |

Test breakdown (fresh run): `dragonfly-lev` 15 unit + 7 oracle; `dragonfly-lev-chrysalis` 8 dictionary + 3 logical-model; `dragonfly-nfa` 27 unit + 1 doc-test; `pharos-lexicon` 7 unit + 5 admission + 21 lexicon + 21 recognition + 12 recovery + 3 reference + 6 three-eyes. Total 136.

Candidate parity: `CANDIDATE-FREEZE-V01.json` (in `experiments/dragonfly-thompson-levenshtein-speed-lab-v01`) lists 32 files (13 `dragonfly-nfa`, 10 `dragonfly-lev`, 9 `dragonfly-lev-chrysalis`). All 32 SHA-256 values match both the freeze's source tree and this copy. There are 0 mismatches.

Lockfile: `workspace/Cargo.lock` SHA-256 `635ccbfa3f060a47cf6eedbdc4267161ac213254b72891d13b6c01017285549b` matches the manifest.

## Timed screen (recorded; not re-timed here)

From `PH03-BUDGET-LEDGER-V01.json` and `PH03-PERFORMANCE-RECEIPT-V01.json` (UTF-16 capture). Budget: 81.593 s of the 900.0 s ceiling, 818.407 s remaining. I confirmed that the receipt contains each figure cited in the owner's summary, but I did not re-time them. Timings depend on host load and should be treated as the owner's measurement, not as a fresh result.

Memory: peak working set 926,142,464 bytes at 200,000 identities (`PH03-MEMORY-RECEIPT-V01.json`).

## Corrections to the owner's summary

These are the points where the summary and the artifact disagree. They are recorded here rather than fixed in the copy, so the copy stays identical to the verified state.

1. **`#![forbid(unsafe_code)]` is not on every workspace crate.** It is present in `dragonfly-nfa`, `dragonfly-lev` and `dragonfly-lev-chrysalis`. It is absent from `pharos-lexicon/src/lib.rs`. That crate has no `unsafe` tokens, but the attribute is not in place, so "preserved across workspace crates" is not accurate. Adding it is a one-line change that would need a re-run of the checks above.
2. **The format receipt in the original folder is empty.** `receipts/final-fmt-check.txt` is 0 bytes, so it records no exit code. The fresh run in `receipts/SR-fmt-check.txt` records `exit=0`.
3. **`cargo fmt --all --check` fails in a protected crate.** Running it with `--all` reaches `rust/incremental-fst/src/arena_failure_tests.rs:302`, which has pre-existing formatting drift in committed code. The PH-03 workspace itself passes plain `cargo fmt --check`. This drift is not introduced by PH-03 and was not changed.
4. **The source manifest starts with a UTF-8 byte-order mark.** `PH03-SOURCE-MANIFEST-V01.sha256` begins with `EF BB BF`, so a strict `sha256sum -c` will reject the first line. The hashes themselves are correct: all 57 match.
5. **The Library registration of the PH-03 run exists** (run `research:run:pharos-ph03-three-eyes-v01:ph03-three-eyes-qual-20261207-r1:a001`, status succeeded). Its raw receipt carries identity fields and is not part of this artifact.

## Not included, not claimed

- No release tag, no push, no commit, no Library registration of this folder. These need the owner's go-ahead.
- No performance claim beyond what the receipts record.
- No claim about Memory Ascent's own qualification, which the owner reports separately.
