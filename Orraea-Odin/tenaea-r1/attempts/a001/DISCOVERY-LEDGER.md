# TENAEA-R1 (`tenaea-r1-a001`) — Discovery Ledger

- **D1:** Zero-div `GF(257)` folding (`256 ≡ -1 mod 257` + packed `[256]u16` Fermat inverse LUT) ran `BM` over `GF(257)` across `R4` & `R7` with `core_divmod=0` and `0` non-periodic chaos leaks.
- **D2:** Independent-noise `(n0, nx, ny)` curl witness eliminated `FG2 G1C` cancellation (`sigma=32` `1-probe` `FP=271`, `4-avg` `FP=19, Abst=445`), exposing the `sigma >= 48` breakdown boundary.
- **D3:** `3State_3Chal` eliminated `Hidden_AND`/`Hidden_XOR` false auth (`0` wrong) with `0` over-refusals on `Clean_OR`/`AND_3Way`, while honestly exhibiting the `1-of-64_Needle` slip floor (`1,024/1,024`).
- **D4:** Live `Online_Watchdog` revoked `Counterfeit_Mutates_t18` at exact tick `t=18` (`1,024/1,024`), whereas `RankOnly` and `4-Step` admitted all `1,024/1,024`.
- **D5:** Active integer partition splitter (`min sum n_y^2`) achieved `1,024/1,024` exact class resolution on all 4 algebras with `0` false uniqueness on commuting pairs; `20%` flip noise broke elimination (`nofit` + `68` `SL3_Z` false uniq).
- **D6:** Live 4-page `SYZYGY` seam achieved `0` corrupt writes across all `12,288` guarded episodes vs `1,003` corrupt writes on unguarded `Lossy_1Bit+StaleGen`.
- **D7:** Distilled `4 x 64 B` Rung-2 seed capsules + `256 B` CRC32-sealed `Question_Seed_16` vault into `Cold-H 0x00020500` frozen capsule (`H=0/1/32`, `reopen_bytes=0 sha_checks=0 handles=0`, `3/3` tamper refusals, byte-flip `exit=4`).
