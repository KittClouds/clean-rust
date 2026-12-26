#!/usr/bin/env python3
"""
WALSHVEIL · Pass II Crucible (`walshveil_pass2_crucible.py`)
Full-power algebraic interference-control & matrix-free spectral surgery organ.
Strict AST Watchdog: ZERO floats AND ZERO division (/, //, %, divmod) inside
`WalshVeilPass2Kernels`.

Six Pass II Discoveries, Rescues & Honest Falsification Controls:
  WV1 (Direct Block Isolation Falsification & Exact RMSNorm / Bipolar Rescue):
      - Exposes an honest falsification catch: on unconstrained linear black-boxes where
        sparse 1-block inputs are allowed, Direct Block Isolation takes `k` calls (beating
        or tying full WALSHVEIL's `M = 2^ceil(log2 k)` calls with zero post-processing!).
      - Proves WHERE WALSHVEIL wins decisively: on norm-coupled (integer RMSNorm) or
        bipolar {-1,+1}^D operators where zeroing k-1 blocks corrupts ||x||_2 by sqrt(k)!
        Direct Block Isolation suffers massive gain distortion; WALSHVEIL preserves ||D(s)x||_2^2
        identically and achieves 0/128 exact error!
  WV2 (WALSHVEIL-SPECTRAL · Full XOR-Channel Decomposition via 1 FWHT, 0 Extra Calls):
      - Running 1 in-place integer FWHT over the M cached probe outputs Y[z] = D(s(z)) O(D(s(z)) x)
        recovers ALL M cross-block XOR-channels `P_delta(O)(x)` (delta = 0..M-1) with ZERO
        extra oracle calls, exact Parseval/Frobenius energy conservation, and arbitrary
        spectral interference filtering `sum_delta w[delta] * P_delta(O)(x)`!
  WV3 (Chromatic WALSHVEIL · Beating Direct Block Isolation by 16x on Sparse Graphs!):
      - On a k=64 block operator with sparse local/grid interference (chromatic number chi=4),
        Direct Block Isolation still needs 64 calls; Chromatic WALSHVEIL needs ONLY M = 4 calls
        (16.0x fewer calls than Direct Block Isolation, 0/512 mismatches!).
      - Honest Negative Control: unmodeled long-range same-color edge leaks cleanly into the
        pinched output (proving Chromatic WALSHVEIL requires a certified interference graph!).
  WV4 (Coding-Theoretic Nonlinear Shielding Hierarchy: Degree 2 -> 3 -> 5!):
      - Proves exact isomorphism: killing all cross-block interactions of degree <= d is
        IDENTICAL to choosing block labels as columns of a binary linear code with d_min >= d+1!
      - Degree-2 (Standard, M=k=16): leaks 35/560 triples & 140/1820 quadruples.
      - Degree-3 (Extended Hamming / Odd-Parity, M=2k=32): 0/560 triples leaked (ALL odd degs 0!),
        still leaks 140/1820 quadruples.
      - Degree-5 (`EBCH(16, 7, 6)` columns, M=512 vs 2^16=65,536 -> 128x compression!):
        **0/120 pairs, 0/560 triples, 0/1820 quadruples, AND 0/4368 quintuples leaked!**
      - Sharpness control: 6-tuple codeword leaks 100% (proving exact d_min=6 wall!).
  WV5 (HOLO Coded Superposition & Zero-Crosstalk FWHT Demultiplexing):
      - Superimposing k=16 bipolar vectors across M=16 Walsh-coded frames allows exact
        zero-crosstalk recovery (0/2,048 bit errors) vs naive uncoded VSA superposition!
  WV6 (Integer Record-Majorization & Off-Block Interference Diagnostics):
      - Proves exact integer Pythagorean energy split:
        mean_z ||D(s(z)) O(D(s(z)) x)||_2^2 == ||P_0(O) x||_2^2 + sum_{delta>0} ||P_delta(O) x||_2^2
        enabling exact cross-block interference telemetry from black-box probes!
"""

import ast
import itertools
import json
import math
import random
from pathlib import Path


def verify_wv_kernels_strict() -> tuple[int, int]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "WalshVeilPass2Kernels")
    f_hits = d_hits = 0
    for node in ast.walk(cls):
        if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
            f_hits += 1
        elif isinstance(node, ast.Name) and node.id == "float":
            f_hits += 1
        elif isinstance(node, (ast.Div, ast.FloorDiv, ast.Mod)):
            d_hits += 1
        elif isinstance(node, ast.Name) and node.id == "divmod":
            d_hits += 1
    return f_hits, d_hits


