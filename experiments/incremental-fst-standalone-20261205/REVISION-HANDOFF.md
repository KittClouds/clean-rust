# incremental-fst: revision handoff (2026-12-05)

Subject: `rust/incremental-fst/` (standalone package, `publish = false`).
Verification receipt: `receipts/verification-receipt.json`.
Library run: `research:run:rust-incremental-fst:incremental-fst-standalone-verify-20261205t220313z:a001`
(status `succeeded`, review `ai_only`, retention `metadata_only`; artifact hashes match the local logs).

## State at handoff

- Builds and passes on this machine: `cargo test --all-features` (19 e2e + 2 doctests), `cargo test --no-default-features` (16 e2e + 2 doctests), `cargo clippy --all-features --all-targets` (no warnings), `cargo run --example demo` (exit 0).
- Git: the crate is **untracked** and **not committed**. Verification changed nothing in the crate.
- `target/` is ignored by the root `.gitignore` (line 73, `**/target/`), so it will not be committed.
- Not a member of the `rust/phoenix` workspace. It has its own `Cargo.lock`.
- Dependencies match the builder report: `fst 0.4` required; `serde` and `memmap2` optional; `serde_json` dev-only.

## Open items for the revision

1. **Commit scope (owner decision).** Nothing is committed. Decide the branch and commit scope before revision work lands.
2. **Workspace wiring (optional).** The builder says adding it to `rust/phoenix` is a one-line change. Not done. Adding it would touch the shared workspace lockfile.
3. **MSRV unverified.** `Cargo.toml` declares `rust-version = "1.85"`. Only cargo 1.96.0 was used here.
4. **Demo wording mismatch.** The demo prints `map: 18000 live entries`. The builder report says "20,000 map inserts", which the demo does not print. Either print the insert count or align the wording.
5. **Timings are debug-only and machine-specific.** Two demo runs here: set 50k inserts 903 ms and 662 ms; map 513 ms and 444 ms. The builder quoted 763 ms and 586 ms. No release-profile numbers exist. Quote timings only with profile and machine stated.
6. **Clippy scope.** Only `--all-features --all-targets` was run. `--no-default-features` was not linted.
7. **"Reference crate" not identified.** The builder report says the crate deliberately differs from a reference crate, but gives no path or identity. Those differences were not checked here.
8. **Builder identity.** The build author is not identified in the record.

## Revision procedure

- Re-run the four commands above after every change, and save the logs next to the new receipt.
- Register each revision as a **new** attempt with a new `run_slug` (lowercase, `[a-z0-9._-]`, starts alphanumeric). Do not overwrite `a001`.
- If a revision retries a failed attempt, use `--retry-of` with the failed run key so both attempts stay in the Library.
- Keep the metadata-only retention class. Register hashes and logs, not source text.
- Label review honestly: `ai_only` unless a human review actually happened.
