# SUPPORTED-CONFIGURATIONS · The Casting release

Attempt `genesis-foundry-i-casting-20261205-v01`. A configuration is listed as supported only where the evidence below shows it. Anything not listed is not claimed.

## 1. Persistence formats

| Format | Identifier | Status |
|---|---|---|
| GNRF v1 | `GNRF0001`, 156-byte header, JSON sections | Canonical production format. Unchanged. |
| GNRF v2 | `GNRF0002`, 40-byte superheader, two sections | Developmental. Owned decode. Scope in §3. |
| GNRF v2 bounded staging | Not implemented as a retained path | Not established (C2). |

## 2. Execution profiles through GNRF v2 activation

| Profile | Golden suite through v2 | Status |
|---|---|---|
| Dense raw-exact W1-H / IDX-P1 | 7,120 checks, 0 mismatches | Qualified for the golden suite |
| Slipstream W256 | 7,120 / 0 | Qualified for the golden suite |
| Slipstream W2048 | 7,120 / 0 | Qualified for the golden suite |
| Slipstream W16384 | 7,120 / 0 | Qualified for the golden suite |
| A1-P | Not golden-run | Affected-path regression only (66 of 66 serial); not golden-qualified |
| W1-E | Not run | Inherited, not newly qualified |
| V3, competitive, exhaustive | Not supported | Refused explicitly by the writer |

The four v2 golden rows are four executions of one suite. They are not 28,480 independent cases.

## 3. Populations

| Population | Documents | Format scope |
|---|---:|---|
| S01 | 150 | Full independent verification; golden population |
| LONGPROSE | 101 | Full independent verification |
| Historical SCALE100K | 100,000 | Persistence and activation measured; independent verification comparison-only |
| Slipstream synthetic 100K | — | Not executed |
| Slipstream synthetic 1M | — | Not executed |

## 4. Platform and toolchain

| Item | Value |
|---|---|
| Operating system | Windows 11 Pro 10.0.26300 |
| Architecture | x86-64 |
| Python (verification tools) | 3.13 |
| Rust build | `cargo --locked --offline`, release profile, features `refinery_diagnostics,slipstream` for the golden binary |
| Other platforms | Not tested. No portability claim. |

## 5. Admission limits

Admission limits are supplied by the caller through `CompiledAdmissionLimits`. This release does not fix production limits. The runtime materialization estimate for SCALE100K is 452.6 MB, which a caller must admit explicitly. The estimate is a model, not an allocator bound (`reports/CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01.md`).

## 6. Not supported

- Direct mapped or borrowed serving.
- Any configuration of the Slipstream profile beyond the three window widths listed.
- Concurrent-reader throughput, operational-corpus workloads, production lifecycle.
- Any GNRF v2 artifact at a population not listed in §3 as measured.