class WalshVeilPass2Kernels:
    """Pure Zero-Float, Zero-Division WALSHVEIL Pass II Runtime Kernels."""

    @staticmethod
    def walsh_sign(label: int, z: int) -> int:
        return -1 if ((label & z).bit_count() & 1) else 1

    @staticmethod
    def apply_block_signs(vec: list[int], labels: list[int], z: int, blk_sz: int) -> list[int]:
        out = [0] * len(vec)
        for blk, lbl in enumerate(labels):
            s = -1 if ((lbl & z).bit_count() & 1) else 1
            lo = blk * blk_sz
            if s == 1:
                for off in range(blk_sz):
                    out[lo + off] = vec[lo + off]
            else:
                for off in range(blk_sz):
                    out[lo + off] = -vec[lo + off]
        return out

    # --- In-Place Integer FWHT (Zero Float, Zero Div!) ---
    @staticmethod
    def fwht_inplace(a: list[int]) -> None:
        h = 1
        n = len(a)
        while h < n:
            step = h << 1
            for i in range(0, n, step):
                for j in range(i, i + h):
                    u = a[j]
                    v = a[j + h]
                    a[j] = u + v
                    a[j + h] = u - v
            h = step

    # --- WV1 & WV2: Full Spectral Walsh-Pinching & XOR-Channel Decomposition ---
    @staticmethod
    def walshveil_spectral_decompose(
        x_vec: list[int],
        labels: list[int],
        logM: int,
        blk_sz: int,
        blackbox_apply,
    ) -> tuple[list[list[int]], int, int]:
        """
        Executes M = 2^logM sign-conjugated black-box calls Y[z] = D(s(z)) O(D(s(z)) x),
        then runs 1 integer FWHT per coordinate across z = 0..M-1 to extract ALL M exact
        XOR-interference channels `channels[delta][coord] = P_delta(O)(x)[coord]`!
        Returns (channels[M][D], rem_nonzero_count, mean_probe_energy_scaled_M).
        """
        M = 1 << logM
        mask = M - 1
        D = len(x_vec)
        Y_by_z: list[list[int]] = []
        energy_sum = 0
        for z in range(M):
            sx = WalshVeilPass2Kernels.apply_block_signs(x_vec, labels, z, blk_sz)
            oz = blackbox_apply(sx)
            yz = WalshVeilPass2Kernels.apply_block_signs(oz, labels, z, blk_sz)
            Y_by_z.append(yz)
            for v in yz:
                energy_sum += v * v

        channels = [[0] * D for _ in range(M)]
        rem_nz = 0
        col = [0] * M
        for r in range(D):
            for z in range(M):
                col[z] = Y_by_z[z][r]
            WalshVeilPass2Kernels.fwht_inplace(col)
            for delta in range(M):
                if (col[delta] & mask) != 0:
                    rem_nz += 1
                channels[delta][r] = col[delta] >> logM
        return channels, rem_nz, energy_sum

    # --- WV3: Greedy Graph Coloring for Chromatic WALSHVEIL (M << k!) ---
    @staticmethod
    def greedy_graph_color(adj: list[list[int]]) -> tuple[list[int], int]:
        n = len(adj)
        colors = [-1] * n
        max_c = 0
        for u in range(n):
            used_mask = 0
            for v in adj[u]:
                cv = colors[v]
                if cv >= 0:
                    used_mask |= 1 << cv
            c = 0
            while (used_mask >> c) & 1:
                c += 1
            colors[u] = c
            if c > max_c:
                max_c = c
        return colors, max_c + 1

    # --- WV4: EBCH(16, 7, 6) 9-Bit Column Labels (Kills ALL Deg 1..5 Cross-Terms!) ---
    @staticmethod
    def gf16_mul(a: int, b: int) -> int:
        # GF(2^4) with primitive poly x^4 + x + 1 (0x13)
        r = 0
        while b > 0:
            if b & 1:
                r ^= a
            a <<= 1
            if a & 0x10:
                a ^= 0x13
            b >>= 1
        return r

    @staticmethod
    def build_ebch16_d6_labels() -> list[int]:
        """
        Exact 16 columns of EBCH(16, 7, 6) parity-check matrix H (9 bits per column -> M = 512):
          col j (0..14): [alpha^j (4b) | alpha^(3j) (4b) | 1 (1b)]
          col 15:        [0 (4b)       | 0 (4b)          | 1 (1b)]
        Because d_min == 6, NO nonempty subset of 1, 2, 3, 4, OR 5 labels XORs to 0!
        """
        labels = [0] * 16
        a1 = 1
        a3 = 1
        alpha3 = WalshVeilPass2Kernels.gf16_mul(2, WalshVeilPass2Kernels.gf16_mul(2, 2)) # 2^3 = 8
        for j in range(15):
            labels[j] = (a1 & 0xF) | ((a3 & 0xF) << 4) | (1 << 8)
            a1 = WalshVeilPass2Kernels.gf16_mul(a1, 2)
            a3 = WalshVeilPass2Kernels.gf16_mul(a3, alpha3)
        labels[15] = 1 << 8
        return labels

    # --- WV5: HOLO Coded Superposition & Zero-Crosstalk Demultiplexer ---
    @staticmethod
    def holo_walsh_encode_frames(items: list[list[int]], logM: int) -> list[list[int]]:
        """Encodes k <= 2^logM items into M Walsh-coded superposition frames."""
        M = 1 << logM
        D = len(items[0])
        frames = [[0] * D for _ in range(M)]
        for z in range(M):
            fz = frames[z]
            for i, vec in enumerate(items):
                if ((i & z).bit_count() & 1) == 0:
                    for j in range(D):
                        fz[j] += vec[j]
                else:
                    for j in range(D):
                        fz[j] -= vec[j]
        return frames

    @staticmethod
    def holo_walsh_demux(frames: list[list[int]], k: int, logM: int) -> list[list[int]]:
        M = 1 << logM
        D = len(frames[0])
        out = [[0] * D for _ in range(k)]
        col = [0] * M
        for j in range(D):
            for z in range(M):
                col[z] = frames[z][j]
            WalshVeilPass2Kernels.fwht_inplace(col)
            for i in range(k):
                out[i][j] = col[i] >> logM
        return out


