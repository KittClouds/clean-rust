# Inspection and cleanup: Lean room v0.1.0, 2026-12-26

Reviewed by the AI that built it. No human or second agent has checked it.

## Inspected

- The two existing notebook rooms: server loop, connector, check. The connector is reused and now takes a server name.
- Lean 4.37.1's own `Replay`, `LeanChecker`, `LeanExport`, `CollectAxioms` and `Environment` sources, before relying on them.
- Every claimed path from the installed program, through `check.py`. Each attack in the escape group was first shown to work without the sandbox, except three that would have written into Lean's, Mathlib's and the room's folders.

## Defects found and repaired

| Defect | Repair |
| --- | --- |
| A redefinition named `_weird` was missing from `own`, so a false-looking `2 + 2 = 0` seemed clean | `own` is no longer filtered |
| Under `prelude`, a file could declare its own false `propext`. The code let any axiom of that name pass as standard. Found by reading; the test was not run on the old build | An axiom made in the file is never standard |
| `(2 : Fin 4) + 2 = 0` was printed as `2 + 2 = 0` | Numbers and coercions are printed with their types |
| Private theorems, and unmarked ones in the module system, could be left out. Found by reading | They are judged under the name the author wrote |
| Running out of memory was reported as an ordinary error | Reported as `stopped_memory`, with how much could be spared |
| Containers did not start: no registration, then no `LOCALAPPDATA`; the judge could not start a helper to find Lean | Registered for each run and removed after it; both settings are passed in |

Taken back: I blamed Windows error reporting for a slow crash and switched it off. The cause was Lean printing an endless stack trace, with or without the sandbox. The change was removed and a real crash is tested instead.

Three Mathlib loads at once, during early measurements outside the room, ran this computer short of memory. That is why visitors take turns and 2 GB is kept free.

## Last run

`protocol`, `verdicts`, `disguises`, `errors`, `hacks`, `escapes` (18 attacks), `turns`, `mathlib`, `real_numbers` and `limits` pass on the installed build. `whole_mathlib` was **not checked**: too little memory was free.

## Removed

The downloaded archives, the Mathlib download cache, practice copies of the agents' settings, and every run folder and container.

## Open

- `import Mathlib` inside the room.
- The loader and shared-kernel limits in the README.
- `con-leche` reads the declarations that the judge exports, so it checks the mathematics independently but not the judge's reading of the file.
- Not registered in the Library and not committed.

## Second round, v0.2.0, 2026-12-26: search, ChatGPT and Gemini

Inspected: both hosted launchers, the instruments they load, their SHA-256 pins, and the tunnel's one-call-at-a-time loop. `workbench.py` and the instruments were left alone, so Codex, which starts them itself, does not get the tools twice.

| Defect | Repair |
| --- | --- |
| Generated names showed the text of another theorem as if it were theirs: `AddCommute.eq` appeared with a multiplicative statement | The written name is compared with the real one; generated names say `made_from` |
| Every search result carried a `deprecated` field, also when it was false | A note appears only when it applies |
| With the computer nearly full, the room told agents to import less, though their import was already small | It says the computer is short of memory and to try again |
| When the judge had no memory left, the answer was an empty "could not be read back" | It says why |

Tested before going live: `connect_hosted.py` on copies (connect, connect again, undo; the originals came back byte for byte), and copies of both launchers beside the live ones. ChatGPT's list went from 70 to 72 tools and Gemini's from 56 to 58. Both connections were then restarted once.

Not tested: a call made from inside ChatGPT or Gemini themselves.

All groups except `whole_mathlib` pass on the installed build: `protocol`, `verdicts`, `disguises`, `errors`, `hacks`, `escapes`, `turns`, `limits`, `mathlib`, `real_numbers`, `search` and `hosted`. Several first failed because the computer was nearly full (1 to 3 GB to spare) and passed when about 5 GB was free. The `hosted` check itself was wrong twice, by assuming how long proofs take; it now uses proofs of a fixed length. Three Mathlib proofs collected by ticket passed on the build before the last two changes of wording.

Open from this round:

- The search was checked on 301 evenly spaced names from `Init`, `Batteries.Data`, `Mathlib.Order` and `Mathlib.Data.Nat`: each exists in the module given. Statements were compared by eye on a few dozen results only.
- `import Mathlib` now needs a restart of the computer first: the page file was raised to 48 GB, which takes effect then. One try before the restart ended at the time limit.
