# DENDRITE × AXON · `dendrite-axon-a001` (Python `B2` + Bare-Metal Odin) Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `dendrite-axon-a001` (coupled Stage 1 Python `B2` + Stage 2 bare-metal Odin `dev-2026-12`)
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/dendrite_axon/`
- **Outputs:** `C:/orraea-odin-target/dendrite_axon/py_a001/` and `C:/orraea-odin-target/dendrite_axon/a001/`
- **Authority:** `proposed`
- **Scientific Qualification:** **`HOLD`**
- **Review Class:** `ai_only` (`reviewers: []`; automated self-audit + independent clean-room verifier `verify_da.py`)
- **Hygiene:** Python AST `0` float/div hits; Odin `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0`; `0` warm heap allocs (`10,000` ops), `0` leaks, `0` bad frees; `0` new `ocellus_abi_v2` slots (slots `0..22` untouched); `PREDECESSOR_CUSTODY = VERIFIED_UNCHANGED`.
- **Odin Speed & Verification:** `5/5` `odin test` PASS (`3.5741 ms`); `dendrite_axon_a001.exe` (`560,128 B`, `ace94ccc860c07a8884497bd8f37a13ebe8730d4c8e7bdd56863c4f9f962ab6b`); **`186.94 ms`** wall time (`~128×` faster than `24 s` Python); byte-identical dual-pass `RUN-01 == RUN-02` (`58b6efe1d63ed33f72fa105639846f533e287b48b7734eefef362a538f6c3c84`); `verify_da.py`: **`11/11` PASS, `0` mismatches**.

---

## 1. Coupled `Acquired_Sleep` Crucible (`32` Seeds × `3,600` Ticks, `24t 45%` Noise Bursts + `40t 100%/90%` `InvFlip` Shocks + `Novel D` + `Return D`)

### Stage 2 · Bare-Metal Odin (`DA-A001-RECEIPT.json`, `confirm_inv >= 17/24`, `race_inv >= 13/16`, `LEARN_TICKS=128`, `CONFIRM_TICKS=24`)

| Arm | Clean Acc | Total Evals | Burst Spawns | **InvFlip Spawns** | Shocks Caught *(truth=`64`)* | Dup Pruned | Novel D (`e5`) | **Return D (`e7`)** | InvWin Clean | **Post-Inv Rec** | Dormant AXON B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `Acquired_Always_NoGuard` | `89.17%` | `380,441` | `9` | `11` | `0` | `0` | `67.33%` | `73.40%` | `52.50%` | `80.27%` | — |
| `Acquired_Sleep_Naive` | `86.05%` | `162,848` | `0` | `26` | `0` | `0` | `56.22%` | `58.65%` | `93.82%` | `80.15%` | — |
| `Acquired_Sleep_PruneOnly` | `92.74%` | `142,496` | `0` | `27` | `0` | `32` | `84.23%` | `93.58%` | `92.65%` | `77.42%` | — |
| **`Acquired_Sleep_Full_AXON`** | **`92.86%`** | **`143,216` (`2.66×`)** | **`0`** | **`0`** | `94` | `4` | **`82.18%`** | **`91.58%`** | **`94.10%`** | **`89.33%`** | **`0 B`** |

`Acquired_Sleep_Full_AXON` routed `10,311,552 B` data + `70,368 B` control over live `Axon_Live_Bus` with **`0 B` dormant traffic**.

### Stage 1 · Locked Python `B2` Reference (`DA-PY-RECEIPT.json`, `confirm_inv >= 18/24`, `87a2fd8f...`)

- `Acquired_Sleep_Full_AXON`: **`92.68%`** clean acc, `149,084` evals (`2.58×` vs `384,550`), `inv_spawns = 0`, `inv_shocks_caught = 65` (truth=`64`), `burst_spawns = 4`, `dup_slots_pruned = 15`, `novel_D = 82.92%`, `return_D = 93.84%`, `inv_win_clean = 93.67%`, `post_inv_recovery = 91.40%`, `dormant_bytes = 0`.
- `Acquired_Sleep_PruneOnly` (`inv_spawns = 25`), `Naive` (`23`), `Always` (`17`) — all leak on `InvFlip`.

---

## 2. Microcolumn Morphogenesis & Live `AXON` `REPAIR` (Bare-Metal Odin, Native `i128` Exact Joint Gram-Schmidt)

- **Exact `i128` Joint Gram-Schmidt:** `gs_max_dot_err = 0` (**exact zero**!), `gs_max_q_bits = 21`, `gs_max_norm_bits = 47` (Python `max_norm_bits = 65` proved `i128` is strictly mandatory — `i64` overflows!).
- **Morphogenesis (`8` seeds × `2,048` disjoint held-out):** `Mixture`: **`94.07%`** (`7.00` nodes) · `Hierarchy`: **`92.65%`** (`4.00` nodes) · `Mixed_3XOR`: **`98.09%`** (`6.00` nodes).
- **Targeted `REPAIR` over live `Axon_Live_Bus` (`8/8` organisms):**
  - Intact: **`92.65%`** → Lesioned (`Cell #0` stuck at `0`): **`72.72%`** → Repaired: **`92.65%`** (**exact restoration!**)
  - Dead-cell pinpoint: **`8/8`** · Unaffected edges preserved: **`8/8`** · Full rebuilds: **`0`**
  - Stale pre-lesion packets rejected via `FENCE`: **`24/24`** · Shared-source 9-msg echo poisons blocked via `Axon_Lineage_16`: **`8/8`**
  - Live `AXON` wire cost: `3,456 B` data + `768 B` control.

