# CROSSBAR · `crossbar-a001` Foundational Report

- **Machine / Compiler:** AMD Ryzen 7 5800X3D · Odin `dev-2026-12-nightly:709b1cf` (`-o:speed -microarch:native -vet -warnings-as-errors`)
- **Executable:** `C:/orraea-odin-target/crossbar/a001/crossbar_a001.exe` (`503,296` B, SHA-256 `a26df709d5798fabdb813ee6937f0bcc3e345d7239c900644259bc6694903834`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0` · `ocellus_slots_used=0`
- **Verification:** `4/4` Odin tests (`2.7615 ms`) · `9/9` Python oracle checks · `2/2` dual-pass SHA-256 det · `Cold-H H0/H1/H32` (`reopen_bytes=0 sha_checks=0 handles=0`, `digest=fce1c0b2b62d02ea`), tamper caught, byte-flip refused (`exit=4`).
- **Authority:** `proposed` · **Scientific qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`
- **Inheritance note:** Standalone `route_homeo_*.py/.txt` files were not on disk; verified against the owner-embedded `route_homeo_crucible` script and live ATTENTION R02 anchors (`495ee6f1...`, `b3215d08...`).

## Results

- **C06 Shared Q30 reciprocal (`65,536..131,072`, `65,537` denominators, `0 B` ROM):** `raw_errs = 32,680` → **`corrected_errs = 0`**, `h0 = 32,857, h1 = 32,680, h2 = 0, hgt2 = 0`.
- **C01–C04 Routing (`E=64, D=64`, seeds `11,12,13`, `512` ID + `128` low/high-energy OOD per seed):**
  - `sfwht` `protected`: **`1,536 / 1,536`** hits, **`0 / 384`** OOD false activations, **`0`** ID abstentions, **`0`** shortlist misses, assignments **`3,840 → 1,536`**, **`2,560` vs `40,960` dots (`16×` fewer)** (`~1.27–1.40 ms` vs `exact_global` `~3.83–5.74 ms`).
  - Controls: `fnv` collapsed (`39–47 / 512` hits, `1,409` misses across 3 seeds); `simhash` also hit `512/512` (`~0.60–0.93 ms`) on this isotropic fixture (logged honestly).
- **C07 Substitutable ecology (`8 × 2`, `1,024` skewed reqs):** `unbal_max = 509 → bal_max = 255`, `dead: 8 → 0`, `family_parity = 1,024 / 1,024`.
- **Open items keeping `HOLD`:** trained-model non-isotropic routing workloads, overlapping expert populations, and formal machine-checked rounding proof.
