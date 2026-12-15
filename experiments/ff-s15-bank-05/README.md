# BANK-v5: Bounded Inquiry Decision Curriculum

Reproducible, CPU-only synthetic decision curriculum across 10 finite executable lanes, featuring two explicit versioned schema profiles (`BANK_V4_COMPAT_V1` and `BANK_V5_INQUIRY_V1`), two lossless presentation conventions (`CANONICAL_TYPED_V1` and `WITHHELD_TYPED_V1`), a fast Rust Pareto-frontier DP engine (`bank-v5-engine`), and an independent pure-Python forward-search & brute-force tree enumerator (`reference.py`).

## Quickstart Commands

All Python commands disable bytecode writing (`python -B`) so parent V4 directories are never mutated.

### 1. One-Command Clean-Checkout Public Smoke Case
Reads: V4 parent contract/DEV fixtures (read-only), Golden Cases 1–3, and generates one public-only `inspection_routing` smoke case.
Writes: nothing to disk (runs in-memory and via `tempfile.TemporaryDirectory()`).

```powershell
cd "c:\code land\clean-rust\experiments\ff-s15-bank-05"
python -B smoke.py
```

### 2. One-Command Full Release Verification
Reads: `C:\phoenix-data\banks\BANK-v5-20261118-v01\{BUILD.json,corpus,diagnostic_views}`.
Writes: `C:\phoenix-data\banks\BANK-v5-20261118-v01\REPLAY.json` (verification receipt & manifest root).

```powershell
cd "c:\code land\clean-rust\experiments\ff-s15-bank-05"
python -B verify_release.py "C:\phoenix-data\banks\BANK-v5-20261118-v01" --output "C:\phoenix-data\banks\BANK-v5-20261118-v01\REPLAY.json" --workers 12
```

### 3. Rust Engine Build, Unit Tests, & Lint
Reads: `Cargo.toml`, `Cargo.lock`, `src/*.rs`.
Writes: build artifacts under `D:\cargo-targets\ff-s15-bank-05`.

```powershell
cd "c:\code land\clean-rust\experiments\ff-s15-bank-05"
cargo test --locked --target-dir D:/cargo-targets/ff-s15-bank-05
cargo clippy --locked --all-targets --target-dir D:/cargo-targets/ff-s15-bank-05 -- -D warnings
cargo build --release --locked --target-dir D:/cargo-targets/ff-s15-bank-05
```

### 4. Five-Stage Safe Loader (`loader.py`)
```python
import loader

# Stage 1: observation -> grounding
for frame, targets in loader.load("C:/phoenix-data/banks/BANK-v5-20261118-v01", "DEV", "inspection_routing", "observation_to_grounding"):
    ...

# Stage 5: integrated (works even when targets.jsonl & diagnostics.jsonl are absent!)
for frame, labels in loader.load("C:/phoenix-data/banks/BANK-v5-20261118-v01", "DEV", "inspection_routing", "integrated"):
    ...

# Stage 4 (V5 diagnostic): requires explicit allow_diagnostic=True
for belief_in, policy_tgt in loader.load("C:/phoenix-data/banks/BANK-v5-20261118-v01", "DEV", "inspection_routing", "belief_state_to_request_policy", allow_diagnostic=True):
    ...
```

## Main Artifacts
- [REPORT.md](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/REPORT.md) — full construction, qualification, capacity, baseline, and reconstruction report
- [CONTRACT-v01.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/CONTRACT-v01.json) — frozen ABI, bounded-inquiry objective, and ABSTAIN precedence
- [COMPATIBILITY-MAP.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/COMPATIBILITY-MAP.json) — V4-to-V5 field & semantic mapping
- [PARENT-INVENTORY.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/PARENT-INVENTORY.json) — verified V4 parent paths & SHA-256 seals
- [HAND-EXAMPLES-AND-TRACES.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/HAND-EXAMPLES-AND-TRACES.json) — hand-computable examples, contrasts, and teachable traces for the 3 new lanes
- [DATA-LOCATIONS.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/DATA-LOCATIONS.json) — release locators & counts
