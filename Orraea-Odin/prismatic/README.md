# PRISMATIC a001 and Ω-V2

An integer engine, written in Odin, that decides what can be known from the readings at hand, says why when it cannot,
orders the cheapest experiment that would help, and acts only when every world still possible agrees.

Standing: engineering result, **proposed / HOLD**. Synthetic data only. Written, run and reviewed by one AI; nobody has
verified it independently, and it is not cleared for production.

## Use

```odin
import pr "../prismatic/src"
o: pr.Observer                                   // linear part alone
_ = pr.observer_init(&o, 48)                     // 48 hidden bits
_, _ = pr.observe(&o, {mask = m, parity = p, domain = 3})
d := pr.target_query(&o, q)                      // value and the readings that prove it, or a witness that it is open

// The whole loop. It never touches the world: it hands out orders and is told what came back.
// `m: pr.Prismatic` is the saved part, `bench: pr.Bench` is working space, `config: pr.Pr_Config` as in gates/pipe.odin.
_ = pr.pr_init(&m, &config, &bench)
order := pr.pr_next(&m, &config, &bench)         // CALIBRATE, PROBE, ACT, COMMIT, or REFUSE with a reason
_ = pr.pr_feed(&m, &config, reading)             // after a COMMIT: pr_feed_deed with the outputs seen
```

Every faculty can also be used alone; `FACULTY-LEDGER.json` lists files, gates and limits.

## Rules the core keeps

- Whole numbers of fixed width. No floating point and no divide instruction (checked in source and in the assembly).
- No allocation: every core procedure uses a calling convention that has no allocator.
- Every search has a work limit. A stopped search says so and never counts as proof.
- "Certified" always means: relative to the admitted mechanisms and the stated fault and change budgets.

## Layout

| Path | Content |
|---|---|
| `src/` | the core |
| `cold/` | saving and loading through the Mnemosyne cold format (read-only dependency) |
| `gates/`, `cli/` | test worlds, plain reference solutions, gates, tournaments, timing; may divide and allocate |
| `tests/` | unit tests, including the allocation trap and 1500 damaged states with valid hashes |
| `python/` | second implementation, inherited figures, assembly scan, planted faults, sealing |
| `receipts/` | tournament rounds, all attempts including failed ones, final outputs |

## Build and check

```powershell
.\build-prismatic.ps1
```

Output goes to `C:/orraea-odin-target/prismatic/final`. Read `RESULTS.md` first, then `GATE-RECEIPT.json`,
`NEGATIVE-RESULTS.json` and `LIMITS.json`.
