# ORRÆA Eyes

Greenfield Odin foundation for the CHIASMA and Five Eyes line. The package is
being advanced one sprint at a time; later layers remain locked until the
current sprint's functional and independent-oracle gates pass.

## Sprint E0: numerical bloodstream and folded geometry

E0 contains two packages:

- `eye_arith`: exact signed 640-bit dot accumulation on a fixed binary grid,
  correctly rounded binary32 output, outward binary64 intervals, fused product
  enclosures, and a strict RN32 ordering guard.
- `chiasma_core`: validated sparse transitions, endpoint-factorized interval
  bounds, asynchronous micro-zonotopes, rectangular support bounds, exact
  integer Farkas certificate verification, and a two-sided lens fence.

The transition producer checks finite values, sorted complete edits, raw-bit
identity (including signed zero), and before/after roots in one cache-linear
pass. Its rolling root is a deterministic producer fingerprint, not a
cryptographic commitment. The consumer applies sparse edits in place and can
produce a read-only delta without allocating.

## E0 verification

Run the pinned toolchain build and gates with:

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

The script writes only to `C:\orraea-odin-target\orraea-eyes\e0` and the
append-only development-run directory. It runs the exact arithmetic/core test
packages, builds the candidate CLI, repeats each CLI evidence generation, and
compares candidate bytes before invoking the clean-room Python verifiers.
Functional evidence contains no timing or wall-clock fields; resource data is
kept in a separate ledger.

The current E0 candidate evidence reports:

- F01-R: 144 rows over DEV, SELECT, and STRESS; zero exact 640-bit or RN32
  mismatches against the frozen fixtures.
- Endpoint and geometry controls: 58,310 endpoint cases, 65,812 exhaustive
  corner cases, and zero reported or independently checked bound violations.
- Farkas controls: 256 seeded cases, 1,024 valid certificates checked by both
  runtimes, and 1,280 corrupted certificates refused.
- Hot-path tests: 1,000 tracked iterations with zero allocations, bad frees,
  and outstanding tracked bytes in each arithmetic/core test package.
- Repeated evidence files are byte-identical. Qualification remains `HOLD`.

These are implementation and oracle results for E0 only. They do not qualify a
retrieval system or make claims about later cooperative, physical, or
developmental eyes. No later sprint begins until E0's sealed receipt and
registration are complete.

## Evidence and limits

The frozen F01-R fixtures are read-only inputs. The expected results are
computed independently with Python `Fraction`; the Odin CLI does not contain
fixture answer labels. Separate Python verifiers reconstruct the seeded Farkas
cases and exhaustively check the emitted zonotope/support evidence. A passing
test suite is not a qualification decision; the campaign remains proposed and
scientific qualification remains `HOLD`.
