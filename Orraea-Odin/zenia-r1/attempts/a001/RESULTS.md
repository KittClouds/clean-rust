# ZENIA-R1 (`zenia-r1-a001`) — Results

- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\zenia-r1\zenia_r1_a001.exe` (`516608` B, SHA-256 `bf2af90dd686ce7c9f4c00bc52f4bdd0faaf27635fcdc9a66f734bb42e9c59ee`)
- **Core ABI:** Exact `4 x 4,096 = 16,384 B` (`#align(64)`, 0 dead B); `float=0 do=0 forbidden=0 core_divmod=0`; `odin test 3/3` (`247.7 us`)
- **Scale & Determinism:** `137,216` eps (`8.38 MiB`) in `15.5 ms` (16T) / `23.8 ms` (1T); `1T == 16T == RUN-01 == RUN-02` SHA-256 bit-exact across all 8 `.bin` ledgers; `mother_ok = 137,216/137,216` (`e1adacbf...`)
- **Donor Custody:** `1,132/1,132` donor files + `18/18` capsule files unchanged (`0/0/0`)
- **Cold-H (`0x00020500`):** `H=0/1/32` OK, tamper rejected, byte-flip `exit=4`, digest `11e364ef5c6203c499a3798f120c231d22884a90d2568c8c01b62fe975cd82e2`
- **Z0 Zeno Ladder (Exact Fermat-257, 0 norm viols):** `tau=12: 7/1024 (0.68%)`, `6: 319 (31.15%)`, `4: 462 (45.12%)`, `3: 579 (56.54%)`, `2: 685 (66.89%)`, `1: 846 (82.62%)`
- **Z1 Anti-Zeno (`/4,096`):** Blind `332`, OverGaze `82`, **ZeniaRes `3168`**, Oracle `3528`
- **Z2 CHP/SYZYGY:** `0` corrupt writes under SYZYGY (`1,024/1,024` lossy refused) vs `1,024` unprotected
- **Z3 Coded Eyes:** EYE-09 `k=2` fixed `0 -> 1,024`; BCH-BM `t=3` exact **`1,024/1,024`** for `k=1,2,3`; SENTINEL `0` miscorrections at `k=4` (`1024/1,024` caught)
- **Z4 Nullspace:** `EyeA=0/1,024`, `JointAB=1,024/1,024` on affine 2-planes; ARITHMOS mean reads `20.50`
- **Z5 Eye 10 (`/4,096`):** Naive `1024`, BelnapOnly `2048`, GazeBlind `3072`, **ZeniaFull `4096`**
- **Z6 Affine Fiber & ANASTASIS:** `3,072/3,072` honest `UNRESOLVED`; `0b101101` reopened **`4,096/4,096`** in `7` reads via EYE-09 (vs PointOnly `273/1,024`)
- **Z7 Period Spectrum:** Integer 64-pt FWHT peak_mag `ModExp=32`, `Pisano257=16`, `Sturmian=48`, `ZetaRS=32`
