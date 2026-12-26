# UNI-TILED-SEEKER-a001 — Pure Omega-Native Tiled Clone of Frozen Seeker

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `uni-tiled-seeker-a001`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0` (`ocellus_slots=0`, Cold-H ABI `0x00020500`)
- **Frozen Original Seeker (`mallabor/a001`):** `MALLABOR_FROZEN_PRE ok=10/10` and `MALLABOR_FROZEN_POST ok=10/10` (100% immutable against `MALLABOR-A001-SOURCE-MANIFEST.json`)
- **Hygiene & Isolation Watchdog:** `UNI_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 sibling_imports=0 sigma_imports=0`
- **Binary:** `C:/orraea-odin-target/uni/a001/uni_tiled_seeker_a001.exe` (`527,872` B, SHA-256 `fe2fd19ab297f324f71162be64ba7abd887cfd64222383d372acacc726d4aac9`)
- **Determinism:** `UNI_DET_OK` (`UNI-A001-RECEIPT.json`, SHA-256 `082db4fcccde3fb7b9730c6630d436f80d78ac747d74733dbe3666fd8a2f56f4`)

## Architecture — Pure Omega-Native Tiles (Zero Reality Sigma Imports)

- **Backplane (NOT a tile):** `Mother_Constitutional_State` (`64 B`, `#align(64)`, SHA-256 `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`, `mother_immutable=true`).
- **Bus ABI (`uni_bus/`):** `Omega_Seam_Frame_64` (`64 B`, `#align(64)`) + `Omega_Tile_Proposal_64` (`64 B`, `#align(64)`) + `tile_authority_mask: u16` (`UNI_MASK_W4_WARPER` reserved for future Phase Warper lift).
- **Isolated Tiles (zero sibling imports enforced by build script):**
  - `tile_w0_spine/` — `W0_Spine_State` (`Seeker_Mem_Slot[32]`, `spine_ports[64]`, `accum_delta`, probe phase, RNG).
  - `tile_w1_brood/` — `Genome_State_64` (`64 B`, `Reg_Edge_4[12]` with `ADD` + `SAT_OR_MAX`, neutral `edge_count=0` default for exact equivalence).
  - `tile_w2_jester/` — `W2_Jester_State` (`448 B`, exact `Shock_Echo_32`, `Warper_Guard_32`, `Eighth_Chair_256`, `Question_Seed_16`).
  - `tile_w3_child/` — `W3_Child_State` (`64 B`, `Childhood_Capsule_64` + Cold-H `abi=0x00020500` via read-only `cbwa-v2/src` + `mnemosyne-bc01/src`).
- **Strict Two-Phase Deterministic Tick (`backplane/backplane.odin`):**
  1. Phase 1 (Sense & Warp): construct immutable `Omega_Seam_Frame_64` broadcast snapshot.
  2. Phase 2 (Propose & Commit): fixed audited order `W3 -> W1 -> W2 -> W0`, Golden Ledger billing per `src_tile_id`, post-tick Mother SHA-256 verification.

## Equivalence Gate (Hazard 1)

- **`equivalence_vs_frozen_mallabor`: `38/38` exact 1:1 bit-for-bit match (`exact_1to1=true`)** across `5` matched-36 worlds + `7` natural rooms + `20` room-07 (`4x5`) episodes + `6` Garden descendants (`exited`, `ticks`, `total_cost`, `etho_digest`, `bias_packed`, `skill_slots`, `skill_cnt`).
- **Golden Ledger (`38` episodes, `1,679` ticks):** `calls_w0_w3=[1679, 1679, 1679, 1679]`, `cost_billed_w0_w3=[1679, 0, 0, 0]`, `jester_alerts=0`.

## Physical Bus Ablation Preview (`MALLABOR-a003` Foundation, `Garden_4th_World`, `D_ESH`)

8 subsets of `{W3_Child, W1_Brood, W2_Jester}` with `W0_Spine` active via `tile_authority_mask`:

| Submask (`W2 W1 W3`) | `cost` | `ticks` | `exited` |
| --- | ---: | ---: | --- |
| `000` (`W0` only) | `43` | `20` | `true` |
| `001` (`W0 + W3`) | `597` | `220` | `false` |
| `010` (`W0 + W1`) | `43` | `20` | `true` |
| `011` (`W0 + W3 + W1`) | `626` | `220` | `false` |
| `100..111` (adds `W2`) | `[43, 597, 43, 626]` | `[20, 220, 20, 220]` | `[true, false, true, false]` |

- **Exact Pairwise Mobius Interference:** `I(W3, W1) = 626 - 597 - 43 + 43 = +29`.

## Benchmarks (`UNI-A001-BENCH.csv`, single-host wall-time)

- `equiv_38eps_orig_vs_uni`: `812,300 ns` (`0.81 ms`)
- `ablation_8subsets_garden`: `200,200 ns` (`0.20 ms`)

## Cold-H Persistence & Tamper Check (`abi=0x00020500`)

- Digest: `c09e55a550b36ca6` across `H=0` (`inc_w=1, inc_r=2`), `H=1` (`inc_w=2, inc_r=3`), `H=32` (`inc_w=33, inc_r=34`).
- `reopen_bytes=0`, `sha_checks=0`, `handles=0`.
- Tamper detected (`capsule_ok=false`) for `H=0`, `H=1`, `H=32`.
- Byte-flip CLI refusal: `UNI_COLD_BYTEFLIP_REFUSED exit=4`.

## Honest Notes & Next Hooks

- `jester_alerts=0` on the static 38 episodes because `W2` currently listens to socket-level `last_contested`/`rev_blocked` (`signal_word`), not internal `W0` delta-mismatch contradictions; echoing `W0` contradictions back into Phase-1 `signal_word` is a clean next hook for `MALLABOR-a003` / perturbation suites.
- `W1` regulatory edges default to `edge_count=0` (passive pass-through) to preserve exact 1:1 equivalence with Immortal Original Seeker; activating `ADD`/`SAT_OR_MAX` edges and plugging in `UNI_MASK_W4_WARPER` (`phase-warper`) remain separate follow-up experiments.
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
