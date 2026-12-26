# CAMP FANG-Ω · `a001` · Closeout Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a001`
- **Title:** *The Optimizer Terrarium, Parallel Seams & Faculty Calculus (`141,312` Episodes · Seeding `Tenaea · Rung 1`)*
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE`
- **Negative results upfront:** [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/camp-fang-a001/attempts/a001/NEGATIVE-RESULTS.md) (`R5` blew up on all 5 worlds, `Lossy_1Bit` collapsed all 4 modes to coin-flip, `Meta_Theft` aperiodic `2/1,024` hallucinations, `F4` partial-shot chance & `1,024/1,024` unguarded inversions, `Victy` `k5`/`k7` dead knobs & `W3` cost trap on `Good_K`/`Poisoned_K`).
- **Harvested equations & capsules:** [HARVESTED-EQUATIONS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/camp-fang-a001/attempts/a001/HARVESTED-EQUATIONS.md).

## 1. Engineering Gates (`FG1-G0`–`FG1-G4`)

| Gate | Requirement | Verified Result | Status |
|---|---|---|---|
| `FG1-G0` | Hygiene, clean `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors` build, frozen custody, fixture lock | `float=0 do=0 sibling_tile_imports=0 ocellus=0`, `MEM leaks=0 bad_frees=0`, `mother_ok = 141,312/141,312`, `13/13` manifests (`168` files) `bad=0` | PASS |
| `FG1-G1` | `1T == 16T` spot + full dual-pass `RUN-01 == RUN-02` SHA-256 | `SPOT_1T_16T_OK=true (f0=512 f1_full=43008 f2=1024 f3=512 f4=512)`; all `10` outputs bit-exact (`RUN-01 = 634.35 ms`, `RUN-02 = 669.21 ms`) | PASS |
| `FG1-G2` | `frozen-python/victy` `F0` parity (`16,384` eps) + `verify_fg1.py` + pre-run sanity | `F0_PARITY checked=16384 mismatches=0 pass=True`; `VERIFY_FG1 pass=True mother_bad=0 bm_mm=0`; `nonconvex` (`r5=176,808 vs sgd=1,759, 128/128 blowups`); `lossy` (`inv=943 vs lossy=493`) | PASS |
| `FG1-G3` | Complete audit, negative, discovery, equations & attribution ledger | All 5 markdown reports + `FG1-TIMING-SIDECAR.json` written under `attempts/a001/` | PASS |
| `FG1-G4` | `Cold-H 0x00020500` (`H=0,1,32` + `tenaea-r1-seed-pack/` + byte-flip `exit=4`), manifests & R02 | `H=0,1,32` & seed-pack all `reopen_bytes=0 sha_checks=0 handles=0`, tamper caught on all 3, byte-flip refused (`exit=4`); `opt_cap` & `fac_cap` `64 B` FNV verified | PASS |

- **Immutable Mother Anchor (`141,312 / 141,312`, `mother_bad = 0`):** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`

## 2. Deterministic Block Ledgers (`C:\orraea-odin-target\camp-fang-a001\run01\`)

| Block | File | Episodes | Bytes | Elapsed (ms) | SHA-256 (`RUN-01 == RUN-02`) |
|---|---|---:|---:|---:|---|
| `F0` | `fg1_f0.bin` | 16,384 | 1,048,576 | 26.98 | `69490dc5930ff64c30899de21c7bdbbddcbe7ffe2e898bb2ba9514b29b1b961b` |
| `F1` | `fg1_f1.bin` | 43,008 | 2,752,512 | 253.00 | `cafdc16c9158c8419a3c573a733b09093a557b67d7ae7ec48804a2ef19f22fc5` |
| `F2` | `fg1_f2.bin` | 32,768 | 2,097,152 | 316.57 | `75a813e55f415a595f22a63abfc1beffab159c98075d6b44528ce84989791749` |
| `F3` | `fg1_f3.bin` | 16,384 | 1,048,576 | 35.10 | `cdd17222bd2202b2c9aa1647376b3c5bf4a7c62ba18ad6dcf08c319a89c08ef9` |
| `F4` | `fg1_f4.bin` | 32,768 | 2,097,152 | 2.69 | `e23b0c085dd4280d1eb44edef21006ceb27ea8e9fe598e200340259f1328364d` |
| **Total** | `5` ledgers | **141,312** | **9,043,968** | **634.35** | *(8.62 MiB)* |

