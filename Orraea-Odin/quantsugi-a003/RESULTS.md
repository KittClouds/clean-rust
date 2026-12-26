# QUANTSUGI-A003 · Results (Perfected Spatial Axis Twin)

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `quantsugi-a003`  
**Predecessors (frozen, untouched):** `quantsugi-a001` (Tile #098), `quantsugi-a002` (Tile #099), `kintsugi-fano`, `qst`, `walshveil`  
**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)  
**Workspace:** `C:\code land\clean-rust\Orraea-Odin\quantsugi-a003\`  
**Output Root:** `C:\orraea-odin-target\quantsugi-a003\`  

## 1. Headline Improvements Over Frozen `quantsugi-a002`

| Metric | Classic `kintsugi-fano` | Frozen `quantsugi-a002` | Perfected `quantsugi-a003` | Verdict |
|---|---:|---:|---:|---|
| `8×8..20×20` 6-harm wrong-patch sweep | `< 432` | `432 / 432` | **`432 / 432` (100%)** | Exact parity preserved |
| **`21×21` full-cell wrong patches (5 harms × 8)** | `16 / 40` | `0 / 40` | **`24 / 40` (`32 / 48` total)** | **`+24` over `a002`, `+50%` over classic!** |
| `22×22` `COLOURS_ONLY` | `0 / 8` | `7 / 8` (`a3_2`) | **`7 / 8` (`a3_2`), `8 / 8` (`a3_1`)** | Zero regression |
| `24×24` `COLOURS_ONLY` | `0 / 8` | `1 / 8` | **`1 / 8`** | Zero regression |
| `50 × 10×10 SCRIBBLE` wall-clock | `13.10–20.43 ms` | `234.47–245.76 ms` | **`40.31–46.07 ms`** | **`5.09×–6.10×` faster** |
| Weight-5 legal codeword swap catch (`d=5` limit) | `0 / 32` | `0 / 32` | **`32 / 32` (100%)** | `32 B` `SHA-256` Canvas Origin Seal |
| Identical-delta pairs | `0 / 4,200` | `4,200 / 4,200` | **`4,200 / 4,200` (100%)** | Exact parity preserved |
| Cryo vs eager bit-exact parity (`18×18`) | — | PASS | **PASS (`0` leaks)** | Verified |
| MDS early-exit exact parity (256 trials) | — | — | **PASS (`139,867` early exits / `244,399` triads)** | `57.2%` immediate triad exits |

## 2. Mechanisms Implemented (`src/qk3_perfected.odin`)

1. **MDS Uniqueness Early-Exit Theorem (`qk3_decode_byte_family`):** For `[7,3,5]` MDS (`d = 5`, max pairwise overlap `= 2`), any codeword matching `agree` of `alive` surviving symbols with `agree == alive` or `2 * agree > alive + 2` is provably unique; the decoder exits on triad `0/1` instead of scanning all 35 triads (`5.09×–6.10×` wall-clock speedup with bit-exact parity over 256 randomized error/erasure trials).
2. **Two-Wave Zero-False-Positive Peeling (`bar = 8` → punctured unique-4 `bar = 7, 6`):**
   - Geometry audit established that every one of the `1,024` Fano families has at most `4` members inside any `21×21` square (`>= 3` alive everywhere), proving `21×21` is MDS-recoverable; `a002` scored `0/40` solely because `bar = 7` falsely erased `55` clean cells (whose uncertified ceiling is `7 × (+1) = +7`).
   - **Wave 1 (`bar = 8`, strict `cert`-only):** mathematically impossible for any clean cell to reach `against >= 8` (and never triggers on `COLOURS_ONLY`, which has at most `3` bad slots). Peels `252 / 441` corrupted interior cells on `21×21` with `0` clean erasures.
   - **Wave 2+ (`bar = 7, 6`, punctured `[5,3,3]`/`[6,3,4]` unique-4 voting in doubt ONLY, never in `mend`):** peels remaining corrupted cells before running the rock-solid `(agree == alive || agree >= 5)` mend, unlocking **`24 / 40` full-cell** (`SCRIBBLE 7/8`, `BLANK 4/8`, `STAMP 6/8`, `FOREIGN 4/8`, `SHIFTED 3/8`, `COLOURS_ONLY 8/8` = `32 / 48` total) on `21×21`.
3. **Cryptographic `SHA-256` Canvas Origin Seal (`qk3_fano_seal` / `qk3_fano_heal_verified`):** Seals all `7,168` canonical bytes of an intact Fano sheet (`32 B` overhead) and returns `.WHOLE_FORGED_REFUSED` on `32 / 32 (100%)` adversarial weight-5 legal codeword swaps.
4. **Margin-Guarded Clean/Scar Tie-Breaking (`qk3_fano_member_doubt`):** Requires `best_score - second_score >= 2` across cross-family scars and clean-confirmed slots before breaking `4-vs-4` coalitions.

## 3. Verification & Artifact Hashes (Client-Computed SHA-256)

- Frozen `quantsugi-a002` regression: `3 / 3` PASS (`672.2 ms`, `0` leaks).
- `quantsugi-a003` unit tests: `3 / 3` PASS (`5.21 ms`, `0` leaks).
- Clean-room Python 3 oracle (`verify_quantsugi_a003.py`): `QUANTSUGI_A003_ORACLE_OK=True` (dual-pass determinism verified after stripping volatile timing; static hygiene `0` floats, `0` `do`, `0` `/` or `%` in `src/qk3_perfected.odin`).

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `Orraea-Odin/quantsugi-a003/src/qk3_perfected.odin` | 18,476 | `67e388ea90bcd4d026d11c13041157100690103fa292f366a296142107fced7f` |
| `Orraea-Odin/quantsugi-a003/src/qk3_test.odin` | 3,743 | `ab09091bc89eb87de4474334c74162ec749af4b2e68116ab49a6384a6adc9a54` |
| `Orraea-Odin/quantsugi-a003/cli/main.odin` | 10,342 | `c897a25df510a8eda45ef21dece2fdfce16d3c887f96121b5a615cd78fa269b3` |
| `Orraea-Odin/quantsugi-a003/verify_quantsugi_a003.py` | 1,416 | `2f38706dba73548bd7141ec0facc192b8fe81de2b90782250a36655fc3c6fb8f` |
| `Orraea-Odin/quantsugi-a003/build_and_run.ps1` | 1,479 | `b5b093cd2ca0ec4cd8cd4f54354295544d4c626ecb7456d9a195a3a12f9c8102` |
| `C:\orraea-odin-target\quantsugi-a003\quantsugi-a003-run1.json` | 1,502 | `33ea523a9b5c67c41c235f31baf966e35faa74adde6402663b98ef91ad82e97e` |
| `C:\orraea-odin-target\quantsugi-a003\quantsugi-a003-run2.json` | 1,502 | `1e0ac2995c7c4ade2cbe2e5529b3e8efd5025fb91befe53e96b0923b8b66f877` |
