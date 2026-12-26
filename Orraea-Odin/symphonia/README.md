# SYMPHONIA a001

An integer coprocessor for time, written in Odin. It watches a stream of feature bits, finds the rhythms in it,
learns which features follow which rhythm, works out when work is due, sends the order over a noisy line and runs
it only when no conflicting node can be running. Nobody tells it a period, a phase or a membership.

Standing: engineering result, **proposed / HOLD**. Synthetic data only. Written, run and reviewed by one AI; nobody
has verified it independently, and it is not cleared for production.

## Use

```odin
import sy "../symphonia/src"
s: sy.Symphonia               // about 37 KB, no pointers
sy.sy_init(&s, &config, seed) // config: gates/pipe.odin, pipe_config
out := sy.sy_tick(&s, &config, feature_bits, line_noise, clock_steps) // once per tick; out.ran = tasks run now
```

Every faculty can also be used alone; see `FACULTY-LEDGER.json` for files and gates.

## Rules the core keeps

- Whole numbers of fixed width. No floating point and no divide instruction (checked in source and in the assembly).
- No allocation: every core procedure uses a calling convention that has no allocator.
- Every loop has a bound. What does not fit is refused with a status, never rounded away silently.

## Layout

| Path | Content |
|---|---|
| `src/` | the core |
| `cold/` | saving and loading through the Mnemosyne cold format (read-only dependency) |
| `gates/`, `cli/` | test worlds, controls, tournaments, gates and timing; may divide and allocate |
| `tests/` | unit tests, including the allocation trap and 4000 damaged states with valid hashes |
| `python/` | second implementation of the rules, assembly scan, planted faults, sealing, inherited crucibles |
| `receipts/` | tuning rounds, all attempts including failed ones, final outputs |

## Build and check

```powershell
.\build-symphonia.ps1
```

Takes about three minutes. Output goes to `C:/orraea-odin-target/symphonia/final`. Read `RESULTS.md` first, then
`GATE-RECEIPT.json`, `NEGATIVE-RESULTS.json` and `LIMITS.json`.
