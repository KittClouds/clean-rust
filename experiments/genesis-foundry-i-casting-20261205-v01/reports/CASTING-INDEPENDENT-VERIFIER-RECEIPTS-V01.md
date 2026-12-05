# CASTING-INDEPENDENT-VERIFIER-RECEIPTS-V01

Stage C-04 (The Assayer) · Attempt `genesis-foundry-i-casting-20261205-v01`

## 1. Instrument

- Script: `scripts/verify_casting_representation.py` (Python standard library). Its v2 decoder `decode_v2` does not call the GENESIS runtime.
- The v1 side uses the inherited independent verifier `reference/scripts/verify_refinery_snapshot.py`, which the release copies into `release/VERIFICATION-TOOLS`.
- Interpreter: Python 3.13 on Windows 11 Pro 10.0.26300, x86-64.
- Tested platforms: this one only. No other platform was tested.

## 2. Receipts and outcomes

| Population | Receipt | Canonical metadata equal | Canonical state equal | Negative controls | Mode |
|---|---|:---:|:---:|---|---|
| S01 (150 docs) | `receipts/independent/s01-paired-representation-v01.json` | yes | yes | 14 of 14 as expected | Full |
| LONGPROSE (101 docs) | `receipts/independent/longprose-paired-representation-v01.json` | yes | yes | 14 of 14 as expected | Full |
| SCALE100K (100,000 docs) | `receipts/independent/scale100k-paired-representation-v01.json` | yes | yes | not run at scale | Comparison-only |

Malformed-artifact controls v02, run on the v2 artifacts of S01 and LONGPROSE: 9 of 9 as expected in each (`receipts/independent/s01-malformed-controls-v02.json`, `receipts/independent/longprose-malformed-controls-v02.json`). Section 1 of `CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md` maps these to the directive matrix.

The 14 v01 negative controls on the small fixtures were: unsupported version, duplicate required section, overlapping ranges, out-of-range reference, overflowing offset, truncated artifact, unaccounted trailing data, excessive record count, invalid string length, invalid UTF-8, rehashed impact change (detected), changed metadata identity (detected), and two whole-artifact-root rejections of rehashed alterations.

## 3. SCALE100K execution history

The ledger (`receipts/resource/execution-ledger.jsonl`) records every SCALE100K verifier launch. None of the first three full-validation attempts produced a receipt.

| Ledger label | Time (UTC) | Status | Exit | Elapsed | Peak process-group commit | Outcome |
|---|---|---|---|---:|---:|---|
| `independent-scale100k-decoder` | 10:49:18 | timed_out | 1460 (supervisor timeout code) | 901.2 s | 3,095 MiB | Full validation did not finish within the 901 s limit. Stdout and stderr logs are empty. |
| `independent-scale100k-compare-r2` | 10:52:26 | failed | −1 (`4294967295`) | 134.0 s | 1,011 MiB | Failed. No runner error recorded. Stdout and stderr logs are empty. Cause not established. |
| `independent-scale100k-compare-r3` | 10:57:11 | failed | −1 (`4294967295`) | 247.7 s | 1,078 MiB | Failed. No runner error recorded. Stdout and stderr logs are empty. Cause not established. |
| `independent-scale100k-compare-r4` | 11:00:24 | passed | 0 | 139.6 s | 4,519 MiB | Comparison-only run. Produced the canonical digests in `scale100k-paired-representation-v01.json`. |

Interpretation:

- The full-validation decoder cannot be claimed as completed at SCALE100K. Its timeout is recorded and retained.
- r2 and r3 are unexplained. Their logs are empty, so the cause cannot be read from the record. Stating a cause would be a guess, so none is given. These runs remain as failed attempts in the Library.
- r4 is the only SCALE100K verification that passed. It ran in the comparison-only mode: deep structural validation and BLAKE3 section recomputation were disabled, and negative controls were not run.

## 4. Independence limits

- The v2 decoder was written against `GNRF-V2-FORMAT-SPECIFICATION-V01.md`, and the writer is in the GENESIS source. The two can share a misreading of the specification. The independent decoder reduces but does not remove that shared risk. The paired canonical equality is evidence of consistency between two implementations, not proof of the specification's correctness.
- The v1 side reuses an inherited verifier, which the directive's independence language does not exclude but does not make fully independent of the GENESIS v1 design.

## 5. Gate consequence

- C-G4 (independent representation verification) is established at S01 and LONGPROSE with full verification.
- C-G4 is partial at SCALE100K: comparison-only, with a full-validation timeout and two unexplained failures.
