"""Strict observatory script for ARITHMETICA-a001 (Triumvirate Edition).

Computes BEHIND THE GLASS (real float64):
  1. arith_zeta_q16.bin  : 1,600 Q16 samples of Hardy Z(t) (t in [10.0, 210.0], dt=0.125)
                           via exact Riemann-Siegel main sum + 1,600 Q16 samples of
                           Chebyshev oscillation psi(x) - x (x in [2..1601]).
                           STRICTLY UNLABELED (no N(t) or zero-crossing lists inside .bin!).
  2. arith_primes_20k.bin: Exact sieve tables for n in [0..20,000]
                           (is_prime u8, spf u16, mobius mu i8).
  3. arith_zeta_key.json : PYTHON-ONLY key for verify_ar1.py (RS jump indices, zeros).
  4. ARITH-FIXTURES-MANIFEST.json: SHA-256 custody lock.
"""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import struct

OUT_DIR = pathlib.Path(r"C:\orraea-odin-target\arithmetica-a001\fixture")
N_PRIME_MAX = 20000
N_ZETA = 1600
T0 = 10.0
DT = 0.125
Q_SCALE = 65536.0
CLAMP_I32 = (1 << 30) - 1


def q16(x: float) -> int:
    v = int(round(x * Q_SCALE))
    if v > CLAMP_I32:
        return CLAMP_I32
    if v < -CLAMP_I32:
        return -CLAMP_I32
    return v


def riemann_siegel_theta(t: float) -> float:
    return (
        0.5 * t * math.log(t / (2.0 * math.pi))
        - 0.5 * t
        - math.pi / 8.0
        + 1.0 / (48.0 * t)
        + 7.0 / (5760.0 * t * t * t)
    )


def hardy_z_rs(t: float) -> tuple[float, int]:
    N = int(math.floor(math.sqrt(t / (2.0 * math.pi))))
    th = riemann_siegel_theta(t)
    s = 0.0
    for n in range(1, N + 1):
        s += math.cos(th - t * math.log(n)) / math.sqrt(n)
    return 2.0 * s, N


def build_sieve(n_max: int) -> tuple[list[int], list[int], list[int]]:
    is_p = [1] * (n_max + 1)
    spf = [0] * (n_max + 1)
    mu = [1] * (n_max + 1)
    is_p[0] = 0; is_p[1] = 0
    mu[0] = 0; mu[1] = 1
    for i in range(2, n_max + 1):
        if is_p[i]:
            spf[i] = i
            mu[i] = -1
            for j in range(i * 2, n_max + 1, i):
                is_p[j] = 0
                if spf[j] == 0:
                    spf[j] = i
                if (j // i) % i == 0:
                    mu[j] = 0
                else:
                    mu[j] = -mu[j]
    return is_p, spf, mu


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    is_p, spf, mu = build_sieve(N_PRIME_MAX)

    # Pack arith_primes_20k.bin: 16B header + is_prime[20001] u8 + spf[20001] u16 + mu[20001] i8
    n_len = N_PRIME_MAX + 1
    p_hdr = struct.pack("<4sIII", b"ARP1", 1, N_PRIME_MAX, n_len)
    p_blob = (
        p_hdr
        + bytes(is_p)
        + struct.pack(f"<{n_len}H", *spf)
        + struct.pack(f"<{n_len}b", *mu)
    )
    p_path = OUT_DIR / "arith_primes_20k.bin"
    p_path.write_bytes(p_blob)

    # Compute Chebyshev psi(x) - x for x in [2..1601]
    psi = 0.0
    psi_err_q16 = []
    for x in range(2, 2 + N_ZETA):
        # Von Mangoldt Lambda(x): log(p) if x = p^k else 0
        p0 = spf[x]
        if p0 >= 2:
            tmp = x
            while tmp % p0 == 0:
                tmp //= p0
            if tmp == 1:
                psi += math.log(p0)
        psi_err_q16.append(q16(psi - float(x)))

    # Compute Hardy Z(t) via Riemann-Siegel main sum (t in [10.0, 210.0), dt=0.125)
    z_q16 = []
    z_floats = []
    ns = []
    zero_crossings_t = []
    rs_jumps = []
    for i in range(N_ZETA):
        t = T0 + i * DT
        zv, N = hardy_z_rs(t)
        z_floats.append(zv)
        z_q16.append(q16(zv))
        ns.append(N)
        if i > 0:
            if (z_floats[i - 1] >= 0.0 and zv < 0.0) or (z_floats[i - 1] < 0.0 and zv >= 0.0):
                zero_crossings_t.append({"idx": i, "t": round(t, 4)})
            if N != ns[i - 1]:
                rs_jumps.append({"idx": i, "t": round(t, 4), "old_N": ns[i - 1], "new_N": N})

    # Pack arith_zeta_q16.bin: 32B header + z_q16[1600] i32 + psi_err_q16[1600] i32 (STRICTLY UNLABELED!)
    z_hdr = struct.pack("<4sIIIIIIi", b"ARZ1", 1, N_ZETA, q16(T0), q16(DT), 16, 0, 0)
    z_blob = z_hdr + struct.pack(f"<{N_ZETA}i", *z_q16) + struct.pack(f"<{N_ZETA}i", *psi_err_q16)
    z_path = OUT_DIR / "arith_zeta_q16.bin"
    z_path.write_bytes(z_blob)

    key_obj = {
        "schema": "arith-zeta-key-v1",
        "t0": T0, "dt": DT, "n_samples": N_ZETA,
        "prime_count_20k": sum(is_p),
        "prime_count_10k": sum(is_p[:10001]),
        "rs_jumps": rs_jumps,
        "n_zero_crossings": len(zero_crossings_t),
        "first_10_zeros": zero_crossings_t[:10],
        "note": "PYTHON-ONLY oracle key; Odin arithmetica_a001.exe NEVER reads this file.",
    }
    k_bytes = (json.dumps(key_obj, indent=2) + "\n").encode("utf-8")
    k_path = OUT_DIR / "arith_zeta_key.json"
    k_path.write_bytes(k_bytes)

    man = {
        "schema": "arith-fixtures-manifest-v1",
        "files": [
            {"path": p_path.as_posix(), "bytes": len(p_blob), "sha256": sha256_bytes(p_blob)},
            {"path": z_path.as_posix(), "bytes": len(z_blob), "sha256": sha256_bytes(z_blob)},
            {"path": k_path.as_posix(), "bytes": len(k_bytes), "sha256": sha256_bytes(k_bytes)},
        ],
    }
    (OUT_DIR / "ARITH-FIXTURES-MANIFEST.json").write_text(json.dumps(man, indent=2) + "\n", encoding="utf-8")
    print(f"ARITH_FIX_OK primes_20k={sum(is_p)} p_bytes={len(p_blob)} p_sha={sha256_bytes(p_blob)} z_bytes={len(z_blob)} z_sha={sha256_bytes(z_blob)} zeros={len(zero_crossings_t)} rs_jumps={[j['t'] for j in rs_jumps]}")


if __name__ == "__main__":
    main()
