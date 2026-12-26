# echomantia-a001

An integer-only Odin library that learns the shape of an unknown graph by sending probes into it and listening. It never
sees the graph. Every question goes through six callbacks (`Probe_Port`), and every call is counted and billed.

Status: **proposed, HOLD, checked by AI only.** Read `NEGATIVE-RESULTS.md` before quoting any figure from `RESULTS.md`.

## Build and check

```powershell
powershell -ExecutionPolicy Bypass -File build-echomantia.ps1
```

Needs Odin dev-2026-12 and Python 3. Output goes to `C:\orraea-odin-target\echomantia`.

| Command | Does |
|---|---|
| `echomantia.exe --out-dir DIR` | runs gates EC-G0 to EC-G4; writes the raw JSON and a snapshot |
| `--out-dir DIR --byte-flip` | damages one byte of the snapshot and loads it; exits 4 |
| `--out-dir DIR --tamper-sweep` | damages every byte in turn |
| `--out-dir DIR --timing` | times the seven operations |
| `--load FILE` | checks a snapshot; exits 0, or 4 if it is damaged |

## Layout

| Path | Contents |
|---|---|
| `src/echo_types.odin` | receipts (64 bytes), charts (1,216 bytes), the probe port |
| `src/echo_signal.odin` | wall ranging, waves, the 31-chip coded pulse, Walsh-Hadamard transform |
| `src/echo_spectral.odin` | arithmetic mod 257 and 263, recurrence recovery, Hankel rank |
| `src/echo_aperture.odin` | six ways of looking, and telling two worlds apart |
| `src/echo_chart.odin` | charts, cube coordinates, routing, bottleneck search, local revision |
| `cold/` | snapshot file with a SHA-256 seal and a replayed receipt chain |
| `world/` | the hidden graphs that answer probes in the tests |
| `gates/`, `cli/`, `tests/` | measurements, command line, unit tests |
| `oracles/verify_echo.py` | independent checker, Python standard library only |
| `trials/mutants.py` | 36 deliberate faults |

## Choices the brief left open

- **One launch reports both primes.** `emit_linear_mod` returns the same echo mod 257 and mod 263 and is billed once.
  Billing each prime separately would add 1 to every revision cost in `RESULTS.md`.
- **Pulses split in half.** A still pulse sends half its height each way, so half the launched peak arrives. The noise
  trials use this too.
- **Degrees that are not powers of two.** The rounded wave divides by a shift. A port with fewer neighbours than
  `2^deg_shift` counts itself for the missing ones, so a flat field stays flat.
- **"Too short" and "not linear" are different refusals.** A linear world of N ports needs a recurrence of at most N
  (2N for a wave). A series long enough to show one that still has none is `REFUSED_NON_LINEAR_DRIFT`; a shorter one is
  `REFUSED_INSUFFICIENT_LEN`. Silence is always too short.
- **Revision listens once.** The world must hold still during one call. Coordinates are dropped when an edge changes;
  call `chart_embed_partial_cube` again.
- **"Cannot tell apart" is not "the same".** `REFUSED_AMBIGUOUS_LABEL` only says no probe differed. `ISO_REFUSED` is added
  when both charts are proved to be the complete cube of the same dimension.
