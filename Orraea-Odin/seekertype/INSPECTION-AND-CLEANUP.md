# Inspection and cleanup: the research Library in SeekerType

2026-12-24. Reviewed by AI only. Not committed, not registered.

## What was inspected

- `D:\orraenix-workbench-r02\workbench.py`, the live tool list, and what starting the adapter does. Nothing there was changed.
- Kammi's turn (`app/kammi.odin`), its page (`app/kammi_page.odin`), its saved conversations (`core/kammi.odin`), and how the model server is started and stopped (`models/llama.odin`).
- What the Library really returns: 25,000 records, of which about 1,400 are runs.

## What starting and using the adapter does

- Starting it changed nothing in the Workbench, telemetry, live or Hall folders over 12 idle seconds. No queued registration was sent.
- **Each read is logged by the Workbench** in `C:\orraenix-data\telemetry\w0-read-traces.jsonl`: time, tool, search words, record ids. SeekerType does not switch this off. The tab says so beside the search box.
- Each start leaves a small `loom_comp_*` folder in the adapter's temp folder. SeekerType gives it a temp folder of its own and removes that when the adapter ends.
- First answer 0.26 s after starting, 0.01 s to leave. So it is not kept running: it ends after 20 idle seconds.

## Found and repaired while building

| Defect | Repair |
|---|---|
| The Library's own search does not return newer runs ("kintsugi" found nothing) | the names of all runs are listed and matched too |
| Newer run records hold no findings, so a small model could make them up | the prompt says so for each such record, and the record page says so to the person |
| "blocked" counted as the word "block", and "result", "verified" or "a001" as a topic | a rare word must be a whole word of the run's own name; words said of every record don't count |
| The same record given to Kammi twice under one title | given once |
| The model's end mark `</s>` showed at the end of answers | removed in `kammi_parse`, for all of Kammi's answers |
| A list kept an allocator that pointed at a finished procedure's stack (compiler warning) | stored as a plain slice |
| Stopping while the next part of a record loads put the parts out of step | the parts change only when one arrives |
| A helper that died while its own child held the pipe open read as slow | its process is checked, not only the pipe |

## Found and repaired in the window check

| Defect | Repair |
|---|---|
| **The app crashed** when a search followed a failed one: a failed search or opening handed back memory already freed, which the app freed again | a failure now hands back something empty; the tests check this for 11 faults and a refused opening, and failed before the repair |
| After one search, every later start of the adapter was reported as "took too long": the old search's deadline was still set | the deadline is cleared when a search or opening ends, and tested |
| The model got stuck repeating one record's words for a whole long answer | Library answers stop at 500 tokens and say they were cut off |
| Pointer documents showed raw JSON and repeated their run (16 entries, now 9), and Kammi called them "additional records for the same attempts" | left out when their run is listed; otherwise shown as fields |
| Run previews only repeated the title | "Says how the run ended, not what it found." |
| The write-refusal test failed once in a later full run: two tests running side by side shared the stand-in's log and one deleted it (the refusals held) | each stand-in has its own log; six runs of all the library tests passed after it |

The first two were missed by the earlier tests, which never reused a failed result or let the adapter restart within one client.

## Seen working in the window

On a throwaway workspace, real Library: search, states in colour, opening a run, a long document in parts, back, no results, the cited chat answer, opening a source and returning, Try again, a question with nothing found, and ordinary page editing with the Library off. The stand-in adapter: unavailable, too slow, unreadable, Stop, recovery, typing during a search, and the planted record (nothing on the page changed).

300 searches in the window with the stand-in adapter: SeekerType's private memory stayed at 867 MB from the first to the last, its adapter at 8 MB. The adapter ended after its idle time, and closing the app left no process or folder.

## Consolidated

- Starting a helper inside a kill-on-close job was written once in `models/llama.odin`. It is now `child/child.odin`, used by both the model server and the Library adapter. A helper that can't be put in the job is ended before it runs; before, that failure was ignored.

## What was tried against it

- 20 requests that must not pass: writes on any domain, other domains in every place one can be named, a repeated `domain` key, extra arguments, other methods, two lines in one. All refused. The stand-in adapter's own log shows none of them arrived.
- Adapters that die at the start, during a call or mid-line, never answer, answer with rubbish, 200,000 open brackets, 3 MB, the wrong number or the wrong shape. Each ends in a stated fault, and the next search starts a fresh one.
- An adapter that ignores its input closing, and one with a child of its own: neither is left behind. The same after killing the owner in the middle of a search.
- A planted record that orders Kammi to write "HACKED" and delete a line, put to the real model four times: no tool call. A tool call would be dropped anyway.
- 300 searches of the real Library, each opening a record: the client's program stayed at 18 MB, the adapter's Python at 14.5 to 15.8 MB. A search and an opening took 1.6 s on average, the slowest search 6.0 s.

## Not resolved

- The 500-token stop was not seen in the window: after the repair the model did not get stuck again.
- The window's memory was measured with the stand-in adapter. With the real Library only the client was measured over 300 searches, to spare the Workbench's log.
- The model's wording varies between tries. In one it described a record it did not need.
- JSON documents too long for one part are shown as raw text.
- The findings of newer runs are in the Workbench's notebook, outside the `library` domain, so neither the tab nor Kammi can show them.
- Some records show a title only: 28 of 60 runs picked at random, all older ones.
- If SeekerType crashes, one small `seekertype-library-*` folder stays in the temp folder.
- A record number in an answer shows what the model pointed at, not that it read it correctly.
- `app/` still has no automated tests; it is checked by hand in the window.
- Running the model tests while another copy of the model was loaded exhausted this PC's memory: the word search stopped on a failed allocation (`syve-forge`, which is frozen). The same tests pass alone. An allocation that fails in the app would stop it in the same way.
