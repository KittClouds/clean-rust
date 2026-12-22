#!/usr/bin/env python3
"""Independent complex-matrix verification for quantum_mind_v2 (Cliffords, Qutrit W_3, F_3)."""

import json
import sys
import numpy as np

I2 = np.eye(2, dtype=complex)
X2 = np.array([[0, 1], [1, 0]], dtype=complex)
Z2 = np.array([[1, 0], [0, -1]], dtype=complex)
H2 = np.array([[1, 1], [1, -1]], dtype=complex) / np.sqrt(2.0)
S2 = np.array([[1, 0], [0, 1j]], dtype=complex)
CNOT = np.array([
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 0, 1],
    [0, 0, 1, 0],
], dtype=complex)
CZ = np.diag([1, 1, 1, -1]).astype(complex)

# Qutrit (Z_3) exact complex clock/shift matrices
OMEGA = np.exp(2j * np.pi / 3.0)
X3 = np.array([[0, 0, 1], [1, 0, 0], [0, 1, 0]], dtype=complex)
Z3 = np.diag([1.0, OMEGA, OMEGA ** 2])


def weyl2_mat(x, z, p):
    m = np.array([[1.0 + 0j]])
    for q in range(2):
        xq, zq = (x >> q) & 1, (z >> q) & 1
        op = I2
        if xq and not zq: op = X2
        elif not xq and zq: op = Z2
        elif xq and zq: op = X2 @ Z2
        m = np.kron(m, op)
    return (1j ** (p & 3)) * m


def weyl2_H(w, q):
    x, z, p = w
    bit = 1 << q
    xq, zq = (x >> q) & 1, (z >> q) & 1
    return ((x & ~bit) | (zq << q), (z & ~bit) | (xq << q), (p + 2 * (xq & zq)) & 3)


def weyl2_S(w, q):
    x, z, p = w
    xq = (x >> q) & 1
    return (x, z ^ (xq << q), (p + xq) & 3)


def weyl2_CNOT(w, c, t):
    x, z, p = w
    xc, zt = (x >> c) & 1, (z >> t) & 1
    return (x ^ (xc << t), z ^ (zt << c), p)


def main():
    err = 0
    # 1. Verify H, S, CNOT, CZ on ALL 64 2-qubit Weyl operators against exact 4x4 matrices!
    # Note: weyl2_mat uses qubit 0 as outer/left Kronecker factor (np.kron(q0, q1)).
    gates = [
        ("H0", np.kron(H2, I2), lambda w: weyl2_H(w, 0)),
        ("S0", np.kron(S2, I2), lambda w: weyl2_S(w, 0)),
        ("CNOT01", CNOT, lambda w: weyl2_CNOT(w, 0, 1)),
        ("CZ01", CZ, lambda w: weyl2_H(weyl2_CNOT(weyl2_H(w, 1), 0, 1), 1)),
    ]
    all_2q = [(x, z, p) for x in range(4) for z in range(4) for p in range(4)]
    for name, U, fn in gates:
        for w in all_2q:
            expected = U @ weyl2_mat(*w) @ U.conj().T
            got = weyl2_mat(*fn(w))
            if not np.allclose(expected, got):
                print(f"CLIFFORD MISMATCH {name} w={w}")
                err += 1

    # 2. Verify Qutrit W_3 multiplication & commutation across ALL 27 x 27 = 729 pairs!
    all_1q3 = [(x, z, p) for x in range(3) for z in range(3) for p in range(3)]
    m3 = {w: (OMEGA ** w[2]) * (np.linalg.matrix_power(X3, w[0]) @ np.linalg.matrix_power(Z3, w[1])) for w in all_1q3}
    for a in all_1q3:
        for b in all_1q3:
            c = ((a[0] + b[0]) % 3, (a[1] + b[1]) % 3, (a[2] + b[2] + a[1] * b[0]) % 3)
            if not np.allclose(m3[a] @ m3[b], m3[c]):
                print(f"QUTRIT MUL MISMATCH {a} {b}")
                err += 1
            comm_mat = np.allclose(m3[a] @ m3[b], m3[b] @ m3[a])
            comm_int = ((a[0] * b[1] - a[1] * b[0]) % 3) == 0
            if comm_mat != comm_int:
                print(f"QUTRIT COMM MISMATCH {a} {b}")
                err += 1

    print(json.dumps({
        "schema": "QUANTUM-MIND-V2-ORACLE-V01",
        "clifford_2q_checked": 4 * 64,
        "qutrit_weyl3_pairs_checked": 729,
        "mismatches": err,
        "status": "PASS" if err == 0 else "FAIL",
    }, indent=2))
    return 0 if err == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
