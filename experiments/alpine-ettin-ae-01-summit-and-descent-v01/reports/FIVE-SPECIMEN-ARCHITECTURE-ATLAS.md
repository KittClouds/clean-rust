# FIVE-SPECIMEN-ARCHITECTURE-ATLAS · AE-01

Clean-room implementations with exact inheritance attribution (`contracts/HISTORICAL-INHERITANCE-MANIFEST.json`).

| Specimen | Architectural Identity | Trainable Params (W64/T4) | Active State (B) | Capsule (B) | Notes |
|---|---|---:|---:|---:|---|
| `AE01-S0` | Exact constructive 24-bit version space + bounded denotation enumerator + typed interpreter | 0 (algorithmic) | 24-bit L0 + candidate set | Variable JSON+HMAC | Rust native (`ae01_cli.exe`) |
| `S1_MLP` (`STANDARD`, `soft_sink`) | W64 T1 | 206,284 | 264 | 1,106,808 | `e_norm=0.0` |
| `S1_GRU` (`STANDARD`, `soft_sink`) | W64 T4 | 227,020 | 260 | 1,217,430 | `e_norm=0.0` |
| `S2_CMM` (`STANDARD`, `soft_sink`) | W64 T4 | 381,708 | 4,100 | 2,049,114 | `e_norm=0.4282` |
| `S3_FPI` (`S3-ADAPTIVE`, `soft_sink`) | W64 T4 | 244,565 | 3,136 | 1,319,412 | `e_norm=0.0` |
| `S3_FPI` (`S3-GUARDED`, `soft_sink`) | W64 T4 | 244,565 | 3,136 | 1,319,408 | `e_norm=0.0` |
| `S3_SEAM` (`STANDARD`, `soft_sink`) | W64 T4 | 244,646 | 3,136 | 1,319,961 | `e_norm=0.0` |
| `S4_PLASTIC_CTM` (`S4-ADAPTIVE`, `soft_sink`) | W64 T4 | 253,917 | 3,904 | 1,366,930 | `e_norm=0.0` |
| `S4_PLASTIC_CTM` (`S4-GUARDED`, `soft_sink`) | W64 T4 | 253,917 | 3,904 | 1,366,926 | `e_norm=0.0` |
| `S2_CMM` (`S2-MDISABLED`, `soft_sink`) | W64 T4 | 381,708 | 4,100 | 2,049,130 | `e_norm=0.4402` |
| `S2_CMM` (`S2-FIXED`, `soft_sink`) | W64 T4 | 381,708 | 4,100 | 2,049,114 | `e_norm=0.4475` |
| `S2_CMM` (`STANDARD`, `explicit_noop`) | W64 T4 | 381,708 | 4,100 | 2,049,120 | `e_norm=0.4475` |
| `S3_FPI` (`S3-FIXED`, `soft_sink`) | W64 T4 | 245,077 | 3,136 | 1,319,400 | `e_norm=1.1188` |
| `S3_FPI` (`S3-ZERO`, `soft_sink`) | W64 T4 | 244,565 | 3,136 | 1,319,396 | `e_norm=0.0` |
| `S4_PLASTIC_CTM` (`S4-FIXED`, `soft_sink`) | W64 T4 | 253,917 | 3,904 | 1,366,918 | `e_norm=0.0` |
| `S4_PLASTIC_CTM` (`S4-NOSYNC`, `soft_sink`) | W64 T4 | 253,917 | 3,904 | 1,366,922 | `e_norm=0.0` |
