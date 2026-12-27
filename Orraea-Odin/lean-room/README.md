# The Lean room

A sealed place where agents run Lean 4 and learn what their proofs really prove, and a search over what Mathlib already has. Two MCP tools, `orraenix_lean` and `orraenix_lean_search`. Lean 4.37.1 with Mathlib v4.37.1. Status: proposed / HOLD, reviewed by AI only.

An agent sends Lean source, or the path of a `.lean` file. It gets Lean's messages and, when Lean accepts the source, a verdict for each theorem:

| Verdict | Meaning |
| --- | --- |
| `proved` | Rests only on Lean's three standard axioms |
| `unfinished` | Uses `sorry` somewhere underneath |
| `assumes` | Leans on other axioms, which are listed. `native_decide` counts |

`own` names the author's definitions and instances inside a statement. The checkers know that a statement was proved, not that it says what was meant: `2 + 2 = 0` is provable after redefining `+`.

## How a visit goes

1. Lean runs the source in a box.
2. The compiled result is copied into a second box. The judge (`lean/Judge.lean`) checks every new declaration again with Lean's kernel, on top of clean libraries and without the author's notation, tactics or settings. It prints the statements and finds the axioms.
3. The proved theorems, with everything they rest on, go to `con-leche`, a separate checker that ships with Lean. It starts from nothing and trusts neither Mathlib nor the first kernel.
4. Both boxes are deleted.

## The search

`orraenix_lean_search` finds declarations by words: `infinite primes`, `Finset sum comm`, `a * b = b * a`. It gives the exact name, the import it needs, the statement and the comment. It takes under a second and does not run Lean.

`lean/Index.lean` makes the list, 404,099 public declarations of Lean's basics (`Init`, `Std`), Batteries and Mathlib. Names and imports come from the compiled libraries; statements and comments are cut from the source, so a statement leaves out the `variable`s of its file. For a name that Lean generated, `made_from` shows the declaration it came from. The search matches words, not meaning.

## The hosted agents

ChatGPT and Gemini reach the room through their Workbench connections, by `hosted.py`. Two things differ there. They send the source itself and cannot name a file on this computer. And those connections answer one call at a time, so a proof that is not ready within 4 seconds is answered with a ticket, which the agent sends back later to collect the result.

## The box

A new Windows app container for each run, inside a job (`src/box.odin`). The program has no network, cannot start other programs, sees none of our environment variables, and cannot open the user's files. It can read Windows, Lean and Mathlib, and write to its own folder. It may use the seconds asked for (at most 300), 256 MB of writing, and the memory the computer can spare: 2 GB always stays free for other programs, and 12 GB is the most.

One visitor at a time, across all agents. A visitor waits up to 4 minutes.

## Cost

Measured on this computer: no imports about 2 s; `Mathlib.Data.Nat.Prime.Infinite` 9 s and 2.5 GB; real numbers with `nlinarith` 11 to 13 s and 2.7 GB. All of `import Mathlib` needs about 9 GB.

## Limits

- **`import Mathlib` has not passed inside the room.** The computer could spare 5 to 6 GB when it was tried, so it stopped with `stopped_memory`. The same source took about 32 s and 8.5 GB outside the sandbox. `python check.py whole_mathlib` tries it again.
- `own` covers what the author defined. It does not explain Mathlib's definitions, such as natural-number subtraction stopping at 0.
- The judge reads the compiled file with Lean's own loader. A deliberately corrupted file could attack that loader. The damage would stay in the second box, but its verdict could be wrong. The room is safe for careless and cunning source; it does not claim to survive a loader exploit.
- App containers share the Windows kernel. This is not a virtual machine.
- Only `theorem` and `axiom` are reported. A proof written as `def` or `example` gets no verdict.
- Agents that run on this computer can still run Lean outside the room. A verdict counts only if it came from the tool.
- Hosted tickets are lost when their connection restarts. The agent then sends the code again.
- When this computer is nearly full, even small parts of Mathlib stop with `stopped_memory`, or the room answers `BUSY`. The search still works.

## Build and check

```powershell
powershell -File build.ps1 -Install
```
```powershell
python check.py
```

Lean and Mathlib are in `C:\orraenix-lean` (about 11 GB). Lean's Windows archive was checked against SHA-256 `a1e619c20898254ca487566410ff56fcaf896c8ce7e93a6dcd73119dcd66bdc1`; Mathlib is commit `58f6e1abecd1dd1ec62c854c5c1d0aa266502bcf` with its prebuilt files from `lake exe cache get`.

`python program-infrastructure\orraenix-rooms-v01\connect.py orraenix-lean` connects Claude Code, Codex, opencode and Antigravity. With `--undo` it removes the entry.

`python connect_hosted.py` connects ChatGPT and Gemini, and `--undo` puts their launchers back. Both take effect when the scheduled tasks `ORRAENIX-Workbench-Tunnel-R02` and `ORRAENIX-Gemini-Gateway-R01` restart. A change to `hosted.py` goes live only through this script, because the launchers check its SHA-256; if the check fails, the Workbench starts without the Lean room.
