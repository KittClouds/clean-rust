# DV-00A.1 native scan floor report (V02 Verification & Closeout)

Campaign: `discovery-virus-dv-00a-v01`. Status: exploratory, proposed evidence. No canonical promotion, no authority promotion, no production or Kestrel dependency, no protected evaluation contact. Stop point: scientific leadership review after DV-00A.1.

Generated from `artifacts/receipts/` for frozen V02 executable `target/release/dv00a.exe` (SHA-256 `8c78035e5bdc7d01fc2c520a0386a0d4a6244f9c77b19f0f233780d0f8b0fcfd`).

## Verdicts

- **G0 (instrument integrity): PASS (repaired and verified in V02).**
  - Dependencies: `[dependencies]` is empty in `Cargo.toml`. No pretrained parameters, embeddings, or neural inference (`SUPERVISION-LEDGER.json`).
  - Code hygiene: `cargo fmt --all -- --check`, `cargo clippy --all-targets --release -- -D warnings`, and `cargo test --release` (**27/27** unit tests) pass with zero warnings.
  - Independent byte-span controls: `INDEPENDENT-OFFSET-CONTROLS.json` passes **10/10** controls (`OC01–OC10`), verifying UTF-8 byte offsets directly via `str::find` and literal byte slices without sharing `canonicalize` or `tokenize`.
  - Exact R05 behavioral diff: `tools/r05-verifier` (`R05-ALEX-BEHAVIORAL-DIFF.json`) verified **0 hit-by-hit mismatches** across all `1,364` Shortrun hits and `174` fixture hits (`72` docs) against the compiled `r05_reference` crate (`phoenix-alex` from `phoenix-library-shell-integrated-20261203`).
  - Reference parity & replay: `MATCHER-PARITY-RECEIPT.json` (`0` mismatches across 9 cases including `A0`, `A1`, and `A1_COMBINED`) and `INDEPENDENT-REPLAY-RECEIPT.json` (`all_match: true` across `A0/REG`, `A1/P64`, and `A1_COMBINED/P64`) pass.
  - Determinism: every observation in every arm and workload produced one distinct output hash (`deterministic: true`, `distinct_output_hashes: 1`).
  - Negative & paired positive controls: `NEGATIVE-CONTROL-RECEIPT.json` passes `NC1–NC3` with verified matched positive controls (`NC1` 12-pattern balanced pairs; `NC2` A1 lowercase-slot positives; `NC3` A1 OOV-slot positives vs. missing-anchor negatives) and accounts for all `12` failure-mode families (`FM01–FM12`).

- **G1 (latency, `A1 P64` on `shortrun`, `p50 <= 10 ms` and `p95 <= 15 ms`): PASS as measured (`PROVISIONAL_PARTIAL_ISOLATION`).**
  - Both the **preserved first reported run** (`18:17`, `A1_SLOT_ONLY P64`: `p50 = 5.17 ms`, `p95 = 6.88 ms`) and the **V02 replay** (`A1_SLOT_ONLY P64`: `p50 = 4.32 ms`, `p95 = 5.11 ms`; **`A1_COMBINED P64`**: `p50 = 5.52 ms`, `p95 = 6.54 ms`) meet `<= 10 ms` / `<= 15 ms`, under continuous desktop background load (`28.47–75.00%`, median `36.81%`).

## V02 Authoritative Replay Run (`A0`, `A1` Slot-Only, and `A1_COMBINED`)

Protocol: `3` fresh processes × `5` warm-ups × `30` measured observations per arm/inventory/workload (`90` retained observations per case). Timed from raw UTF-8 bytes in memory through materialized output.

| Arm | Inventory | Workload | p50 | p95 | p99 | max | Continuous CPU (med / max) |
|---|---|---|---|---|---|---|---|
| A0 | REG (86 entities) | shortrun | 2.49 ms | 3.09 ms | 4.07 ms | 4.07 ms | 35.2% / 36.8% |
| A0 | REG | fixtures | 83.9 µs | 130.3 µs | 149.2 µs | 149.2 µs | 40.7% / 46.9% |
| A1 (slot-only) | P16 | shortrun | 3.83 ms | 4.65 ms | 5.23 ms | 5.23 ms | 35.7% / 35.7% |
| **A1 (slot-only)** | **P64 (G1)** | **shortrun** | **4.32 ms** | **5.11 ms** | **5.35 ms** | **5.35 ms** | **45.3% / 53.1%** |
| A1 (slot-only) | P256 | shortrun | 5.46 ms | 7.03 ms | 7.71 ms | 7.71 ms | 34.9% / 50.6% |
| A1 (slot-only) | FX (35 patterns) | fixtures | 154.0 µs | 289.9 µs | 486.7 µs | 486.7 µs | 41.9% / 43.8% |
| A1_COMBINED | P16 | shortrun | 5.23 ms | 6.36 ms | 7.31 ms | 7.31 ms | 36.8% / 38.2% |
| **A1_COMBINED** | **P64** | **shortrun** | **5.52 ms** | **6.54 ms** | **8.83 ms** | **8.83 ms** | **33.9% / 44.1%** |
| A1_COMBINED | P256 | shortrun | 6.66 ms | 8.08 ms | 9.37 ms | 9.37 ms | 33.6% / 35.2% |
| A1_COMBINED | FX (35 patterns) | fixtures | 212.3 µs | 314.2 µs | 363.5 µs | 363.5 µs | 43.8% / 75.0% |

