# SYVE pure-CPU climb: closeout V01 (a014–a022)

- **Date:** 2026-12-17
- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Operator:** Frizz (owner decision, "Path 1A")
- **Status:** `CLOSED_AS_CLIMB` · `proposed` / `HOLD` · documentation only, no source edits, no freeze files written in this step
- **Repository HEAD at closeout:** `7901688e`

## 1. Active lexical incumbent

| Ring | Package | Attempt | Artifact | sha256 | Status |
|---|---|---|---|---|---|
| 1 | `Orraea-Odin/syve` (v1.3) | a018 (frozen via a019) | `syve/RING-1-FREEZE-V13.md` | `f04c9efeb1b659e8320bb421ba1cc5de43523c87bef9cc0132465b71344f3740` | `RING_1_ENGINEERING_FREEZE`, HOLD |
| 1 | `syve` bake-off receipt | a018 | `syve/SYVE-BAKEOFF-RECEIPT.json` | `e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34` | pinned |
| 1 | `syve` source manifest | a018 | `syve/results/SYVE-SOURCE-MANIFEST-V01.json` | `42f179335cb16b96ae703b173987f9a551967a3537bcfa0efc7453c538864f79` | 17 entries, 0 mismatches against the working tree (checked 2026-12-17) |
| 2 | `Orraea-Odin/syve-weave` (v0.1) | a020 | `syve-weave/RING-2-FREEZE-V01.md` | `ab126cc3b79ef496ac95de0877f2aab0265e93c7f005f5ab2b74c2e970955ea2` | `RING_2_ENGINEERING_FREEZE`, HOLD |
| 2 | `syve-weave` bake-off receipt | a020 | `syve-weave/SYVE-WEAVE-RECEIPT.json` | `822768886c239060c01479b4c0162f1e4be4529f54ab50ce063bfbea2214eed1` | pinned |

Ring 2 composes on Ring 1 through its reserved sockets and does not modify Ring 1 scoring math. Ring 2 profiles, as frozen in `RING-2-FREEZE-V01.md`: the default linear-coverage profile is `R2_B` / `R2_E_RIDF`; the strongest overall profiles are `R2_E_OLXQ_RIDF` and `R2_E_ZFBXQ_RIDF`. Quadratic coverage (`R2_C`) and `I_ctf` (`R2_D`) are retired from default. The Ring 2 freeze file is the authority for which profile is the default; this table does not override it.

**Lock caveat (must be resolved by an owner decision, not by this document):** the Ring 1 and Ring 2 sources, freezes and receipts are **uncommitted**. `Orraea-Odin/syve` has modified tracked files relative to `7901688e`; `syve-weave`, `pharos-substrate`, `pharos-ingest`, `pharos-graph` and `syve-span` are untracked. The pins above are hashes of the working tree, so they hold only while those files are kept. This closeout does not commit anything.

## 2. Parked on HOLD (preserved negative and boundary evidence)

| Ring | Attempt | Disposition | Receipt sha256 | Scope |
|---|---|---|---|---|
| 3 `syve-span` | a021 | HOLD, `freeze: false` | `dea1f6f6434de838c4131ea4abfc1a6f7bfd3f987755ba9d69e9999a2a90f833` | Span and structural sidecar; opt-in, read-only on Ring 2 |
| 4 `syve-resolve` | a022 | R4-D, R4-R, R4-A, R4-Full all HOLD; no freeze | `993b5f59f0503bad0035015d6946db9c169c337b0934117e2fa4235009039abe` | Abstention router, RM3 second pass, assembly |

Negative findings are kept as written in the a022 receipt `did_not_work` list. Summary:
- R4-D A2-Lex AUROC 0.7982 [0.7428, 0.8480] against an 0.80 bar.
- A2-Neg ("without stating") AUROC 0.2450.
- Missing-entity battery routed INSUFFICIENT 0/40; zero-overlap 24/24.
- R4-R S01 nDCG@10 gain +0.0137, CI lower bound −0.0002.
- R4-A Complete@Budget equal to RankPack and SameByte.
- Fast-path overhead 32–93% against the <2% target (absolute 1.1–10.8 µs per query, zero warm allocations).

Per the frozen rules, none of these are to be retuned. Any successor is a new attempt with a new preregistration.

## 3. Records and hash discrepancy

- **a022 Library record:** `research:run:ginger-kitsune-odin-lab-v01:syve-resolve-a022:7ed4a33bf19a8f65aa90`, verified.
- **a022 Notebook revision:** `r-orraenix-186390fcd0c3f889cd236120a0eee451749a2718ec9145f4955cf66991610f35`.
- **Hash discrepancy, recorded without altering a022:** `Orraea-Odin/syve-resolve/scripts/register_r02.py` was edited after `results/SYVE-RESOLVE-SOURCE-MANIFEST-V01.json` was taken (manifest entry no longer matches). That script is registration tooling, not part of the bench, test or receipt. The frozen a022 artifacts (receipt, K3/K4 results, prereg, bench source) all still match the manifest. The Library record of a022 lists the script's current hash. No a022 artifact was modified to resolve this.

## 4. Process notes (carry forward)

- Windows PowerShell 5.1: run native tools through `Start-Process` with file redirection. Stderr becomes a terminating error under `$ErrorActionPreference = 'Stop'`, and `cmd` nested quoting is fragile.
- `odin test -keep-executable` is needed to keep the test executable for hashing.
- Lower-ring receipts are verified against their pins at the start and end of each bake-off.

## 5. Not done in this step

- No source edits in any ring.
- No freeze file written for a021 or a022.
- No commit, push, branch or stash.
- No wiring into the live engine (see Path 1B scope proposal, read-only).
