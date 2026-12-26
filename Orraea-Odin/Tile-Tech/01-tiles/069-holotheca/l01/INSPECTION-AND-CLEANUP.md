# Inspection and cleanup, HOLOTHECA L01 life cycle, 2026-12-25

One AI wrote the layer, the tests, the Python check and this page. None of it is an independent review.

## Inspected

- L00 before anything was written: commit, checkpoint, pins, page reclaiming, recovery, the operation log and its formats.
- The path of every claim: that the pin is gone after a build, that commits are collected from the moment of the pin, that the check
  compares with a bank built from nothing, that marks say what was done and not more.
- The cycle against `SEMANTICS.md`, line by line, and the harnesses as well as the engine.

## Found and repaired

| Where | Defect | Repair |
| --- | --- | --- |
| First rules page | A bank had to stand still while it was checked | The check works on a copy; the bank goes on following commits |
| Layer | A missed commit during a later check counted as a failed attempt of a published bank | It is treated like any other live bank |
| Layer | `pump` with a budget of 0 never finished catching up | At least one link per call |
| Layer | `recheck` during a check did nothing and said Ok | It asks for another check after this one |
| Layer | A commit missed before `retry` used up the new attempt. One script of 400 showed it | `retry` looks for missed commits first |
| Layer | The default let a pin outlive 65,536 commits, which could hold over 6 GB | 4,096 commits, about 400 MB |
| Audition | Counters that stop at both ends came back to zero and passed | It compares with other links still in the bank |
| Audition | 512 links hid state that repeats every 256 calls | 509 links |
| Native tests | Nobody noticed marks that ran ahead of the work | `marks_do_not_run_ahead` |
| Python check | Deleted relations were still used; IDs of rolled-back transactions were not given out again after reopening | Model follows L00's rules |
| Planted bugs | A timed-out test program was left running | The program is started directly, so ending it ends it |
| Planted bugs | The unchanged copy failed too, because 8 seeds never made an overfull bank. "49 of 49 caught" was worthless | Overfull banks are common now and more seeds run. The next round caught 47 of 49; the two misses were real and are the marks above |

## Changed in L00

Nothing. `build-l01.ps1` compares its sources and the sealed checkpoint with their manifests before every run.

## Run again after the last repair

Everything in `build-l01.ps1`. The figures are in `GATE-RECEIPT.json`.

## Unresolved

- No HOLO maker has gone through the slot, so nothing here says whether a HOLO bank is useful.
- A maker that is wrong in the same way every time passes the check. `audition` finds only some of those.
- `audition` does not try `takes`, and cannot see counters that fill up only above 131,072.
- A layer kept open across closing and opening its database can be fooled if another user of the new handle holds the same pin slot
  at the same revision. The rule is to close the layer first.
- Power loss is as untested as in L00. Banks are not on disk, so it cannot damage them.