Summary JSON SHAs (`RUN-01 == RUN-02`): `F0-MIRROR.json` `2c12783516c8d1339b40b0cbfe8c01d04ad7f46828b2e7c8ff8f7f06021a57cb` · `F1-TERRARIUM.json` `5457b81a1f1d9cffd926bab33e5f50666fe3f0e139bcd35b5d3a88bfb469fac3` · `F2-SEAMS.json` `15eb4e74f75badea6d18396ad6abadb4cca7e440132320580a3b525d9d5d0368` · `F3-COPYWHEEL.json` `7a17b7c757ff49142027458a0a506b9426160b28eb7bf68e5773614bf538cd12` · `F4-FACULTY.json` `d44a8d67a7986dbb992433ec6c4bed9e193d1279048ae84359022a3ccefedc0f`.

## 3. Matched-World `F0` Note (`Victy` vs `Uni` Reference)

- `Victy` `cfg_0` (`W0` only, fixed `bias_packed=0x1659`, `max_ticks=160`): `Good_K_Garden` `877/1,024` (`206,408`), `Poisoned_K_Trap` `935/1,024` (`167,086`), `True_Tyrant` `1,024/1,024` (`50,357`), `X8_G2_PlasticFloor` `1,024/1,024` (`16,572`).
- `Victy` `cfg_3` (`W0..W3`): `Good_K_Garden` `68/1,024` (`437,874`), `Poisoned_K_Trap` `30/1,024` (`421,854`), `True_Tyrant` `1,024/1,024` (`248,865`), `X8_G2_PlasticFloor` `1,024/1,024` (`16,439`).
- Reference `Uni` `MALLABOR-a004` `M3` (`P0_Passive_Cassandra`, childhood-trained, `max_ticks=180`, not identical capsule/horizon): `Good_K_Garden` `73/1,024` (`885,888`), `Poisoned_K_Trap` `332/1,024` (`1,231,431`), `True_Tyrant` `1,024/1,024` (`504,668`). Both organisms suffer heavily on `Good_K` when default `W3` bias triggers piton-repulsion/silk traps without suppression.

## 4. `Cold-H 0x00020500` Checksums

- `H=0`: `3cce53f4bd062db9a9c6e5051bbe416163c6ecd5d36efafd897abe8e29a6c4f4` (`reopen_bytes=0, sha_checks=0, handles=0`, tamper caught)
- `H=1`: `91b3b8dc5b15f8ce283eff876fbd30f8793594332155923e549c013abf795edf` (`reopen_bytes=0, sha_checks=0, handles=0`, tamper caught)
- `H=32`: `084e7622510efecfbda21c41c2bd4b06e29d63fa4e9fb2b8f9bde8d0343253f3` (`reopen_bytes=0, sha_checks=0, handles=0`, tamper caught)
- `tenaea-r1-seed-pack/`: `3c206d22d0622532ecbc3c746f038d12a0efd4ea19405cfcceea7b8124469600` (`reopen_bytes=0, sha_checks=0, handles=0`, byte-flip refused `exit=4`)

## 5. Fixes Logged Before Final Clean Build

1. `fg1_f3_copywheel.odin:137`: XOR syntax `^` → `~`.
2. Struct padding/alignment on `FG1_Tenaea_Opt_Capsule_64` & `FG1_Interaction_Capsule_64` (`64 B` exact), Odin `os.read_entire_file(..., context.allocator)` & `strconv.parse_int`.
3. `verify_f0_parity.py` & `verify_fg1.py`: corrected `REC_FMT` from `<BBBBBBHIIIIiiiiQQQ` to `<BBBBBBHIIIiiii4xQQQ` (exact 4 B alignment before `u64` fields).
4. `fg1_f0_mirror.odin`: `fg1_f0_check_k5_k7_zero` compared `(ticks, cost, etho_digest)` instead of `final_state_h` (which hashes raw `bias_packed`).
5. `fg1_f3_copywheel.odin` & `verify_fg1.py`: replaced degenerate taps lacking bit `0` with maximal-length primitive LFSR taps (`0b011`, `0b0011`, `0b00101`, `0b000011`; periods `7, 15, 31, 63`).
