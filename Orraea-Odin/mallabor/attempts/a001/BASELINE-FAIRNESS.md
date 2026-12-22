# `MALLABOR-a001` — Baseline Fairness, Wall & Embodiment Transparency

*Authority: `proposed` · Qualification: `HOLD` · Scientific Passing Gate: `NONE` · Review: `ai_only_self_audit`*

## 1. Strict Scientist-vs-Creature Wall (`ML1-G3`)

- **Referee side (`src/ml_referee.odin`):** Holds `150°` unwrapped spherical holonomy, `Rat128` density sieve, 4-tile `S^3`/`H^3` Non-Abelian Stokes Lasso, exact `289`-denom rational `H^3` transport, integer `SO(2)` Wardrobe verification, Hopcroft/Moore bisimulation, cyclic `H^3` solver, and `2L` corridor leakage auditor.
- **Creature side (`src/ml_seeker.odin`):** Static code scan confirmed **`wall_code_hits = 0`** (comments stripped): zero imports of `ml_referee.odin`, zero reads of `true_coord_q16`, `geom_tag`, `room_kind`, `frame_code`, `Referee_Diag_64`, or `node_id`. Receives strictly opaque `Socket_Obs` fields (`obs_tag`, `n_ports`, `admissible_mask`, `last_step_cost`, `last_delta_tag`, `is_exit_here`, `is_exit_open`, `is_unrewarded`, `has_silk_mark`, `has_piton`, `other_actor_cnt`, `corridor_vib`, local port costs/silk/pitons/door appearance hints, `env_tick_phase`, `rev_blocked`).

## 2. In-Process Imports vs. Bounded Faithful Embodiments

| Component | Integration Mode | Notes |
| --- | --- | --- |
| `mnemosyne-bc01/src` (`a007` paged `Cold-H`) | **Direct read-only import** | Used for `gen_0000.cold_H.bin` + `MANIFEST.active` + OS child-process reopen (`ml_cbit` replicates `@(private)` `a007_cluster_bit` without modifying frozen source). |
| `cbwa-v2/src` (`Continuation_Contract`, `0x00020500`) | **Direct read-only import** | Used for `seal_generation_envelope` and `verify_gen_chain_handoff`. |
| `broodmother` 8-knob bias + `Mother_Constitutional_State` | **Bounded faithful embodiment** | Exact 2-bit packed 8-knob bias, finite 2-slot LRU skill archive, immutable Mother SHA-256 checked before/after every episode. |
| `exuvia` repeatability / `abyss` gauge-invariance / `nullarbor` piton-spine | **Bounded faithful embodiment** | 2-pass `Spur_Probe` repeatability (`fwd_1 == fwd_2`), gauge-normalized `obs_key` when `WARDROBE_NORM`/`abyss_gauge` flag set, bounded 20-slot local map + 64-entry retreat spine + 1-bit piton marks. |
| Five substrates (`D^2, S^2, B^3, H^3, S^3`) & `P1`–`P7` worlds | **Native `ml_world.odin`** | Graph-level discrete holonomy/Lawvere transport models (NOT full continuous 4D manifold meshes); `Matched_36` explicitly separated from `Natural`. |

## 3. Fairness & Honest Disclosures

- **Zero Scientific Coercion:** No exit-rate targets, no reward-shaping spoilers, no seed cherry-picking. `CENSORED` episodes (`5/6` Garden, `4/7` Pilgrims, `16/16` `P6` L=8 corridors, `Cold-H` `seed 309009`) are published verbatim.
- **No Unbilled Work / Zero Floats:** Static scan across all `9` `.odin` files returned `float_hits = 0`, `bright_eye_hits = 0`, `wall_code_hits = 0`.
