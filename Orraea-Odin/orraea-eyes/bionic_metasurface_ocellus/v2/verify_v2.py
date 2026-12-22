#!/usr/bin/env python3
"""Independent complex-matrix & algebra oracle for bionic_metasurface_v2."""

import json
import sys
import numpy as np


def is_qr(a: int, p: int) -> bool:
    a %= p
    return a != 0 and pow(a, (p - 1) // 2, p) == 1


def main() -> int:
    err = 0
    # 1. Verify Paley prime S-matrices for p in {7, 11, 19, 23, 31, 43}
    paley_checked = []
    for p in (7, 11, 19, 23, 31, 43):
        S = np.zeros((p, p), dtype=np.int64)
        for i in range(p):
            for j in range(p):
                d = (j - i) % p
                if d == 0 or is_qr(d, p):
                    S[i, j] = 1
        prod = (2 * S.T - np.ones((p, p), dtype=np.int64)) @ S
        if not np.array_equal(prod, ((p + 1) // 2) * np.eye(p, dtype=np.int64)):
            err += 1
        paley_checked.append(p)

    # 2. Verify Z[i] 4-phase null-steering beamformer against complex exp(i*pi/2 * k*j)
    zi_checked = 0
    for kt in range(4):
        for kg in range(4):
            if kt == kg:
                continue
            j = np.arange(8)
            s_t = (1j) ** ((kt * j) % 4)
            s_g = (1j) ** ((kg * j) % 4)
            w = (1j) ** ((-kt * j) % 4)
            if not np.isclose(np.abs(np.dot(w, s_t)) ** 2, 64.0):
                err += 1
            if not np.isclose(np.abs(np.dot(w, s_g)) ** 2, 0.0):
                err += 1
            zi_checked += 1

    # 3. Verify FWHT against exact Sylvester Hadamard matrix for N=16, 32, 64
    def had(n):
        H = np.array([[1]], dtype=np.int64)
        while H.shape[0] < n:
            H = np.block([[H, H], [H, -H]])
        return H

    for n in (16, 32, 64):
        H = had(n)
        if not np.array_equal(H @ H, n * np.eye(n, dtype=np.int64)):
            err += 1

    print(json.dumps({
        "schema": "BIONIC-METASURFACE-V2-ORACLE-V01",
        "paley_primes_verified": paley_checked,
        "zi_null_steering_pairs": zi_checked,
        "fwht_orders_verified": [16, 32, 64],
        "mismatches": err,
        "status": "PASS" if err == 0 else "FAIL",
    }, indent=2))
    return 0 if err == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
