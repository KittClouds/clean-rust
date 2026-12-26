# ZENIA-R1 · First-Class Negative & Boundary Results

1. **Naive_Shift Norm Drift (Z0):** `6,144 / 6,144` episodes drift in norm (vs. `0 / 6,144` exact Fermat-257 `(255,32)/257`).
2. **OverGazed Anti-Zeno Trap (Z1):** Continuous `tau=1` staring traps escape at **`82/4,096` (`2.00%`)**, worse than Blind (`332/4,096`).
3. **Unprotected Lossy Transport (Z2):** `No_SYZYGY` commits **`1024/1,024`** corrupt writes (vs. `0` for `SYZYGY_NormGuarded`).
4. **EYE-09 Buggy `k=2` Blindness (Z3):** Buggy XOR parity detects **`0/1,024`** `k=2` needles (fixed EYE-09: `1,024/1,024`).
5. **Unguarded BCH `t=3` Over-Capacity Miscorrections (Z3):** At `k=4`, `BCH_t3_Unguarded` silently miscorrects **`184/1,024`** cases (vs. **`0/1,024`** with SENTINEL guard, catching **`1024/1,024`**!).
6. **Affine 2-Plane Nullspace (Z4):** `EyeA_Deg1` (`S0+S1`) detects **`0/1,024`** weight-4 affine 2-planes (vs. `Joint_AB` `1,024/1,024`).
7. **NOESIS Erased Affine Fiber (Z6):** Reckless fabricator corrupts **`1,024/1,024`**; honest NOESIS emits `UNRESOLVED` + CRC32 QSeed **`3,072/3,072`**.
8. **Classical `O(2^n)` Emulation Scaling Sidecar (Z7):** [{"n_qubits": 6, "state_dim": 64, "bytes": 512, "fwht_ns": 1000}, {"n_qubits": 8, "state_dim": 256, "bytes": 2048, "fwht_ns": 3200}, {"n_qubits": 10, "state_dim": 1024, "bytes": 8192, "fwht_ns": 14900}, {"n_qubits": 12, "state_dim": 4096, "bytes": 32768, "fwht_ns": 48400}, {"n_qubits": 14, "state_dim": 16384, "bytes": 131072, "fwht_ns": 176900}]
9. **Caught & Fixed Build-1 Defect (Z0):** First pass overflowed `i128` at `tau=12` (`(257^12)^2 = 6.97e57 > 1.70e38`); oracle caught it immediately, fixed via exact double-angle identity `cos^2(12*theta) = (cos^2(6*theta) - sin^2(6*theta))^2`.