---

## 3. Integrated `AXON` Suite & Native Transport Sidecar (`2,000,000` msgs)

- **3-VC Dally-Seitz Ring (`32` seeds):** `0` deadlocks, `1,632/1,632` delivered, `0` dropped, `96/96` ctrl (`max_ctrl_lat = 3t`), `0` credit violations.
- **P3b Fair Round-Robin Overload (`32` seeds):** `128/128` sparse (`max = 15t`), `160/160` ctrl (`max = 1t`).
- **RFC 1982 `u32` Wraparound (`0xFFFF_FE00..0x0000_05FF`):** `2,048/2,048` accepted, `512` dups, `0` retries, `base = 1536 (0x600)`.
- **`Axon_Lineage_16` (`32` seeds):** `32/32` echo poisons blocked, `32/32` cross-epoch overflows abstained (`BELNAP_CONTESTED`), `32/32` diamond primary retracts preserved secondary root.
- **Native Timing Sidecar (`DA-A001-TIMING-SIDECAR.json`, single-thread — see `NEGATIVE-RESULTS.md` caveats):**
  - `SPSC` 64-slot ring: `98,000 ns` total (`0 ns/msg` integer-truncated; `~0.049 ns/msg`, L1/register-forwarded)
  - `MPSC` (`4`-source RR + bounded `Axon_Window_16`): `10,878,000 ns` total (**`5 ns/msg`** truncated; `~5.44 ns/msg`)
  - Cache-line-padded `3-VC` Crossbar (`credits` + `Lineage16` merge): `12,399,700 ns` total (**`6 ns/msg`** truncated; `~6.20 ns/msg`)

---

## 4. `Cold-H` (`0x00020500`, `cbwa-v2` + `mnemosyne-bc01`)

`H0`, `H1`, and `H32` all verified across child-process reopen (`reopen_bytes = 0`, `reopen_sha = 0`, `live_h = 0`, `cap_ok/mother_ok/slots_ok/wins_ok = true`), tamper refused (`mother_ok = false` on all 3), byte-flip refused (`exit = 4`); see [DA-A001-COLD-H.json](file:///C:/code%20land/clean-rust/Orraea-Odin/dendrite_axon/attempts/a001/DA-A001-COLD-H.json).
