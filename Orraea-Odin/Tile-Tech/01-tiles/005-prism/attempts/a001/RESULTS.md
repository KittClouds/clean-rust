# PRISM a001 + Beyond-Scope v2 Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `prism-a001` (Tag: **Tempest**, Read-Only Developmental Accessibility Observatory)
- **Disposition:** **`PRISM_A001_COMPLETE__READY_FOR_REVIEW`**
- **Authority / Qualification / Review:** `authority: proposed` | `scientific_qualification: HOLD` | `review_kind: ai_only_self_audit`
- **Hygiene & Footprint:** `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0` (`src/` and `v2/`); `PRISM_Observatory_Core = 6,272 B` (`<= 32,768 B`, `5.2x` headroom); `PRISM_Profile_Receipt_64 = 64 B`, `PRISM_Thermo_Step_32 = 32 B`, `Ocellus_Receipt = 64 B` (slots `19..22`); `0` warm allocs (`128` sweeps), `0` leaks/bad frees, `0` live specimen mutations, `10/10` frozen anchors intact, `9 ms` sweep runtime, zero writes to `G:`, zero git commits/pushes.

## 1. Hard Exit Gates (`PR-G0` through `PR-G6`)

| Gate | Requirement | Result | Status |
| --- | --- | --- | --- |
| `PR-G0` | `10` frozen anchors, exact `#assert` layouts (`64/32/64 B`), core `<=32 KiB`, `float=do=bright=0`, `0` warm allocs (`128` sweeps), `RUN-01==RUN-02` | `10/10` intact; `6,272 B`; `3/3` tests (`1.31s`); `6/6` output files byte-identical | PASS |
| `PR-G1` | `P0..P2` conservation $Z_G(z)=(1+z)^n-1$ (`n=6,8,12`), totals `192/178/154`, `1024/948/837`, `24576/22828/20618`, Charged-Frame crossover | `15/15` conservation checks; exact totals; crossover holds all `b<=n/2`, `100%` at `n/2+1`; `easier!=harder` verified | PASS |
| `PR-G2` | `P3` exact `i128` rationals (`n=6,8`) vs Python `Fraction` | `n=6`: `R=64/21, D=377/63, A_seq=2015/63, A_rand=1176251/158720`; `n=8`: `D=2039/255, A_seq=32639/255, A_rand=12935844469/1354579968` | PASS |
| `PR-G3` | `P4` `256 -> 148` distinct Mealy behaviors, `[4,12,24,108]`, `108/108` non-FIR | Exact `[4, 12, 24, 108]`, `108/108` verified `>=4`-tick suffix collisions | PASS |
| `PR-G4` | `P5..P6` non-closure `order=4`, IP vs `Cold-H` atlas, renewal `5->2`, hysteresis `32/63`, `1000` random triangle paths | `order=4`; IP `T_step=[5,4,3], T_cum=[5,4,4], V(3)=41, tot=192`; CH `T=[1,1,1], V(3)=[47,48,52], tot=[178,176,170]`; renewal `5->2`; hyst `32/63 L1=32`; `0/1000` violations | PASS |
| `PR-G5` | Read-only live `GW_TinyWing` & `Chronospindle_Tile` adapters (`0` mutations) | Pre/post SHA-256 bit-identical (`live_mutations=0`); live CH tax `1 < 4` IP tax; tot `176 < 192`; Horizon `4 -> 40 -> 148` | PASS |
| `PR-G6` | `ocellus_bridge/` (`19..22`, `>=8` checks), `verify_prism.py` `0` mismatches, `Cold-H` `0x00020500`, manifests, R02 | Bridge `9` checks (`189.9us`); **`ORACLE_P0_P2=0/26 ORACLE_P3=0 ORACLE_P4=0 ORACLE_P5_P6=0`**; `Cold-H` `reopen_bytes=0, reopen_sha=0, live_h=0`, tamper refused | PASS (pending R02 receipt) |

## 2. Isolated Beyond-Scope `v2/` Extensions (`Orraea-Odin/prism/v2/`)

Static scan: `float_hits = 0`, `do_hits = 0`. Byte-identical dual-pass `RUN-01 == RUN-02`.

- **`V2-1` · Charged-Lens vs. Charged-Frame Phase Diagram (`36` cells: `n in {6,8,12}, c_tog in 0..3, c_carry in 0..2`):** Discovered the `c_tog`-invariant crossover law $b^\star = \lfloor n/2 \rfloor + c_{\text{carry}}$ for `c_carry >= 1`, with **`4/36` strict Lens-dominance cells** (`n=6, c_carry=2` across all `c_tog in {0,1,2,3}`).
- **`V2-2` · `n=8` (`255` laws) `A -> B -> C -> A` Lifetime Atlas:**
  - In-place composition: `T_cum = [7, 6, 6, 6]`, `V(4) = 162` flat, `total = 1,024`, order oscillates `2 -> 4 -> 2 -> 4`.
  - Unbounded `Cold-H` bank (`c_tog = 1`): `T_cum = [1, 1, 1, 1]`, `V(4) = [191 -> 198 -> 213 -> 226/255]`, `total = [948 -> 932 -> 904 -> 888]`.
  - Finite-capacity `Cold-H` `LRU-2` bank: `T_cum = [1, 6, 1, 4]`, `V(4) = [191 -> 191 -> 197 -> 181]`, `3` evictions, `1` return-to-`A` miss (quantifying real finite-shelter eviction tax!).
- **`V2-3` · 3-State Horizon Audit (`P4-ext`, `4,096` sampled `3-state` Mealy machines):** Tier 0 `924` (`22.6%`), Tier 1 FIR `444` (`10.8%`), Tier 2 (`2-state` IIR) `852` (`20.8%`), **Tier 3 (irreducible `3-state` IIR) `1,876` (`45.8%`)**. Verified `Chronospindle` `W4B` mod-3 cycle counter lands strictly in **Tier 3**.

## 3. Binary & Output Digests

- `prism_a001.exe`: `558,080 B`, SHA-256 `8e35323c56199dc09d2047e423ff52d2959338a28b84288517cb9ed84b9fd766`
- `GATE-RECEIPT.json`: `d149c7b5c877bdf3159fde41773d4dd885615274822bc7aa1494c2e2e51a27f4`
- `PRISM-A001-VOLUMES.csv`: `1cada84ff3a9cff1a07377156633466fae042ac77db1057d97f24b2372eb6350`
- `PRISM-A001-THERMO-ATLAS.csv`: `b6f5a2c8b02bddeff11100cfcc465689383787afafe297b9a8ed49fa2358e78d`
- `PRISM-A001-RESULTS.csv`: `f8af24e55f921aaba06ef02ac481398f7cc730dc394b33e162cabd864900ed3f`
- `PRISM-V2-PHASE-DIAGRAM.csv`: `627743465c2ee9c2b1f332de4702afe1cf9c6e64dfad9809d8000e65626674a0`
- `PRISM-V2-N8-ATLAS.csv`: `2af90be74d263f58a56b45f03bcd4b17121fde793d373b1b2c5511927afc4f6b`
- `PRISM-V2-RECEIPT.json`: `dc0191d9148b529cc32d2cf232d07a53629024f8db7b57c4205def91347f9622`
