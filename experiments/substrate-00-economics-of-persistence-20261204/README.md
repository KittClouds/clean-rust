# SUBSTRATE-00

Isolated, model-free persistence probe for Khive DB/Storage, MenteDB, GraphQLite, and a plain SQLite control.

## Run

From this directory in PowerShell:

```powershell
$env:CARGO_TARGET_DIR = 'D:\substrate-00-target'
$env:CARGO_BUILD_JOBS = '1'
cargo test --release
cargo run --release
```

The executable creates a fresh `runs\substrate00-<unix-seconds>` directory per run. It writes four independent synthetic stores, raw `report.json`, rendered `REPORT.md`, and a SHA-256 for the raw report. It does not connect to Phoenix, a production service, or a live MenteDB instance. Dependencies are pinned in `Cargo.lock`.

## Evidence

- [Final probe report](PROBE-REPORT.md)
- [Failure and supersession ledger](FAILURE-LEDGER.md)
- [Library metadata registration receipt](LIBRARY-REGISTRATION-RECEIPT.json)
- Successful registration manifest: `library-run-manifest-final-v03.json`
- Final raw JSON: `runs/substrate00-1796376105/report.json`
- Final raw JSON SHA-256: `47d3eaff6127292595b5122bb7fbe9bff3a2b061167ef8e15c470c06908c19a6`
- [Pinned source-file hashes](SOURCE-MANIFEST.sha256)

The final result is one bounded synthetic run, not product selection or qualification. A metadata-only registration manifest is included for the experiment report and receipts; benchmark payloads and database files are not registered or uploaded. See the report for comparability limits and proposed next measurement.
