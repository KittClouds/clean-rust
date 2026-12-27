# `PHANTOMWING-A002` (V3 · Unified Algebraic-Spectral Baseline)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `phantomwing-a002` (Standalone V3 baseline; frozen `phantomwing/` V1+V2 untouched)
- **Disposition:** **`PARTIAL` (`14/19` oracle gates PASS, `5/19` FAIL — preserved un-retuned as hillclimb baseline for `phantomwing-a003`)**
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `5/5` Odin tests PASS (`0` warm allocs, `2,000/2,000` label-isolation fuzz); `10/10` frozen `phantomwing/` donor SHA-256 unchanged.
- **Determinism:** `origin_root = 0xab7b90e9f1d37e41` (`RUN-01 == RUN-02` byte-identical across JSON & CSVs, `963.62 ms` wall).

## Architecture
- [`src/pw3_algebra.odin`](src/pw3_algebra.odin): Exact bitwise Fast Mobius Transform (`pw3_mobius6`), integer 64-pt WHT, exact Wiener-Khinchin partial-mask XOR autocorrelation (`(WHT(WHT(s)^2)) >> 6`), and bit-packed $\mathbb{F}_2$ Reed-Muller `RM(2, n)` Gaussian elimination (`<= 22` columns).
- [`src/pw3_compiler.odin`](src/pw3_compiler.odin): Unified 5-wire and 6-wire algebraic-guided compilers (`RM(2)` + signed guards + nested guards + 2-pin compound guards + algebraic-ranked Top-2 Shannon cofactor).
- [`src/pw3_witness.odin`](src/pw3_witness.odin): Margin-gated witness arbitration + `K=16` minimax-halving QBC (`0` deception false promos).
- [`src/pw3_online_macros.odin`](src/pw3_online_macros.odin): Autonomous Wake-Sleep Macro Miner (zero hard-coded `MUX`) + Adaptive-Horizon 4-slot online archive.
- [`src/pw3_stream.odin`](src/pw3_stream.odin): Wide-32 `M1+M2` sparse support retina + 16-tick sliding Walsh phase/lag tracker.

See [`RESULTS.md`](RESULTS.md), [`NEGATIVE-RESULTS.md`](NEGATIVE-RESULTS.md), and [`INSPECTION-AND-CLEANUP.md`](INSPECTION-AND-CLEANUP.md).
