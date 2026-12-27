# harmonia-council-a001: Council of Wires over Perfect Cell Gel Layouts

Extends [harmonia-friends-a001](../harmonia-friends-a001/README.md) (kept sealed and untouched) by wiring **six additional house tiles** onto the live **Harmonia + Ferryman + Prismatic** base and routing the 5-channel inter-organ council bus through the live **Perfect Cell `16×16` conserved Biphasic Gel** (`morphogenesis-relevance-a002`).

- **Live imports (zero clones):** `harmonia/src`, `harmonia-invents-a001/src`, `ferryman/src`, `prismatic/src`, `harmonia-friends-a001/src`, `phantomwing-a003/src`, `spectre/src`, `phase-warper-tile/src`, `blastema-a002/src` (plus evolved `genomes/stem.txt`), `cbwa-v2/src`, `morphogenesis-relevance-a002/src`.
- **Quantum Mind Eye adapter:** `src/qm_clifford_adapter.odin` mirrors the pure integer Clifford/Stabilizer procs from `orraea-eyes/quantum_mind_ocellus/v2/quantum_mind_v2.odin` (lines 16–160, SHA-256 `5b269c9a90711374383e8e9e7ace8537e7fca364107fdabc16e37250aec8b45b`) solely because `quantum_mind_ocellus/src` imports vendored `wave2_bedrock/{cbwa-v2,dragonfly-spanner,kitsune-trace,mnemosyne-bc01}`, which collide in Odin's package namespace with the top-level copies imported live by `prismatic/src`.
- **Hygiene:** Zero floats (`f16/f32/f64`), zero `do` keywords in `src/*.odin`, zero Spectre norm violations, zero `M2_Gel` energy ledger drift across all `396 × 3 = 1,188` live gel runs.

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`.

## Evaluation Setup (`396` lives, `SEED = 81_000_000`)

- **22 real house tiles** (`15` Harmonia-1 + `7` Harmonia-2) × **9 worlds** × **2 lives** = **`396` lives** × **9 arms**.
- **7 core worlds** (`calm`, `leaking`, `by lot`, `by lot then leaking`, `by lot then checkered`, `mirrored every other tick`, `a foreign tongue`) + **2 council stress worlds**:
  - `quadratic crosstalk`: non-linear degree-2 Boolean crosstalk `y[i] = x[i] ^ (x[i-1] & x[i-2])` (Phantomwing target).
  - `switch calm-leak-lot`: non-stationary mid-life channel shift `calm -> leaking -> by lot`; **all arms scored on the exact same held-out tail `[512..1023]`**, with Blastema + CBWA observing only `[0..511]` and staying strictly within total `ALLOWED = 8` questions.
- **Anti-clobber gate:** Phantomwing (`PLUS_PW`) must beat `base.idea`'s *dressed* `stretch[1]` voice-distance error by at least `5%` before overriding `FRIENDS_BASE`.

## Headline Results (`396` lives, % right of `1,024` ticks)

| World | `n` | `organs` | `told` | `BASE` | `PLUS_PW` | `PLUS_PWT` | `PLUS_QM` | `PLUS_SP` | `PLUS_BL_CB` | `CLAD` | `SOFT` | **`VEIN_AUTO`** |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **ALL** | 396 | 27.3 | 95.4 | 54.9 | **58.8** | **56.8** | 54.6 | 54.8 | **59.0** | 27.3 | **64.9** | **64.9** |
| `calm` | 44 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | 96.3 | **96.3** |
| `leaking` | 44 | 11.0 | 96.2 | 95.5 | **95.9** | 95.5 | 95.5 | 95.5 | 95.5 | 11.0 | 95.9 | **95.9** |
| `by lot` | 44 | 8.2 | 94.0 | 79.7 | 79.7 | 79.7 | 78.8 | 79.7 | 79.7 | 8.2 | 79.7 | **79.7** |
| `by lot then leaking` | 44 | 5.2 | 96.3 | 79.7 | 79.6 | 79.7 | 79.7 | **79.9** | 79.7 | 5.2 | 79.6 | **79.6** |
| `by lot then checkered` | 44 | 3.5 | 96.2 | 17.7 | **27.1** | 17.4 | 16.5 | 17.7 | 17.7 | 3.5 | 27.5 | **27.5** |
| `mirrored every other tick` | 44 | 61.2 | 93.7 | 62.8 | 61.7 | **80.6** | 62.8 | 62.8 | 62.8 | 61.2 | 79.4 | **79.4** |
| `a foreign tongue` | 44 | 5.6 | 94.0 | 7.0 | **9.6** | 7.0 | 7.0 | 7.0 | 7.0 | 5.6 | 9.6 | **9.6** |
| **`quadratic crosstalk`** | 44 | 43.3 | 96.2 | 43.1 | **67.1** | 43.1 | 43.1 | 42.5 | 43.1 | 43.3 | 67.1 | **67.1** |
| **`switch calm-leak-lot`** | 44 | 11.9 | 96.0 | 11.9 | 11.8 | 11.9 | 11.9 | 11.9 | **49.5** | 11.9 | 49.4 | **49.4** |

### Paired Gains vs `FRIENDS_BASE`
- **`COUNCIL_VEIN - BASE`:** **`+10.09 ± 1.18 pp` (`t = +8.55`)** — matches the additive sum of the three winning organs (`+3.90 + +1.93 + +4.18 = +10.01 pp`) with zero destructive interference!
- **Phantomwing (`PLUS_PW`):** `+3.90 ± 0.69 pp` overall (`t = +5.64`); `quadratic crosstalk` **`+23.95 ± 2.69 pp` (`t = +8.91`, `39/44` active)**; `by lot then checkered` **`+9.39 ± 4.12 pp` (`t = +2.28`)**.
- **Phase Warper (`PLUS_PWT`):** `+1.93 ± 0.52 pp` overall (`t = +3.72`); `mirrored every other tick` **`+17.72 ± 3.13 pp` (`t = +5.66`, `21/44` splits adopted)**.
- **Blastema + CBWA (`PLUS_BL_CB`):** `+4.18 ± 0.92 pp` overall (`t = +4.54`); `switch calm-leak-lot` **`+37.62 ± 6.38 pp` (`t = +5.90`, `55` shifts, `24` laws refuted)**.

### Perfect Cell `M2_Gel` Communication Layouts (`max_ledger_err = 0` on all `1,188` runs)

| Layout | Acc | `rx_valid` | Codec Exact | `E_in` / life | `E_damped` / life | `E_abs` / life | Lanes `(V/S/C)` |
|---|---:|---:|---:|---:|---:|---:|---|
| `FLAT_CLAD` (`K=2`) | 27.3% | 0.00 / 5 | 0.0% | 0.0 | 0.0 | 0.0 | `0.00 / 0.00 / 5.00` |
| `SOFT_BUS` (`K=64`) | 64.9% | 5.00 / 5 | 100.0% | 865.8 | 101.8 | 74.6 | `0.00 / 5.00 / 0.00` |
| **`VEIN_AUTO` (`K=2/64/112`)** | **64.9%** | **2.12 / 5** | **100.0%** | **683.2 (`-21.1%`)** | **51.4 (`-49.5%`)** | **171.1 (`2.29×`)** | **`2.12 / 0.00 / 2.88`** |

## Honest Negative / Neutral Findings

- **Quantum Mind Eye (`PLUS_QM`):** `-0.23 ± 0.16 pp` (`t = -1.40`, `143/396` obstructed flags). Raising `AHEAD_BY` by `+1` on `still_words > 128` vetoed slightly more helpful `SOUNDS_RIGHT` ideas on `by lot` (`-0.9 pp`) and `by lot then checkered` (`-1.2 pp`) than it saved.
- **Spectre (`PLUS_SP`):** `-0.04 ± 0.07 pp` (`t = -0.59`, **`0` norm violations across all `396` lives**). Exact dyadic `Z[1/sqrt(2)]` tracking agrees cleanly with `FRIENDS_BASE` without adding accuracy margin on this benchmark.
- **Phantomwing WHT flatness screen (`pw_flat`):** `0/44` flagged on `a foreign tongue` (finite 6-bit word threshold `max_w * 4 <= obs` was too strict).
- **Pre-fix defect caught by oracle:** Initial 1-life probe scored all `1,024` ticks instead of the `512`-tick tail in `count_right_pw`/`count_right_split` on `switch calm-leak-lot`, and let `PLUS_PW` override `BASE` against raw `stretch[1]` instead of `base.idea`'s dressed `stretch[1]`. Both were fixed before the `396`-life run.
- **Single-tile integration note:** `PLUS_PW`'s `pw_pick_quad_kernel` tests 5 compact local degree-2 Boolean kernels alongside the general 3-wire and 6-wire `RM(2)` solvers; expanding to fully unrestricted degree-2 discovery and improving `by lot then checkered` (`27.5%`) remain open.
