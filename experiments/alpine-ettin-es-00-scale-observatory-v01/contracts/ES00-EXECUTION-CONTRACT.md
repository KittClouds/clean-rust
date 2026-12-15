# ES-00 execution contract: The Scale Observatory

Campaign `alpine-ettin-es-00-scale-observatory-v01`. Authorization `OWNER_GO__ALPINE_ETTIN__ES00__FROZEN_MECHANISM_SCALE_OBSERVATORY`.
Qualification **HOLD**. Authority **proposed**. Single AI agent, no subagents. Independent expedition; CW3 untouched.

## 1. Scope
Scale existing admitted mechanisms along one axis at a time, then study selected interactions near observed transitions. No new
mechanism, no new architecture, no training, no new constructive operators. Harness code that loops an admitted mechanism over
more components (for example the AE-04R pairwise composition recursions generalised to m components with unchanged semantics)
is declared as harness generalisation and parity-checked against the admitted pairwise code at m = 2.

## 2. Instruments and admission
Instruments are imported read-only from the AE-03, AE-04 and AE-04R workspaces. Each is admitted only after source hashes are
matched to that campaign's frozen source manifest, where one exists, and a small fixture reproduces its historical exact or recorded
values. Mismatches are recorded; such an instrument is not scaled (stop rule G0/G1). The AE-04R source is admitted read-only
at its current generation (including Reconciliation 01). Its Library registration is unresolved and is not touched.

## 3. Resource envelope (cumulative for this campaign)
| Resource | Ceiling | Operational rule |
|---|---|---|
| Wall clock | 6 h, 20 % reserved for verification and registration | stage journal records elapsed time |
| GPU | 1 h | Not planned. Learned proposal inference runs on CPU. |
| Incremental host commit | 6 GiB ceiling | Per-cell cap 4096 MiB (raised from 2048 before principal execution after the owner freed host memory). Before each cell: system commit headroom must be at least cap + 1536 MiB, else RESOURCE_STOP (headroom). |
| GPU memory | 4 GiB | not used |
| Disk | 10 GiB | Raw data and inventories go to `D:\Kinetic-Kammi\Research-Banks\ETTIN-ES-00`; measured at close |

First preflight on 2026-12-08: about 5.0 GiB of physical memory and 6.3 GiB of commit headroom were free (memory load 84 %). The owner then closed a browser that was using unusual amounts of memory. The recorded preflight shows 14.6 GiB physical and 19.1 GiB commit free (load 55 %). The GPU already had 4.2 GiB in use by other processes. The effective envelope is therefore stricter than the ceiling.
Every principal cell runs in a fresh child process under `es00/supervisor.py`, which:
- polls the child PID's working set and commit;
- enforces the wall deadline and the memory cap by killing only that PID.

Unrelated processes are never terminated.

## 4. Stop rules (per ladder)
Stop when the next level does not fit the headroom, the cell exceeds its deadline, exact-reference agreement fails, or numbers become unstable. The last successful point and the first blocked point are recorded. An unexecuted point is "Not executed", not a failure.
One bounded repair per seam is allowed, and it is versioned.

## 5. Measurement vocabulary
These are kept separate:
- nominal space size;
- visited states;
- scored candidates;
- retained state (logical bytes);
- process memory (working set and commit, MiB);
- wall time;
- process CPU time;
- task outcome (identification, risk, regret).

Timing is provisional: the host is busy, so background load is recorded.

## 6. Prohibitions
- No CW3 changes, constructive synthesis, macros, probes, retraining or broad hyperparameter search.
- No EMS, WhiteMatter or Ark integration.
- No protected confirmation data and no promotion.
- No Git commit or push.
- No repair of predecessor Library records.
