# `MALLABOR-a002` — Source Attribution Audit (`ML2-G0`)

Audited locally against frozen `Orraea-Odin/mallabor/` (`MALLABOR-A001-SOURCE-MANIFEST.json`, SHA-256 `86dc9a8b69587fa9fa2820cd4db1072c92b292f9e359207762385ab2d979e6de`, `10/10` files matched on disk; Foundry generation `805` returned no matches).

## 1. Verified Frozen `MALLABOR-a001` File Hashes

| File | Bytes | SHA-256 | Role |
| --- | ---: | --- | --- |
| `Orraea-Odin/mallabor/src/ml_types.odin` | `15,723` | `9b0ec32c9c0f16b42deb6c5167c6bfd0fb00240b06b9000d02a0222fbe2e3262` | Canonical ABI, `Rat128`, `CORDIC`, RNG, capsule helpers |
| `Orraea-Odin/mallabor/src/ml_referee.odin` | `20,813` | `71f12578aa9f8af3ac127b196611fd35b40d9532055e95aadc4868e650fc05e3` | **Referee-only** (`150°`, sieve, Lasso, `289`-denom `H^3`, Wardrobe, bisim, `2L`) |
| `Orraea-Odin/mallabor/src/ml_world.odin` | `13,935` | `849e705e7fd8d23d5dce9c91ca2820405712ad4ca575bef9575ef38bedbf4a2f` | World foundry (`Matched_36`, Natural `R1`–`R7`, `Garden`, `Nullarbor`, `Twin`) |
| `Orraea-Odin/mallabor/src/ml_embodiment.odin` | `4,780` | `2c3e2c5d5568e4db5090f9c74819a6bd7fc02adf1e931c9e11d76add54985186` | Opaque socket (`ml_socket_sense`, `ml_socket_apply`) |
| `Orraea-Odin/mallabor/src/ml_seeker.odin` | `8,845` | `4352384521d444c5149cd07c44c3e55cc61669e15ab799e4d491443dd5f2588a` | Bounded Seeker embodiment (`ml_seeker_decide`) |
| `Orraea-Odin/mallabor/src/ml_childhood.odin` | `16,563` | `4eee55a0c0ce1276634265860cfb9f0b78a115ee39f13952341c05f9c86e43d7` | Episode runner, `Garden`, direct read-only `Cold-H` imports |
| `Orraea-Odin/mallabor/src/ml_explore.odin` | `11,861` | `81889f80663b6dde37759d2ec2d8b04f7e018f9c1613e5bc914f07b1a4fd6c14` | `Rooms`, `Seven Pilgrims`, `P1`–`P7` perturbations |

## 2. Classification of Every Mechanism (No Misattribution)

| Mechanism | File / Symbol / Lines | Classification | Trace (Receipt → State Update → Action) |
| --- | --- | --- | --- |
| `Cold-H` `0x00020500` paged image & envelope | `ml_childhood.odin:275,363` (`ml_cold_write`, `ml_cold_verify`) | **Integrated ancestral call** (read-only `mnemosyne-bc01/src`, `cbwa-v2/src`); `ml_cbit` replicates `@(private)` `a007_cluster_bit` | Writes `Childhood_Capsule_64` + `Mother_Constitutional_State`, reopens with `0` payload bytes/SHA checks |
| **`P3` Sleeping Exit waiting** | `ml_seeker.odin:98-111` | **Fixed heuristic + online skill push** | Receives `obs.is_exit_here && !obs.is_exit_open` → checks `has_wait \|\| wait_streak < 2 + k7*2` → increments `wait_streak`/`stillness_ticks`, pushes `Skill_Id.Wait_Cycle` if `has_learn && wait_streak >= 3` → emits `.Wait_Still` |
| **`P4` Mark ownership (`Seven Pilgrims`)** | `ml_embodiment.odin:89-95`, `ml_world.odin` `Habitat_World` | **Missing machinery (unowned shared state)** | `silk_marks`, `pitons`, and `edge_silk` carry **zero actor owner tag**; any Pilgrim mutates the shared slot and all 7 read the undifferentiated mark |
| **`P6` Twin-corridor alias handling** | `ml_seeker.odin:22-30`, `ml_world.odin:403,417` | **Inherited hash limitation + fixed world aliasing** | `seeker_obs_key` hashes `(obs_tag, n_ports)` (dropping `last_delta_tag` when `abyss_gauge`/`WARDROBE_NORM` is active); all corridor cells share `obs_tag = 333` with `n_ports = 2`, colliding into 1 slot |
| **`Garden` descendant resets** | `ml_childhood.odin:40,133-155,182-227` | **Inherited settings + clean isolated reset** | `ml_apply_childhood_env` applies fixed integer deltas to `bias_packed` + strict 2-slot LRU archive; every descendant receives a **fresh** `Mallabor_Core_State` and fresh `Habitat_World` (`D_KnowledgeOnly` keeps `bias 0x5555`, `faculty_flags = 0b0010`, learning off, `abyss_gauge` off) |
| **`Room 07` optional probes** | `ml_seeker.odin:114-156`, `ml_embodiment.odin:97-125`, `ml_world.odin:315-344` | **Fixed entry heuristic + online 2-pass repeatability test** | Entry rule inspects `obs.corridor_vib != 0` and `k4 >= 2 \|\| (has_loop && ticks < 6)`; inside `obs.is_unrewarded`, executes two `.Spur_Probe` calls, compares `probe_first_val != probe_second_val` → sets `noisy_tagged` & pushes `NOISE_TAG` (or `.Loop_Probe` & `LOOP_CLOSURE`) |
| `150°` sphere, `Rat128` sieve, Lasso, `289`-denom `H^3`, `SO(2)` Wardrobe, `40->3` bisim, `2L` bound | `ml_referee.odin` | **Referee-only logic** | Strictly never imported or read by `ml_seeker.odin` |
| `broodmother` / `exuvia` / `abyss` / `nullarbor` organs | `ml_seeker.odin` | **Bounded reimplementations** | Faithful integer embodiments, NOT linked predecessor binaries |

## 3. Noted Wall Observation From `a001`

In frozen `a001`, `Socket_Obs` exposed `is_unrewarded` (used by `Room 07` probe gating) and `is_exit_open` (visible before bumping). `MALLABOR-a002` preserves the **unchanged `a001` baseline** strictly for paired reproduction (`Garden 208008` + `Room 07` attribution) while keeping all **four new `a002` arenas (`EXOSOMA`, `Sleeping Clocks`, `Living Atlas`, `Educated Childhood`)** strictly blind to `is_unrewarded`, truth maps, hidden start states, global clock phase labels, seeds, and prescribed policies.
