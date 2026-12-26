# ARITHMETICA-a001 — Wheel, Wave, Order & Cold-H `0x00020500` Capsules

Output pack: `C:\orraea-odin-target\arithmetica-a001\arithmetica-capsule-pack\`

| File | Bytes | SHA-256 | Role |
| --- | --- | --- | --- |
| `gen_0000.cold_H.bin` | `792` | `0c9a4af8db62c54d0316c91a2bef6f08c7764b933cb41ea6910b7409dc591d7e` | `Cold-H 0x00020500` crystal envelope (`H=0`, `rb=0 sc=0 hd=0`) |
| `MANIFEST.active` | `232` | `2b48f5eb1e58c40367abc6e62c29b6c529c5ad2f67e715f7963d1f2759dac9c4` | Active paged-reader manifest (`H=0`) |
| `arith_fib_bm257_cap.bin` | `64` | `1eab961ecc7402c80be666ddfc3f7c1bb8857bc475fad7bfc4c3f3f955de9c03` | `GF(257)` `L=2` BM law (`Tenaea → Ophione`, `mod 257`) |
| `arith_wheel_210_cap.bin` | `64` | `8bc95ed3018ac218e18a0381251bd0a0f91c95c026f3ad1655c927299f15a199` | `mod 210` wheel sieve (`771‰` elim, `0` FN on `[10,001..20,000]`) |
| `arith_semiprime_order_cap.bin` | `64` | `b85ab6fc445f446f9ab5f26f7df792cb0b33d4d23ae4cfb5f0ea471912646899` | Semiprime order witness (`N=35`, `O(n·2^n)=384` bill tagged) |
| `arith_zeta_qseed_cap.bin` | `64` | `83ddc93b8d77686cdc131cfc86c141d81592cdf56f95afc8afd13ca6f0198434` | RS jump index anchor capsule (`{122, 373, 725, 1177}`) |

## Verification

- `H=0` (`arithmetica-capsule-pack/`): `COLD_WRITE_OK` + `COLD_VERIFY_OK` (`rb=0 sc=0 hd=0`, digest `b370b2930e042f4e…`).
- `H=1` (`cold_h_1/`): `COLD_WRITE_OK` + `COLD_VERIFY_OK` (`rb=0 sc=0 hd=0`, digest `2b1aa683249ab26c…`).
- `H=32` (`cold_h_32/`): `COLD_WRITE_OK` + `COLD_VERIFY_OK` (`rb=0 sc=0 hd=0`, digest `eaf86e19d4597c23…`).
- Tamper test: **`3/3` refused** (`gen_0000.cold_H.bin`, `arith_fib_bm257_cap.bin`, `MANIFEST.active`).
- External byte-flip CLI check (temp copy): **`BYTE_FLIP_EXIT=4`** (expected `4`).
- `A6` `SYZYGY` wire guard (`12,288` eps): **`0 / 8,192`** corrupt writes across `4,096` lossy + `4,096` tamper controls.