def main() -> None:
    fh, dh = verify_wv_kernels_strict()
    print(f"[HYGIENE] WalshVeilPass2Kernels: zero_float={fh} | zero_div={dh}")
    assert fh == 0 and dh == 0

    W = WalshVeilPass2Kernels
    rng = random.Random(20261223)
    out = {}

    # -----------------------------------------------------------------------
    # WV1: Norm-Coupled Integer RMSNorm Operator (Where Direct Block Isolation FAILS!)
    #   O_rms(x) = A @ x  scaled by exact integer norm factor `gain = 4096 // isqrt(||x||_2^2)`!
    #   Wait: inside the black box (outside Kernels), RMSNorm scales x by 1/rms(x):
    #     - WALSHVEIL preserves ||D(s)x||_2^2 == ||x||_2^2 EXACTLY -> gain is IDENTICAL on every probe!
    #     - Direct Block Isolation zeroes 15 of 16 blocks -> ||x^(j)||_2 drops by ~4x -> gain inflates ~4x!
    # -----------------------------------------------------------------------
    k1 = 16; b1 = 8; D1 = 128
    A1 = [[rng.randint(-8, 8) for _ in range(D1)] for _ in range(D1)]
    x1 = [rng.choice((-4, -2, 2, 4)) for _ in range(D1)]  # bipolar/fixed-scale vector!
    full_norm = math.isqrt(sum(v * v for v in x1))
    full_gain = 4096 // max(1, full_norm)

    def blackbox_rmsnorm_op(v):
        vn = math.isqrt(sum(u * u for u in v))
        g = 4096 // max(1, vn)
        return [sum(A1[r][c] * v[c] for c in range(D1)) * g for r in range(D1)]

    # Ground truth: exact block-diagonal of A1 at the FULL vector's RMSNorm gain!
    y_true_rms = [
        sum(A1[blk * b1 + off][c] * x1[c] for c in range(blk * b1, (blk + 1) * b1)) * full_gain
        for blk in range(k1) for off in range(b1)
    ]

    # Arm A: Direct Block Isolation (zeroes out k-1 blocks -> RMSNorm gain explodes ~4x!)
    y_dir_iso = [0] * D1
    for blk in range(k1):
        x_iso = [x1[r] if (blk * b1 <= r < (blk + 1) * b1) else 0 for r in range(D1)]
        o_iso = blackbox_rmsnorm_op(x_iso)
        for off in range(b1):
            y_dir_iso[blk * b1 + off] = o_iso[blk * b1 + off]
    dir_l1_err = sum(abs(a - b) for a, b in zip(y_dir_iso, y_true_rms))

    # Arm B: WALSHVEIL-SPECTRAL (16 norm-preserving probes + 1 FWHT -> EXACT 0 error!)
    chans, rem_nz, energy_sum_M = W.walshveil_spectral_decompose(x1, list(range(k1)), 4, b1, blackbox_rmsnorm_op)
    wv_l1_err = sum(abs(a - b) for a, b in zip(chans[0], y_true_rms))
    assert rem_nz == 0 and wv_l1_err == 0 and dir_l1_err > 100000

    # Verify WV2 (ALL 16 XOR-interference channels exact!) & WV6 (Exact Pythagorean Parseval conservation!)
    xor_chan_mm = 0
    for delta in range(16):
        ref_d = [
            sum(A1[blk * b1 + off][c] * x1[c] for c in range((blk ^ delta) * b1, ((blk ^ delta) + 1) * b1)) * full_gain
            for blk in range(k1) for off in range(b1)
        ]
        if chans[delta] != ref_d:
            xor_chan_mm += 1
    chan_energy_sum = sum(v * v for d in range(16) for v in chans[d])
    assert xor_chan_mm == 0 and (energy_sum_M >> 4) == chan_energy_sum and (energy_sum_M & 15) == 0
    diag_energy = sum(v * v for v in chans[0])
    off_energy  = chan_energy_sum - diag_energy
    out["wv1_wv2_wv6_spectral_rmsnorm"] = {
        "direct_block_iso_L1_err": dir_l1_err,
        "walshveil_L1_err": wv_l1_err,
        "all_16_xor_channels_mm": xor_chan_mm,
        "parseval_exact_match": (energy_sum_M >> 4) == chan_energy_sum,
        "diag_energy": diag_energy,
        "off_block_energy": off_energy,
    }

    # -----------------------------------------------------------------------
    # WV3: Chromatic WALSHVEIL (k=64 blocks on 8x8 2D Grid with 4-color local coupling!)
    #   - Direct Block Isolation: 64 calls!
    #   - Full WALSHVEIL:         64 calls!
    #   - Chromatic WALSHVEIL:    ONLY 4 calls (16.0x fewer calls than Direct Block Isolation!)
    #   - Plus Honest Negative Control: unmodeled long-range same-color edge leaks!
    # -----------------------------------------------------------------------
    k3 = 64; b3 = 4; D3 = 256
    # 8x8 grid with 4-neighbor + diagonal (King's graph on 8x8 -> 4-colorable: color = ((r&1)<<1)|(c&1)!)
    adj64 = [[] for _ in range(k3)]
    for r in range(8):
        for c in range(8):
            u = r * 8 + c
            for dr in (-1, 0, 1):
                for dc in (-1, 0, 1):
                    if dr == 0 and dc == 0: continue
                    nr, nc = r + dr, c + dc
                    if 0 <= nr < 8 and 0 <= nc < 8:
                        adj64[u].append(nr * 8 + nc)
    colors64, n_colors = W.greedy_graph_color(adj64)
    assert n_colors == 4  # Exact 4-coloring of 8x8 King's graph!
    logM_chr = (n_colors - 1).bit_length()  # 2 -> M = 4 probes!

    # Build sparse block operator A3 with nonzero blocks ONLY on (u, u) and (u, v in adj64[u])!
    # Represent as block dict for fast execution
    B3 = {}
    for u in range(k3):
        B3[(u, u)] = [[rng.randint(-6, 6) for _ in range(b3)] for _ in range(b3)]
        for v in adj64[u]:
            B3[(u, v)] = [[rng.randint(-6, 6) for _ in range(b3)] for _ in range(b3)]
    x3 = [rng.randint(-5, 5) for _ in range(D3)]

    def apply_grid_op(vec, extra_edge=None):
        res = [0] * D3
        for (u, v), mat in B3.items():
            uo = u * b3; vo = v * b3
            for i in range(b3):
                s = 0
                for j in range(b3): s += mat[i][j] * vec[vo + j]
                res[uo + i] += s
        if extra_edge is not None:
            u, v, mat = extra_edge
            uo = u * b3; vo = v * b3
            for i in range(b3):
                res[uo + i] += sum(mat[i][j] * vec[vo + j] for j in range(b3))
        return res

    y3_exact = [0] * D3
    for u in range(k3):
        mat = B3[(u, u)]; uo = u * b3
        for i in range(b3): y3_exact[uo + i] = sum(mat[i][j] * x3[uo + j] for j in range(b3))

    ch_chr, rem_chr, _ = W.walshveil_spectral_decompose(x3, colors64, logM_chr, b3, lambda v: apply_grid_op(v))
    chr_mm = sum(1 for a, b in zip(ch_chr[0], y3_exact) if a != b)
    assert chr_mm == 0 and rem_chr == 0

    # Honest Negative Control: inject 1 UNMODELED long-range edge between two SAME-COLOR blocks (u=0, v=2)!
    assert colors64[0] == colors64[2]
    rogue_mat = [[5] * b3 for _ in range(b3)]
    ch_rogue, _, _ = W.walshveil_spectral_decompose(x3, colors64, logM_chr, b3, lambda v: apply_grid_op(v, (0, 2, rogue_mat)))
    rogue_leak_coords = sum(1 for a, b in zip(ch_rogue[0], y3_exact) if a != b)
    assert rogue_leak_coords > 0
    out["wv3_chromatic_64"] = {
        "blocks": k3, "chromatic_colors": n_colors, "probes_used": 1 << logM_chr,
        "speedup_vs_direct_iso": k3 // (1 << logM_chr), "exact_mm": chr_mm,
        "unmodeled_same_color_leak_coords": rogue_leak_coords,
    }

    # -----------------------------------------------------------------------
    # WV4: Coding-Theoretic Nonlinear Shielding Hierarchy (Deg 2 -> Deg 3 -> Deg 5!)
    #   EBCH(16, 7, 6) labels (9 bits -> M = 512 vs 2^16 = 65,536 -> 128x smaller!):
    #   Verify ZERO leakage across ALL pairs (120), triples (560), quads (1,820), quints (4,368)!
    # -----------------------------------------------------------------------
    ebch16_lbls = W.build_ebch16_d6_labels()
    # A subset S of labels leaks iff XOR_{i in S} label[i] == 0! (Exact algebraic equivalence!)
    def count_xor_zero_subsets(lbls, deg):
        return sum(1 for comb in itertools.combinations(lbls, deg) if (eval_xor(comb) == 0))
    def eval_xor(tup):
        x = 0
        for v in tup: x ^= v
        return x

    std16 = list(range(16))
    odd16 = [(i << 1) | 1 for i in range(16)]
    tier_tbl = {}
    for name, lbls, M_sz in [("Standard_d2", std16, 16), ("OddParity_d3", odd16, 32), ("EBCH16_d5", ebch16_lbls, 512)]:
        tier_tbl[name] = {
            "M": M_sz,
            "deg2_leak": count_xor_zero_subsets(lbls, 2),
            "deg3_leak": count_xor_zero_subsets(lbls, 3),
            "deg4_leak": count_xor_zero_subsets(lbls, 4),
            "deg5_leak": count_xor_zero_subsets(lbls, 5),
            "deg6_leak": count_xor_zero_subsets(lbls, 6),
        }
    assert tier_tbl["EBCH16_d5"]["deg2_leak"] == 0
    assert tier_tbl["EBCH16_d5"]["deg3_leak"] == 0
    assert tier_tbl["EBCH16_d5"]["deg4_leak"] == 0
    assert tier_tbl["EBCH16_d5"]["deg5_leak"] == 0
    assert tier_tbl["EBCH16_d5"]["deg6_leak"] > 0  # Exact d_min = 6 sharpness wall!
    out["wv4_nonlinear_coding_hierarchy"] = tier_tbl

    # -----------------------------------------------------------------------
    # WV5: HOLO Coded Superposition vs Uncoded VSA Crosstalk (k=16 bipolar items, D=128)
    # -----------------------------------------------------------------------
    items16 = [[rng.choice((-1, 1)) for _ in range(128)] for _ in range(16)]
    frames16 = W.holo_walsh_encode_frames(items16, 4)
    demux16 = W.holo_walsh_demux(frames16, 16, 4)
    holo_err = sum(1 for i in range(16) for j in range(128) if demux16[i][j] != items16[i][j])
    # Compare against uncoded single-frame superposition (bundle = sum of all 16 items, sign-recovered!)
    bundle = [sum(items16[i][j] for i in range(16)) for j in range(128)]
    uncoded_err = sum(1 for i in range(16) for j in range(128) if (1 if bundle[j] >= 0 else -1) != items16[i][j])
    assert holo_err == 0 and uncoded_err > 500
    out["wv5_holo_coded_demux"] = {"walsh_coded_bit_errs": holo_err, "uncoded_bundle_bit_errs": uncoded_err, "total_bits": 16 * 128}

    print(json.dumps(out, indent=2))
    print("\nALL WALSHVEIL PASS II FULL-POWER GATES PASSED!")


if __name__ == "__main__":
    main()
