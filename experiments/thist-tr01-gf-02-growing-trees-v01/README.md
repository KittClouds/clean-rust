# THIST · TR01 · Greenfield II (`thist-tr01-gf-02-growing-trees-v01`)

R00 (archaeology of the original hybrid manifold) and R01 (independent structural geometry).
Authority **proposed**, qualification **HOLD**. Research code only; nothing here is wired into production.

Start with `deliverables/TR01-GF02-SCIENTIFIC-HANDOFF-V01.md`.

| path | contents |
|---|---|
| `deliverables/` | the twelve reports |
| `native/` | Rust: tree validation, builders, geometry, hybrid metric, instruments, 9 control tests |
| `native-r00d/` | probe of the legacy `product_manifold.rs` |
| `scripts/` | independent Python references, export, reproduction, report generator, Library client |
| `results/` | raw results of the recorded run; `results/first-run/` is the earlier pass, kept |
| `manifests/`, `receipts/`, `ledger/` | hashes, resource use, registration, attempts |

## Reproduce

Needs the frozen `experiments/phoenix-hybrid-01` corpora and `.phxe1` pages (some are outside git), Rust 1.96 offline, Python 3.13 with numpy and mpmath.

```powershell
cargo build --release --offline --bins --manifest-path native/Cargo.toml
cargo build --release --offline --manifest-path native-r00d/Cargo.toml
python -I -B scripts/reproduce.py <repo-root> <fresh-data-dir> <fresh-results-dir> <cargo-target-dir>
```

Both cargo builds must use the same `CARGO_TARGET_DIR`, passed as `<cargo-target-dir>`.
Run data of the recorded run (rankings, score dumps, exported trees, precision pairs) is in `D:\thist-tr01-gf-02-data\repro` and is not in git.
