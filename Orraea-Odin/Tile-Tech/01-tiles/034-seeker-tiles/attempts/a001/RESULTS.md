# Seeker Abilities & Jester Echo Bodies — 12 Standalone Tiles (`seeker-tiles-a001`)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `seeker-tiles-a001` (`a001`)
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Donor Integrity:** **`126 / 126` `.odin` files across all 16 donor packages SHA-256 verified unchanged** (`added=0, removed=0, changed=0`)
- **Ocellus ABI Slots Added:** **`0`** (all 12 tiles)
- **Wrapper Hygiene:** `float_hits=0`, `do_hits=0` on ALL 12 standalone tile wrappers
- **Already Tiled Elsewhere (Untouched):** `phase-warper-tile`, `uni` (tiled clone of frozen `mallabor/a001`), `victy` (tiled clone of frozen `fang-of-victory`)

## Tile Inventory (12/12 `build-a001.ps1` exit `0`, `24/24` tests passing, Cold-H `H=0/1/32` + tamper + byte-flip `exit=4`)

| # | Tile Directory | Donor Package(s) Wrapped (Read-Only) | Executable (Bytes & SHA-256) | Receipt SHA-256 | New Ocellus Slots |
| ---: | --- | --- | --- | --- | ---: |
| `0` | [`sk_00_jester_echo`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_00_jester_echo) | `jester-echo` | `557568` B (`7f201479d039...`) | `ff9489daacb1...` | `0` |
| `1` | [`sk_01_jesternomics`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_01_jesternomics) | `jesternomics + jesternomics-a002` | `625152` B (`cf9b9bc790e7...`) | `b4beb5c97404...` | `0` |
| `2` | [`sk_02_broodmother`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_02_broodmother) | `broodmother` | `570368` B (`b0b193d16ed1...`) | `6cc5c6cca3d0...` | `0` |
| `3` | [`sk_03_abyss`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_03_abyss) | `abyss + abyss-a002` | `598528` B (`440972742ef1...`) | `7a557e8d8e3b...` | `0` |
| `4` | [`sk_04_aeon_c1`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_04_aeon_c1) | `aeon-c1` | `544256` B (`4b93ae08573d...`) | `9be5905bf860...` | `0` |
| `5` | [`sk_05_aeon_forge`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_05_aeon_forge) | `aeon-forge + a002 + a003` | `565248` B (`533269cc6482...`) | `9cc6e8e6e773...` | `0` |
| `6` | [`sk_06_arachne`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_06_arachne) | `arachne` | `525312` B (`d2b9cdb656d2...`) | `85be46016ce7...` | `0` |
| `7` | [`sk_07_exuvia`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_07_exuvia) | `exuvia` | `533504` B (`de2d139af585...`) | `273b4e56423e...` | `0` |
| `8` | [`sk_08_crown_dialectic`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_08_crown_dialectic) | `crown-dialectic` | `539648` B (`f9d918bc8367...`) | `93d0a1a9f5d2...` | `0` |
| `9` | [`sk_09_praxis`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_09_praxis) | `praxis` | `540672` B (`7f623da01563...`) | `9611eb9fce57...` | `0` |
| `10` | [`sk_10_warper_lab`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_10_warper_lab) | `warper-lab` | `570880` B (`1ee47fa58b65...`) | `09d2e631bce1...` | `0` |
| `11` | [`sk_11_nullarbor`](file:///C:/code land/clean-rust/Orraea-Odin/seeker-tiles/sk_11_nullarbor) | `nullarbor` | `553472` B (`70dd33722a9d...`) | `66d098af0cc4...` | `0` |

## Key Highlights
- **Jester Echo Bodies (`sk_00_jester_echo`):** `arena=7872 B`, `perms=5040/5040`, `c3_blind_4parities=1240`, `c4_len=94 (chk=35960, q_max=256)`, `k5_esc=120`, `blk4=40 (160 B)`, `foil_q=63`, `fibers=65536`, `t_elig=9`, `refusals=7`.
- **Jesternomics (`sk_01_jesternomics`):** Both `jesternomics` (`768 B`) + `jesternomics-a002` (`448 B`): `j02b_unified=150`, `j03_perm_mm=0`, `j04_slv=111`, `j05_molt=7296`, `deep=120/120`, `comb=270`, `j06=600`, `shock=4661`.
- **Broodmother (`sk_02_broodmother`):** `mother_immut=true`, `bm1=12/0`, `bm2_oracle=1710`, `loom=2136`, `bm3 Pareto=8 (multi_hits=96, short_only=0)`, `bm4_partner=7`.
- **Abyss (`sk_03_abyss`):** Both `abyss` + `abyss-a002`: `ab1_exact=36`, `ab3_sav=80.0%`, `luz4_sil2=216`, `paley5_h=177`, `lin6_h=612`, `plotkin=6`, `interr=5r/12wt`.
- **AEON (`sk_04_aeon_c1`, `sk_05_aeon_forge`):** `clocks=6530`, `sentinel` ung `6030`→`0`, `af1` `15.4x`, `af2` `8/8`, `af3` `win_cost=6, ce_refused=2`.
- **Arachne & Exuvia (`sk_06_arachne`, `sk_07_exuvia`):** `wf kind_v=0`, `grid128_mm=0`, `aporia ec2 2500->1875`, `chorus 7 skins contam=0`, `ebch 104 B`, `devour 8 macros`, `pluck 16 passports perm_mm=0`.
- **Crown Dialectic, Praxis, Warper Lab & Nullarbor (`sk_08..11`):** `oracle=4096/0`, `narcissus=24/0`, `fuzz_dags=500/0`, `anamn_save=1022`, `all_16_laws=true tv32k_errs=0`, `ocelli valid=7 mirage=7 baffle_drop=1 s256_mm=0`.
