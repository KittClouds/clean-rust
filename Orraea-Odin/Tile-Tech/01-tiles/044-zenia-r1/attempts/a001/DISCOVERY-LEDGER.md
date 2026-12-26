# ZENIA-R1 Discovery Ledger

- Exact Fermat-257 `(255,32)/257` + double-angle `tau=12` gives `0/6,144` norm violations with zero floats and zero divisions.
- GF(2^6) Berlekamp-Massey `t=3` + CRC32 SENTINEL guard eliminates 100% of `k=4` over-capacity silent miscorrections (`184 -> 0`).
- Ophione-R1's frozen `0b101101` (45) needle reopens cleanly (`4,096/4,096`, `7` reads) when granted fixed EYE-09.
