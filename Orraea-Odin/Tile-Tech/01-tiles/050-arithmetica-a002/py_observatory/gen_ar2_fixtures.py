"""Strict observatory script for ARITHMETICA-a002 Wave II (B4-B5) external fixtures.

Wave I (B1-B3) is 100% zero-float even in fixture generation (generated in Odin directly).
This script computes ONLY Wave II float64 -> Q16 reference fixtures BEHIND THE GLASS:
  - ar2_wave2_q16.bin (explicitly labeled float64-derived external fixture!):
      1. 1,600 Q16 samples of Hardy Z(t) real part (t in [10.0, 210.0), dt=0.125)
      2. 1,600 Q16 samples of Hardy Z(t) imag companion (Hilbert/RS sin sum) for complex-vs-real test
      3. 1,600 Q16 samples of Chebyshev psi(x) - x (x in [2..1601])
      4. 1,600 Q16 samples of (psi(x) - x) / sqrt(x) (physical normalized domain)
      5. 512   Q16 samples of log-spaced Chebyshev psi(e^u) - e^u (u in [ln(2), ln(1601)])
      6. 512   Q16 samples of (psi(e^u) - e^u) * e^(-u/2) (normalized log-domain!)
  - AR2-FIXTURES-MANIFEST.json: SHA-256 custody lock + explicit float64-derived label.
"""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import struct

OUT_DIR = pathlib.Path(r"C:\orraea-odin-target\arithmetica-a002\fixture")
N_LIN = 1600
N_LOG = 512
T0 = 10.0
DT = 0.125
Q16 = 65536.0
CLAMP_I32 = (1 << 30) - 1


def q16(x: float) -> int:
    v = int(round(x * Q16))
    if v > CLAMP_I32:
        return CLAMP_I32
    if v < -CLAMP_I32:
        return -CLAMP_I32
    return v


def rs_theta(t: float) -> float:
    return (
        0.5 * t * math.log(t / (2.0 * math.pi))
        - 0.5 * t
        - math.pi / 8.0
        + 1.0 / (48.0 * t)
        + 7.0 / (5760.0 * t * t * t)
    )


def hardy_z_pair(t: float) -> tuple[float, float]:
    n_max = int(math.floor(math.sqrt(t / (2.0 * math.pi))))
    th = rs_theta(t)
    re = 0.0
    im = 0.0
    for n in range(1, n_max + 1):
        ang = th - t * math.log(n)
        inv = 1.0 / math.sqrt(n)
        re += math.cos(ang) * inv
        im += math.sin(ang) * inv
    return 2.0 * re, 2.0 * im


def build_psi_table(x_max: int) -> list[float]:
    spf = [0] * (x_max + 1)
    for i in range(2, x_max + 1):
        if spf[i] == 0:
            for j in range(i, x_max + 1, i):
                if spf[j] == 0:
                    spf[j] = i
    psi = [0.0] * (x_max + 1)
    acc = 0.0
    for x in range(2, x_max + 1):
        p0 = spf[x]
        tmp = x
        while tmp % p0 == 0:
            tmp //= p0
        if tmp == 1:
            acc += math.log(p0)
        psi[x] = acc
    return psi


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    x_max = 1 + N_LIN  # 1601
    psi = build_psi_table(x_max)

    z_re = []
    z_im = []
    for i in range(N_LIN):
        t = T0 + i * DT
        re, im = hardy_z_pair(t)
        z_re.append(q16(re))
        z_im.append(q16(im))

    psi_lin = []
    psi_lin_norm = []
    for i in range(N_LIN):
        x = 2 + i
        d = psi[x] - float(x)
        psi_lin.append(q16(d))
        psi_lin_norm.append(q16(d / math.sqrt(float(x))))

    u0 = math.log(2.0)
    u1 = math.log(float(x_max))
    du = (u1 - u0) / float(N_LOG - 1)
    psi_log = []
    psi_log_norm = []
    log_xs = []
    for i in range(N_LOG):
        u = u0 + i * du
        x = math.exp(u)
        xi = min(x_max, max(2, int(round(x))))
        d = psi[xi] - float(xi)
        psi_log.append(q16(d))
        psi_log_norm.append(q16(d / math.sqrt(float(xi))))
        log_xs.append(q16(math.sqrt(float(xi))))

    # Header: <4sIIIIIII (32 B): magic="AW21", ver=1, n_lin=1600, n_log=512, t0_q16, dt_q16, u0_q16, du_q16
    hdr = struct.pack("<4sIIIIIII", b"AW21", 1, N_LIN, N_LOG, q16(T0), q16(DT), q16(u0), q16(du))
    blob = (
        hdr
        + struct.pack(f"<{N_LIN}i", *z_re)
        + struct.pack(f"<{N_LIN}i", *z_im)
        + struct.pack(f"<{N_LIN}i", *psi_lin)
        + struct.pack(f"<{N_LIN}i", *psi_lin_norm)
        + struct.pack(f"<{N_LOG}i", *psi_log)
        + struct.pack(f"<{N_LOG}i", *psi_log_norm)
        + struct.pack(f"<{N_LOG}i", *log_xs)
    )
    bin_path = OUT_DIR / "ar2_wave2_q16.bin"
    bin_path.write_bytes(blob)

    man = {
        "schema": "ar2-fixtures-manifest-v1",
        "wave1_fixture_origin": "zero_float_exact_integer_in_odin",
        "wave2_fixture_origin": "float64_derived_external_q16_behind_glass",
        "formula_leak_to_organisms": False,
        "files": [
            {
                "path": bin_path.as_posix(),
                "bytes": len(blob),
                "sha256": sha256_bytes(blob),
                "n_lin": N_LIN,
                "n_log": N_LOG,
                "q_shift": 16,
            }
        ],
    }
    mp = OUT_DIR / "AR2-FIXTURES-MANIFEST.json"
    mp.write_text(json.dumps(man, indent=2) + "\n", encoding="utf-8")
    print(f"AR2_FIX_OK bytes={len(blob)} sha256={sha256_bytes(blob)}")


if __name__ == "__main__":
    main()
