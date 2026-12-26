# CAMP FANG-Ω · `a002` · Closeout Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a002`
- **Title:** *The Deeper Math Gauntlet (`221,184` Episodes · Designing `Tenaea · Rung 1`)*
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE`
- **Negative results upfront:** [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/camp-fang-a002/attempts/a002/NEGATIVE-RESULTS.md)
- **Harvested equations & `Tenaea · Rung 1` blueprint pack:** [HARVESTED-EQUATIONS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/camp-fang-a002/attempts/a002/HARVESTED-EQUATIONS.md)

## 1. Engineering Gates (`FG2-G0`–`FG2-G4`)

| Gate | Requirement | Verified Result | Status |
|---|---|---|---|
| `FG2-G0` | Hygiene, div-free GF(257), clean build, `mother_ok = 221,184/221,184`, `17/17` manifests | `float=0 do=0 gf257_divmod=0 sibling_tile_imports=0 ocellus=0`, `MEM leaks=0 bad_frees=0`, `269/269` frozen files `bad=0`, `mother_sha=e1adacbf...` verified fail-closed | PASS |
| `FG2-G1` | `1T == 16T` spot + dual-pass `RUN-01 == RUN-02` SHA-256 (`13.50 MiB`) | `SPOT_1T_16T_OK=true (g1=45056 g2=57344 g3=36864 g4=1024 g5=1024)`; all `10` outputs bit-exact (`RUN-01 = 165.04 ms`, `RUN-02 = 170.49 ms` — **`1.34M eps/s`**) | PASS |
| `FG2-G2` | Clean-room `verify_fg2.py` + pre-run curl/adversarial sanity | `VERIFY_FG2 pass=True total=221184 mother_bad=0 bm257_mm=0 caps_ok=True`; `gda_div=128/128 eg_conv=128/128`; `unguarded_inv=2048 guarded_inv=0 guarded_ref=2048` | PASS |
| `FG2-G3` | Complete audit & equations ledger | All 5 markdown files + `FG2-TIMING-SIDECAR.json` written | PASS |
| `FG2-G4` | `Cold-H 0x00020500` (`H=0,1,32` + `tenaea-r1-blueprint-pack/` + byte-flip `exit=4`), manifests & R02 | `H=0,1,32` & blueprint pack all `reopen_bytes=0 sha_checks=0 handles=0`, `mother=e1adacbf...`, byte-flip `exit=4`; all 5 `64 B` capsules FNV verified | PASS |

## 2. Deterministic Block Ledgers (`C:\orraea-odin-target\camp-fang-a002\run01\`)

| Block | File | Episodes | Bytes | Elapsed (ms) | SHA-256 (`RUN-01 == RUN-02`) |
|---|---|---:|---:|---:|---|
| `G1` | `fg2_g1.bin` | 45,056 | 2,883,584 | 48.35 | `65a7e79de6c38b2f40a78cb6b269d570cbc82728e6ccc82f911cd4d63165e724` |
| `G2` | `fg2_g2.bin` | 57,344 | 3,670,016 | 49.85 | `bd65792052c31f27fa379e6c92b734cbc98017fa38464bfe3df903b762523546` |
| `G3` | `fg2_g3.bin` | 36,864 | 2,359,296 | 11.39 | `77774ff03096e0da63442e1341eb042afe76fa80b77393cae55be94918782fc0` |
| `G4` | `fg2_g4.bin` | 32,768 | 2,097,152 | 43.18 | `82bfa9c05514512e1456ecf07e9e2c002b34ddf11b113bb9a071c40dc300eb40` |
| `G5` | `fg2_g5.bin` | 49,152 | 3,145,728 | 12.25 | `3e273e5e4eedbd008784c0f1364b1d7996dae068f7779691c987afb99d10cc48` |
| **Total** | `5` ledgers | **221,184** | **14,155,776** | **165.04** | *(13.50 MiB)* |

Summary JSON SHAs (`RUN-01 == RUN-02`): `G1-CURL.json` `d9c79fd520be3ec3287ff95c9f4d0c14350098a81130bfc9bf145bad411f1189` · `G2-SWITCH.json` `f18d4db8d2b1cb422f37c5e86c44d1ef1593901d0909e86d1f0aefacbbf3e2ed` · `G3-GF257.json` `4379b2a0cbf0fd3ba40ec47c6043a41a6e26893d298d3087ceb20284aaa0935b` · `G4-NONCOMM.json` `a04c8d408614c947b391d8d3783e05b1b248ddaa6394ff6e843ce39b128278e2` · `G5-ACTIVE.json` `8d7b82eb098e010905b8052acf694adfdd020e0edcfbf583c1c5bf4b87faf912`.

## 3. `Cold-H 0x00020500` Checksums

- `H=0`: `79087a959d3d1914b34de729382817d46e6ce3b130402969067505ce293d1295` (`mother=e1adacbf...`, tamper caught)
- `H=1`: `2663c1d364a992f162fa5f9cbec0a4a16fe91804cfd112416335bd96f53332b4` (`mother=e1adacbf...`, tamper caught)
- `H=32`: `276f5554e677ba2504f172988c8877cfbe75462a1ca636e82bae2150badfea12` (`mother=e1adacbf...`, tamper caught)
- `tenaea-r1-blueprint-pack/`: `79087a959d3d1914b34de729382817d46e6ce3b130402969067505ce293d1295` (`reopen_bytes=0, sha_checks=0, handles=0`, byte-flip `exit=4`).
