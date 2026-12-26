# MALLABOR-a004 · Source Attribution & Custody Record

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `mallabor-a004` (*The Museum, The Clean Cathedral, ISONOMIA & Dual-Anchor ARIADNE on Uni*)
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE` (engineering, determinism, custody, parity, and accounting gates `ML4-G0`–`ML4-G4` only)

## 1. Read-Only Imports & Quarantine Boundaries

`Orraea-Odin/mallabor-a004/` is a standalone additive sibling package. Zero edits were made to any frozen root, `rust/`, `rust-native/`, `G:`, or Git history (`0` commits, `0` pushes).

| Imported Frozen Package | Usage in `mallabor-a004` | Write Access |
|---|---|---|
| `Orraea-Odin/uni/` (`uni_bus`, `backplane`, `tile_w0_spine`, `tile_w1_brood`, `tile_w2_jester`, `tile_w3_child`) | Primary Omega-native four-tile chassis (`Mother_Constitutional_State` 64 B immutable backplane + `Ω0`–`Ω3`) used in `M1`, `M3`, `M4`, `M5` | Read-only |
| `Orraea-Odin/mallabor/src/` | Base `Habitat_World`, socket sensing, `Childhood_Capsule_64`, and mother anchor (`e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`) | Read-only |
| `Orraea-Odin/mallabor-a002/src/` | `H_World`, `ML_Rng`, and pilgrim structures reused in `M2` (`Cathedral_P2b`) | Read-only |
| `Orraea-Odin/prism/src/` | GF(2) involution and 6-bit profile observer (`pr_gf2_eye`, `pr_gf2_make_row_inv`, `pr_fill_profile6`) invoked strictly read-only in `ml4_prism_observe_varied` (`M5`) | Read-only (`pre_h == post_h` verified on all `49,152` eps, `prism_ro_bad = 0`) |

## 2. Explicit Disclosure: `CONTRAD_ECHO` Convention & Unimported Siblings

- **`CONTRAD_ECHO` precedent:** The `enable_echo = true` contradiction-echo signaling path inside `src/ml4_omega.odin` follows the `VICTY_PROP_CONTRAD_ECHO` architectural pattern defined in `Orraea-Odin/victy/tile_w0_spine/w0_spine.odin:92`, running directly atop the frozen `uni/` tiles. `mallabor-a004` does **not** import `victy/`, `fang-of-victory/`, `frozen-python/`, or `mallabor-a003/`.
- **Owner-scoping sign-inversion reference:** The piton-repulsion sign-inversion note in `src/ml4_blocks.odin:203` references `Orraea-Odin/mallabor/src/ml_seeker.odin:191` (`-35` repulsion for `has_spine` spiders). `M2` tests both raw shared pitons and owner-scoped filtering without altering `mallabor/`.
- **Hard bans (`ML4-G0`):** `float=0`, `do=0`, `bright=0` (`orraea-eyes` / bright Ocelli), `sigma=0` (`glasswing`, `chronospindle`, `reality-sigma`, `phantomwing`, `spectre`, `bolmo_zf`), `ocellus=0` (`Ocellus_Receipt`).

## 3. Frozen Custody Verification (Pre-Run & Post-Run)

All **10** frozen manifests (`147` files total) were SHA-256 verified both before and after `MALLABOR-a004` execution with **`0` mismatches and `0` missing files**.

| Frozen Manifest | Files Checked | Bad |
|---|---|---|
| `mallabor-a001` (`MALLABOR-A001-SOURCE-MANIFEST.json`) | 10 | 0 |
| `mallabor-a002` (`MALLABOR-A002-SOURCE-MANIFEST.json`) | 9 | 0 |
| `fang-of-victory` (`FANG-OF-VICTORY-MANIFEST.json`) | 15 | 0 |
| `uni-a001` (`UNI-A001-SOURCE-MANIFEST.json`) | 8 | 0 |
| `victy-a001` (`VICTY-A001-SOURCE-MANIFEST.json`) | 8 | 0 |
| `fp-source` (`FP-A001-SOURCE-MANIFEST.json`) | 45 | 0 |
| `fp-artifact` (`FP-A001-ARTIFACT-MANIFEST.json`) | 6 | 0 |
| `prism-a001` (`PRISM-A001-SOURCE-MANIFEST.json`) | 17 | 0 |
| `ml3-source` (`ML3-A003-SOURCE-MANIFEST.json`) | 12 | 0 |
| `ml3-artifact` (`ML3-A003-ARTIFACT-MANIFEST.json`) | 17 | 0 |
| **Total** | **147** | **0** |

`git status --short` over the 8 frozen Odin roots plus `rust/` and `rust-native/` showed zero modifications to any previously tracked frozen files (only the pre-existing untracked directories `frozen-python/`, `mallabor-a003/`, `uni/`, and `victy/`).

## 4. Storage & Git Boundaries

- Binaries and raw 64 B `.bin` episode ledgers written strictly under `C:\orraea-odin-target\mallabor-a004\`.
- `G:\mallabor-a004-target` existence check: `False` (`0` writes to `G:`).
- Git commits / pushes: `0`.