Source: `artifacts/receipts/bench-summary.json`. Raw observations: `artifacts/receipts/raw/*.jsonl`.

### Preserved Historical Timing Runs (Untouched)
- **First reported run (`artifacts/superseded/receipts-prior-2026-12-05-1817/`):** `A0 REG p50 = 2.54 ms / p95 = 3.60 ms`; `A1 (slot-only) P64 p50 = 5.17 ms / p95 = 6.88 ms` (`43–83%` startup-sampled CPU load).
- **V01 closeout run (`artifacts/superseded/receipts-prior-2026-12-05-1828/`):** `A0 REG p50 = 2.90 ms / p95 = 3.64 ms`; `A1 (slot-only) P64 p50 = 4.41 ms / p95 = 5.44 ms` (`27.8–48.3%` before/after CPU load).

## Memory, Allocation, and Stage Decomposition (`RESOURCE-FRONTIER.json`, `TOKENIZATION-TELEMETRY.json`)

| Arm / inventory | Allocations | Allocated bytes | Retained bytes | Peak WS |
|---|---:|---:|---:|---:|
| A0 / REG shortrun | 151 | 1,001,070 | 90,785 | 8.21 MB |
| A1 / P16 shortrun | 26 | 1,489,514 | 21,647 | 10.04 MB |
| A1 / P64 shortrun | 27 | 1,522,474 | 28,133 | 10.00 MB |
| A1 / P256 shortrun | 29 | 1,719,850 | 53,976 | 10.03 MB |
| A1_COMBINED / P16 shortrun | 177 | 1,748,694 | 112,432 | 10.24 MB |
| A1_COMBINED / P64 shortrun | 178 | 1,816,346 | 118,918 | 10.21 MB |
| A1_COMBINED / P256 shortrun | 180 | 2,081,202 | 144,761 | 10.18 MB |

## Continuous Load Conditions & Provisional Isolation Notice

`run_bench` sampled `GetSystemTimes` across every child process (`30` windows total): **min `28.47%`, median `36.81%`, mean `38.88%`, max `75.00%`** (`AMD Ryzen 7 5800X3D`, 16 logical cores). Competing desktop/daemon processes (`SignalRgb`, `kammi-link-gateway`, `ChatGPT`, `phoenix-shell`, etc.) remained active per host policy. Because true quiet-machine isolation could not be achieved on this shared workstation, V02 timing is classified **`PROVISIONAL_PARTIAL_ISOLATION`** (conservative upper bound under moderate contention) alongside the preserved `5.17 / 6.88 ms` run.

## Remaining Caveats

1. **Shared front end in `refmatch`:** `refmatch` shares `canonicalize` and `tokenize` with `A0`/`A1`; front-end byte-offset correctness is independently verified by `INDEPENDENT-OFFSET-CONTROLS.json` (`OC01–OC10`), and `A0` exact semantics are independently verified hit-by-hit against `phoenix-alex` (`R05-ALEX-BEHAVIORAL-DIFF.json`).
2. **Self-referential Shortrun pattern inventories:** `P16`/`P64`/`P256` are performance stress inventories derived from `shortrun.md` (`1,843` `P64` candidates are pattern matches, not entities).
3. **Authored fixtures vs. planned scientific eval:** The `72` authored engineering fixtures (`F01–F12`, `F1 = 1.0` for `A1`) verify mechanical contracts only; the `3,840`-doc scientific evaluation suite is deferred to `A2–A6`.
4. **Sentence geometry reconciled (`2,204` vs. `2,361`):** Remaining `-157` net delta vs. R05 is driven by `645` UTF-8 curly-quote dialogue boundaries (`.”`/`!”`/`?”`) not split by DV-00A's ASCII-quote rule vs. `483` blank-line paragraph/heading breaks and `5` abbreviation/ellipsis splits (`SENTENCE-GEOMETRY-RECONCILIATION.json`), changing `A1 P64` candidates by only `0.38%` (`1,843` vs. `1,836`).
5. **Three Alex implementations audited:** `dv00a::alex` matches `r05_reference` (`0` mismatches on Shortrun and fixtures); `canonical_rust_native` and `divergent_rust` use `daachorse`/`fst`/`ScopeKey`/`fuzzy_anchor` and differ architecturally.
