# SYNAPSE-LAW-A001

Layer 0 standalone Odin experiment. Proposed evidence, scientific qualification HOLD.

## Reproduce

Use PowerShell 7 on Windows x64 with Odin dev-2026-12 and Python 3 on PATH. From this directory run

    pwsh -NoProfile -File ./build-synapse-law.ps1
    Set-Location C:\orraea-odin-target\synapse_law\run1
    ..\law.exe
    ..\law.exe --timing
    ..\law.exe --byte-flip
    ..\law.exe --tamper-sweep

The default invocation requires the generated inputs.bin in the working directory. It emits JSON on stdout and writes the binary receipt snapshot. Other modes compare against that snapshot. Byte flip must exit 4. Timing requires a Windows host CPU sample at or below 15 percent before and across the timed group. A blocked window supplies no latency evidence. The build script compiles with speed and native CPU code generation, strict vet flags, warnings as errors and default bounds checks. It compares both runs, invokes the independent scalar checker and verifies the SHA-256 manifest. Preserve the output directory before a rebuild if prior attempts are needed.

## Contracts

Import src as a local package. Use encode_dyadic2_checked on weight slices and eval_layer_certified_checked on signed inputs. All dimensions and layers have capacity 64. Invalid lengths, unsupported widths, invalid masks, inverted boxes and range excesses fail closed. The low-level dot and neuron primitives require validated encodings. Prediction inputs are signed 8 or 16 bit, accumulations are machine integers on x64, and every hidden input and reversible coordinate must fit the next signed wire. A final scalar output can be wider.

An active neuron produces m times the value projection plus b. Readout zero disables the entire neuron. The gate acts on an independent projection. GE and LT compare against lo, BAND includes lo and excludes hi, and PARITY selects odd values. This discrete gated model does not approximate the continuous sigmoid with a measured error guarantee. Dyadic dots use AND, population counts and shifts. Readout scaling uses shift-add. Counting, receipt mixing, test construction and learning criteria may use integer multiplication.

Each partial signed projection represents a prefix plus the interval from all unresolved low bits. The sign plane is negative. The router compares challengers' upper limits against the kth lower limit with stable lower-index precedence. Box audits conservatively flag equality. Enclosures of gated sums and hidden boxes may be loose because they discard correlations. Mask bits in a two-layer receipt list hidden units first.

Compaction is valid only within the supplied box. It coalesces identical or sign-reversed value wires under matching gates if their combined readout is representable. Law-LoRA is an additive bank of gates, with exact consolidation where possible. Feistel inversion reverses the second shear before the first. CREDIT searches for one constant F1 bias defect on one coordinate, checks backward F2 consistency and replays the whole training trajectory before committing a unique patch.

## Learner

The fixture generator in oracles/verify_synapse_law.py defines synthetic data since no separate dictionary or data archive accompanied this GO. The gate dictionary is 2x0+x1, x0-x1, x0+x1, x0 and x1. The three competing value projections are 2x0+x1, zero and x2-x3. The linear readout scale is fixed at three. The caller specifies half-space or band search. Exact fits take the upper integer median intercept. Noisy searches snap that median to a grid with spacing 16. The XOR search selects a pair of projections and observed cut points, then applies a fixed sum-in-[1,2) gate with amplitude 64. It assumes XOR structure.

Training uses 64 even records. Thresholds and intercepts are selected only on those records by clipped absolute loss with cap 16. Each proposed residual step must pass all specified odd-record checks, including the raw L1 saving. The 64 odd records share the same first-two-coordinate grid with different ordering and nuisance features. Multi-step admission reuses this validation set. The final 64 fresh synthetic vectors are excluded from fitting and admission. Signal and noise schedules use fixed local random seeds. These are finite regression controls.

## Evidence

| Gate | Result |
|---|---|
| SY-G0 | 64-byte size and alignment, deterministic bytes, no tracked allocations over 10,000 calls per hot path, no leaks or bad frees |
| SY-G1 | 1,024 neuron comparisons across 64 queries. 7,114 of 16,384 projection planes read |
| SY-G2 | 64 exact Top-2 masks and outputs. 2,288 of 4,096 router planes read. 384 of 512 expert calls avoided |
| SY-G3 | 10 to 3 neurons over 200 points. Base plus adapter 4 to 3 over 256 points. No drift |
| SY-G4 | 1,000 four-block round trips. Block 1 coordinate 0 repaired. All 64 unseen trajectories matched |
| SY-G5 | All six fits matched the 64 fresh outputs each. No enclosure misses in 1,000 two-layer tests |
| SY-G6 | 0 of 80 noise banks accepted. 50 of 50 signal fits recovered exact test predictions. Five weak controls abstained. 384 wide queries across six seeds |
| SY-G7 | 549 chained records. Zero oracle mismatches and zero missed tamper probes. Quiet host blocked |

Raw JSON rows contain organ, status, result, auxiliary value and two signed metrics. Negative results encoded in the unsigned result field use two's complement. The CLI chains each receipt in emission order. The Python checker independently computes scalar results and digests, including the 16 neuron outputs per query and test predictions. Native assertions additionally check the reversible and compaction invariants. See NEGATIVE-RESULTS.md for limits.
