# DORMANT OPTIMIZER COMPRESSION FRONTIER (`Stage B3`)

- **Block-8 `int8/uint8` Dormant Compression:** Persistent state `64 B` vs `fp64 264 B` (`75.8%` reduction `>= 25%`); `T=256` NI upper degradation related=`+0.000002`, reversal=`-0.000000` (`Compression_Gate=True`).

| Arm | Dormant B | Peak B | Cold B | I/O B | Related MSE | Reversal MSE |
|---|---:|---:|---:|---:|---:|---:|
| fp64_resident | 264 | 456 | 0 | 0 | 0.00895 | 0.04439 |
| fp32_dormant | 136 | 456 | 0 | 0 | 0.00895 | 0.04439 |
| block8_quant_dormant | 64 | 456 | 0 | 0 | 0.00895 | 0.04439 |
| discarded | 0 | 328 | 0 | 0 | 0.01357 | 0.14105 |
| cold_reload | 0 | 456 | 264 | 528 | 0.00895 | 0.04439 |
| replay_reconstruct | 0 | 9600 | 9216 | 9216 | 0.00895 | 0.04439 |
