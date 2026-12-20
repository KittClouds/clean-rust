# LOOKUP-AND-STATE-FRONTIER · Backend Lookup Geometry & Memory Footprint

| Backend | Lookup Table Bytes | Active Scratch Bytes | Total Runtime State (B) | `W1_shortrun` p50 (ms) | `W2_diverse_1x` p50 (ms) | `W7B_EK01_160K` p50 (ms) |
|---|---:|---:|---:|---:|---:|---:|
| `RV_E2` PerNamespaceOpenAddr | 2113568 | 13780237 | 15893805 | 32.303 | 28.352 | 86.635 |
| `RV_E3` DenseHybrid | 1633932 | 13780237 | 15414169 | 33.829 | 28.964 | 84.199 |
| `RV_E4` UnifiedOpenAddr | 3162144 | 13780237 | 16942381 | 31.066 | 30.288 | 91.129 |
