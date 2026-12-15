# CASTING-PROFILE-COMPATIBILITY-MATRIX-V01

Stage C-05 / C-09 · Attempt `genesis-foundry-i-casting-20261205-v01`

Which execution profiles were qualified through GNRF v2 activation, at what level, and which were not claimed. Each row states the evidence and the scope. A profile not listed as qualified is not claimed.

## 1. Matrix

| Profile | Persistence path | Qualification performed | Result | Scope claimed | Disposition |
|---|---|---|---|---|---|
| Dense raw-exact W1-H / IDX-P1 (C0 reference) | GNRF v1 | Golden suite, v1 comparator | 7,120 / 0 | Inherited reference | Protected incumbent |
| Dense raw-exact W1-H / IDX-P1 (C1 owned) | GNRF v2 | Golden suite via compiled reopen | 7,120 / 0 | Dense, S01 golden population | **Qualified for the golden suite** |
| Slipstream W256 | GNRF v2 | Golden suite via compiled reopen | 7,120 / 0 | Golden suite only | **Qualified for the golden suite** |
| Slipstream W2048 | GNRF v2 | Golden suite via compiled reopen | 7,120 / 0 | Golden suite only | **Qualified for the golden suite** |
| Slipstream W16384 | GNRF v2 | Golden suite via compiled reopen | 7,120 / 0 | Golden suite only | **Qualified for the golden suite** |
| A1-P (affected path) | GNRF v2 | Native affected-path regression (`refinery_a1p`, serial) and impact-codec tests | 66 / 66 | Affected path only | **Affected-path regression only. Not golden-qualified.** |
| W1-E | Inherited | Not newly qualified | — | None claimed | Inherited, unchanged responsibility |
| V3, competitive and exhaustive configurations | — | Not supported | Writer refuses GEN-V3 and entropy-bearing states with "not supported by this format revision" | None | Unsupported, refused explicitly |
| Dense and Slipstream at SCALE100K | GNRF v2 | Fresh-process query parity in the economics records | Query digest identical in all rows | Measurement parity, not golden qualification | Parity observed on the 32-query schedule |

## 2. Reading the matrix

- The four v2 golden rows are four executions of one inherited suite, not four independent qualifications (directive §12).
- A1-P is not golden-qualified. The directive requires full A1-P golden qualification before any A1-P compatibility claim. That was not run. Affected-path regression is recorded and is not a substitute.
- W1-E is inherited. Its own limitations from the predecessor remain (see the residual ledger, R-16).
- The Slipstream unsupported configurations and population-dependent workspace are inherited and unchanged (residual R-17).

## 3. Refusal behaviour

The writer refuses GEN-V3 and entropy-bearing query states with an explicit error. It does not silently serialize them. The v2 opener refuses unsupported required capabilities (control `unsupported_required_capability`, `CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md`).

## 4. Known compatibility defect

`NativeIndex::capabilities()` reports `compiled_format_version: 1` for indexes opened from v2 artifacts. `supported_compiled_format_versions()` correctly returns `[1, 2]`. The defect was found after the measurements and was not repaired in the measured source, so that the release is the measured code. It is residual R-01. A caller that relies on `capabilities()` to learn the artifact format will be misled for v2.

## 5. Not claimed

- Direct mapped or borrowed serving of any profile.
- Concurrent-reader throughput.
- Production lifecycle, operational-corpus behaviour.
- General A1-P compatibility.
- Promotion of Slipstream to default. Dense remains the default execution arrangement.
