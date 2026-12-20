# thist-tr01-gf-05-multiple-realities-v01

TR01 Greenfield V, R04 "Multiple Realities". Owner-authorised exploratory research; qualification HOLD; authority proposed.

Question: when one information identity takes part in several structural realities, which representations are sufficient, useful and economical?

Predecessor: GF04 at `98b972fd` (branch `thist-tr01-gf04-snapshot-2026-12-13`).

## Read first

`deliverables/TR01-GF05-SCIENTIFIC-HANDOFF-V01.md`, then `ledger/ATTEMPT-LEDGER.md`.

## Layout

| path | content |
|---|---|
| `native/` | Rust organs, controls (`tests/controls.rs`) and experiment binaries; `src/legacy/` is the historical forest, unchanged |
| `scripts/` | real-relation export, independent Python reference, lock, reproduction, report builder |
| `results/` | raw measurements |
| `deliverables/` | reports generated from the results, plus the handoff |
| `derivations/` | the four arguments the code relies on |
| `receipts/` | claim reconciliation, resources, isolation, registration |
| `manifests/` | evaluation lock, external data custody, preservation manifest |

## Reproduce

Needs Rust (offline crates vendored in the local registry), Python 3.13 and the git checkout that holds commit `531e402452020f811d31ae47cd07e60f34d6436e`. From this directory, with a path to that checkout:

```powershell
python -I -B scripts/reproduce.py . "C:\code land\clean-rust" "$env:TEMP\gf05-repro"
```

About five minutes on the recorded machine. The GF04 crate must sit beside this directory: `native/Cargo.toml` uses it for the seeded generator and relation contracts.
