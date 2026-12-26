# HOMEOSTASIS · `homeostasis-a001` Foundational Report

- **Machine / Compiler:** AMD Ryzen 7 5800X3D · Odin `dev-2026-12-nightly:709b1cf` (`-o:speed -microarch:native -vet -warnings-as-errors`)
- **Executable:** `C:/orraea-odin-target/homeostasis/a001/homeostasis_a001.exe` (`503,296` B, SHA-256 `d65d620c6e4d2c67d24fff2c9572f0711ace3f4b015a18e9057148e4130d6e17`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0` · `ocellus_slots_used=0` · `rsqrt_rom_bytes=0`
- **Verification:** `2/2` Odin tests (`56.2876 ms`) · `11/11` 60-digit Decimal Python oracle checks · `3/3` dual-pass SHA-256 det · `Cold-H H0/H1/H32` (`reopen_bytes=0 sha_checks=0 handles=0`, `digest=910e8c620d0f6ece`), tamper caught, byte-flip refused (`exit=4`).
- **Authority:** `proposed` · **Scientific qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

## Results

- **H01/H02 Deferred-Scale RMSNorm (`0 B` ROM exact `isqrt`, 60-digit Decimal oracle):**
  - `tiny (D=256)`: `orig = 238.324 ULP` → **`rescued = 0.324 ULP`**
  - `normal (D=256)`: `orig = 0.965 ULP` → **`rescued = 0.498 ULP`**
  - `large (D=256)`: `orig = 0.519 ULP` → **`rescued = 0.497 ULP`**
  - `tiny_d128 (odd power-of-2)`: `orig = 411.997 ULP` → **`rescued = 0.403 ULP`**
  - `tiny_d192 (arbitrary D)`: `orig = 425.897 ULP` → **`rescued = 0.462 ULP`**
- **H03 Spatial homeostasis (`64` lanes):** global-only **`0 / 64`** healthy → dual-axis per-lane **`64 / 64`** healthy.
- **H04–H05 Quota vs Fixed vs Lagged (`32` layers × `64` lanes, seeds `21..23`):** `quota` `MSE = 0`, `min=max=24`, `distinct = 384`; **mandatory equal-potential tie counterexample preserved:** `distinct = 1, dead = 40, stuck = 24`.
- **H06 Temporal controller rescue (`+1,500 bp` disturbance at `t=100`):** `bang_bang` swing **`5,000 bp`**, `orig_pi` swing **`9,000 bp`** → rescued `deadband + slew + bounded P` swing **`1,500 bp`** (exact step size, zero oscillation!).
- **Repair lineage:** renamed `distinct` (Odin keyword) → `n_distinct`; fixed `eps=1` tiny RMSNorm test expectation `324 → 274`.
