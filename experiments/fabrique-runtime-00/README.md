# Fabrique Runtime 00 — Rust & Python Twins

Parity-verified **Rust** and **Python** twin runtimes for the qualified **FF-LFM3-09 (`Operation GREENFIELD`)** relational grounding & multi-precondition applicability engine.

Both runtimes load the identical frozen binary weights ([`runtime00_weights.bin`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/artifacts/runtime00_manifest.json), format `FBRT00W1`), run the same entity-agnostic surface compiler (`compile_negation_and_modality`), dual-depth (`L14_conv + L15_global`) span pointer/voice/antisymmetry readouts, selective deferral telemetry, and deterministic 3-valued Kleene applicability engine (`FABRIQUE_RUNTIME_00_RECEIPT_V1`).

> [!IMPORTANT]
> Initial runtime triage status labels in `hybrid_checked` mode are **`CONSENSUS`** / **`CHECKED_UNKNOWN`** / **`DEFERRED_REVIEW`** (reserving `VERIFIED` for claims that pass an external evidence-validation contract).

---

## 1. Twin Architecture & Files

* **Rust Twin:** [`Cargo.toml`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/Cargo.toml), [`src/lib.rs`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/src/lib.rs), [`src/compiler.rs`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/src/compiler.rs), [`src/model.rs`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/src/model.rs), [`src/main.rs`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/src/main.rs) — standalone native CPU binary (`serde`, `serde_json`, `anyhow` only; zero PyTorch/C++ runtime dependency).
* **Python Twin:** [`fabrique_runtime.py`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/fabrique_runtime.py) — pure-NumPy vectorized twin sharing the exact same CLI commands and binary contracts.
* **Exporter & Verification:** [`export_runtime00_bundle.py`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/export_runtime00_bundle.py), [`verify_twins.py`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/verify_twins.py), [`tests_runtime00.py`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/tests_runtime00.py).
* **Operating Modes (`--mode`):**
  * `voice` (`Iter4_OrderedPredVoice`, `167,045` params): recommended single-head default (`SINGLE_PASS`).
  * `hybrid_full` (`Iter4_Hybrid_Full`, `452,985` params): `0.30 / 0.70` log-odds ensemble of `Iter3_QueryAnchored_Antisym` + `Iter4_OrderedPredVoice` (`UNCHECKED_HYBRID`).
  * `hybrid_checked` (`Iter4_Hybrid_Verified`, `452,985` params): applies frozen thresholds (`tau_dir=0.5`, `tau_q_ent=0.35`) + span/direction conflict checks, emitting `CONSENSUS` / `CHECKED_UNKNOWN` vs. `DEFERRED_REVIEW` (`UNKNOWN` + warning tags).

---

## 2. Build & CLI Commands

```powershell
# Build & test native Rust twin
cargo test --offline --manifest-path experiments\fabrique-runtime-00\Cargo.toml
cargo build --release --offline --manifest-path experiments\fabrique-runtime-00\Cargo.toml

# Export frozen FF09 weights + F000 benchmark packets (if not already present)
python experiments\fabrique-runtime-00\export_runtime00_bundle.py

# Verify cross-language compiler & readout parity (22,320 questions + 138 F000 episodes)
python experiments\fabrique-runtime-00\verify_twins.py
python -m unittest discover -s experiments\fabrique-runtime-00 -p "tests_*.py" -v

# Direct CLI invocations (Rust vs Python twins share identical arguments & JSON schema)
.\experiments\fabrique-runtime-00\target\release\fabrique-runtime-00.exe eval-packets artifacts\runtime00_weights.bin artifacts\terminal09_f000_packets.bin rust_out.json --mode hybrid_checked
python experiments\fabrique-runtime-00\fabrique_runtime.py eval-packets experiments\fabrique-runtime-00\artifacts\runtime00_weights.bin experiments\fabrique-runtime-00\artifacts\terminal09_f000_packets.bin py_out.json --mode hybrid_checked
```

---

## 3. Verified Twin Parity & Readout Latency (`FF09_TERM:F000`)

From [`artifacts/twin_parity_report.json`](file:///c:/code%20land/clean-rust/experiments/fabrique-runtime-00/artifacts/twin_parity_report.json):

* **Compiler Parity across ALL `22,320` `TERMINAL_09` questions:** `22,320 / 22,320` exact matches (`0` mismatches; Python `0.47s`, Rust batch `5.0839s`).
* **Neural & Applicability Parity across `138` `FF09_TERM:F000` episodes (`558` premises):**

| Mode | Ep Match | Prem Match | Max Prob Diff | F000 Action Acc | `false_APP` | `false_BLK` | Status Profile | Py CPU (`ms/prem`) | Rust CPU (`ms/prem`) | Speedup vs FF09 Harness |
| :--- | :---: | :---: | :---: | ---: | ---: | ---: | :--- | ---: | ---: | ---: |
| `voice` | 138 / 138 | 558 / 558 | `0.00e+00` | 135/138 (0.9783) | `0/108` | `1/84` | `SINGLE_PASS` | 1.812 | **1.168** (`1.55x`) | **~63x** (vs `73.6 ms`) |
| `hybrid_full` | 138 / 138 | 558 / 558 | `2.07e-07` | 135/138 (0.9783) | `0/108` | `1/84` | `UNCHECKED_HYBRID` | 2.398 | **1.640** (`1.46x`) | **~85x** (vs `140.1 ms`) |
| `hybrid_checked` | 138 / 138 | 558 / 558 | `2.07e-07` | 130/138 (0.9420) | `0/108` | `0/84` | `73 CONSENSUS`, `12 DEFERRED_REVIEW` | 2.479 | **1.659** (`1.49x`) | **~84x** (vs `140.1 ms`) |

*(Timings measure pure CPU readout + applicability arbitration over pre-extracted `FBRT00P1` dual-depth feature packets across 5 iterations = `2,790` premises; end-to-end raw-text execution additionally incurs `LFM3-1.7B-Base` `L14+L15` extraction, measured at `30.63 ms/premise` amortized on GPU in `FF09`.)*
