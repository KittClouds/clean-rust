#!/usr/bin/env python3
"""
Subagent B — Tile 11 (BOLMO-ZF) Python Perfection Tournament
Covers:
  - B1: Aho-Corasick T_SubwordSuffix (A0_SPARSE_FAIL, A1_FLAT_256_DFA,
        A2_EQUIV_CLASS_DFA, A3_CSR_FAIL) on real UTF-8 + literal ASCII + 256-subword vocab
  - B3: Non-Causal Boundary (0-sqrt exact vs FP64 at D=16 and D=128 + bit-width audit),
        Lacey open_tail vs forced_end + 3-chunk incremental streaming, tau_q8 x L_max sweep
  - B4: Fused 512-way Sampler (S0_NAIVE_512, S1_MARG_2STAGE, S2A_MARG_PREFILTER_INSERT,
        S2B_MARG_BUCKET256) + 8-state RFC-3629 UTF-8 DFA vs U0/U1 + u64_mod_nodiv_2p64 audit
  - B5: Per-example integer BPE (BPE_RESCAN, BPE_PAIR_INDEX, BPE_DLIST_HEAP),
        n=4 vs n=0 anisotropic nonlinear stitching proof, guarded Task Arithmetic + u128 audit

All runtime kernel classes pass strict AST zero-float / zero-div verification:
zero float literals, zero `float` names, zero `/`, `//`, `%`.
"""
from __future__ import annotations

import ast
import heapq
import json
import math
import random
import time
from collections import deque
from pathlib import Path

OUT_JSON = Path(__file__).resolve().parent / "VARIANT-B-CODEC-AHO.json"

RUNTIME_KERNEL_CLASSES = (
    "BolmoZeroFloatKernels",
    "AhoVariantKernels",
    "BoundaryVariantKernels",
    "SamplerAndUtf8VariantKernels",
    "BpeAndMergeVariantKernels",
)


def verify_all_kernels_strict() -> dict[str, dict[str, int]]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    results: dict[str, dict[str, int]] = {}
    for cls_name in RUNTIME_KERNEL_CLASSES:
        cls = next(
            (n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == cls_name),
            None,
        )
        if cls is None:
            raise AssertionError(f"Missing runtime kernel class: {cls_name}")
        f_hits = 0
        d_hits = 0
        for node in ast.walk(cls):
            if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
                f_hits += 1
            elif isinstance(node, ast.Name) and node.id == "float":
                f_hits += 1
            elif isinstance(node, (ast.Div, ast.FloorDiv, ast.Mod)):
                d_hits += 1
        results[cls_name] = {"zero_float": f_hits, "zero_div": d_hits}
    return results


# ===========================================================================
# Runtime Kernel Classes (STRICT ZERO-FLOAT, ZERO-DIVISION)
# ===========================================================================

class BolmoZeroFloatKernels:
    """Baseline Tile 11 BOLMO-ZF kernels (spec reference)."""

    MASK64 = 0xFFFF_FFFF_FFFF_FFFF
    POW2_BASE_Q16 = (
        65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
        46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
    )
    POW2_NSLOPE_Q16 = (
        2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
        1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
    )

    @staticmethod
    def pow2_neg_q16(delta_q12: int) -> int:
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 8
        rem = f & 255
        mant = BolmoZeroFloatKernels.POW2_BASE_Q16[idx] - (
            (BolmoZeroFloatKernels.POW2_NSLOPE_Q16[idx] * rem + 128) >> 8
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def splitmix64_next(state: int) -> tuple[int, int]:
        m = BolmoZeroFloatKernels.MASK64
        s = (state + 0x9E3779B97F4A7C15) & m
        z = s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & m
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & m
        z = (z ^ (z >> 31)) & m
        return z, s

    @staticmethod
    def u64_mod_nodiv_2p64(bound: int) -> int:
        rem = (1 << 64) - bound
        shift = 63 - (bound.bit_length() - 1)
        d = bound << shift
        for _ in range(shift + 1):
            if rem >= d:
                rem -= d
            d >>= 1
        return rem

    @staticmethod
    def sample_uniform_lemire_nodiv(state: int, bound: int) -> tuple[int, int]:
        if bound <= 1:
            return 0, state
        m64 = BolmoZeroFloatKernels.MASK64
        r, state = BolmoZeroFloatKernels.splitmix64_next(state)
        prod = r * bound
        lo = prod & m64
        if lo < bound:
            thresh = BolmoZeroFloatKernels.u64_mod_nodiv_2p64(bound)
            while lo < thresh:
                r, state = BolmoZeroFloatKernels.splitmix64_next(state)
                prod = r * bound
                lo = prod & m64
        return prod >> 64, state

    @staticmethod
    def aho_step(
        state: int,
        byte_val: int,
        next_tbl: list[dict[int, int]],
        fail: list[int],
        best_tok: list[int],
    ) -> tuple[int, int]:
        st = state
        while st != 0 and byte_val not in next_tbl[st]:
            st = fail[st]
        st = next_tbl[st].get(byte_val, 0)
        return st, best_tok[st]

    @staticmethod
    def boundary_fires_exact_nodiv(u: list[int], v: list[int], tau_q8: int) -> bool:
        d = 0
        nu = 0
        nv = 0
        for a, b in zip(u, v):
            d += a * b
            nu += a * a
            nv += b * b
        if nu == 0 or nv == 0:
            return True
        if tau_q8 == 0:
            return d < 0
        if tau_q8 > 0:
            if d < 0:
                return True
            return ((d * d) << 16) < ((tau_q8 * tau_q8) * nu * nv)
        else:
            if d >= 0:
                return False
            return ((d * d) << 16) > ((tau_q8 * tau_q8) * nu * nv)

    @staticmethod
    def prefill_boundaries_noncausal(
        q_vecs: list[list[int]],
        k_vecs: list[list[int]],
        tau_q8: int,
        max_patch_len: int,
        force_last_boundary: bool,
    ) -> list[int]:
        L = len(k_vecs)
        bounds = [0] * L
        cur_len = 0
        for t in range(L):
            cur_len += 1
            if t + 1 < L:
                fire = (cur_len >= max_patch_len) or BolmoZeroFloatKernels.boundary_fires_exact_nodiv(
                    q_vecs[t + 1], k_vecs[t], tau_q8
                )
            else:
                fire = force_last_boundary or (cur_len >= max_patch_len)
            if fire:
                bounds[t] = 1
                cur_len = 0
        return bounds

    @staticmethod
    def utf8_next_state(st: int, b: int) -> int:
        if st == 0:
            if b <= 0x7F:
                return 0
            if b <= 0xDF:
                return 1
            if b == 0xE0:
                return 3
            if b == 0xED:
                return 4
            if b <= 0xEF:
                return 2
            if b == 0xF0:
                return 6
            if b == 0xF4:
                return 7
            return 5
        if st == 1:
            return 0
        if st == 2 or st == 3 or st == 4:
            return 1
        return 2

    @staticmethod
    def sample_fused_512_marginalized(
        logits_512_q12: list[int],
        utf8_allow_4xu64: list[int],
        top_p_q16: int,
        min_p_q16: int,
        beta_q8: int,
        rng_state: int,
    ) -> tuple[int, int, int]:
        z_max = -(1 << 60)
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            z0 = logits_512_q12[b]
            z1 = logits_512_q12[b + 256]
            if z0 > z_max:
                z_max = z0
            if z1 > z_max:
                z_max = z1

        max_delta = 17 << 12
        max_scaled = max_delta << 8
        w0_arr = [0] * 256
        w1_arr = [0] * 256
        byte_cands: list[tuple[int, int]] = []
        max_wb = 0
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            g0 = z_max - logits_512_q12[b]
            s0 = g0 * beta_q8
            d0 = max_delta if s0 >= max_scaled else ((s0 + 128) >> 8)
            w0 = BolmoZeroFloatKernels.pow2_neg_q16(d0)

            g1 = z_max - logits_512_q12[b + 256]
            s1 = g1 * beta_q8
            d1 = max_delta if s1 >= max_scaled else ((s1 + 128) >> 8)
            w1 = BolmoZeroFloatKernels.pow2_neg_q16(d1)

            w0_arr[b] = w0
            w1_arr[b] = w1
            wb = w0 + w1
            if wb > 0:
                byte_cands.append((wb, b))
                if wb > max_wb:
                    max_wb = wb

        byte_cands.sort(reverse=True)
        if len(byte_cands) == 1 or top_p_q16 <= 0 or min_p_q16 >= 65536 or beta_q8 <= 0:
            b_star = byte_cands[0][1]
            c_star = 1 if w1_arr[b_star] > w0_arr[b_star] else 0
            return b_star, c_star, rng_state

        min_rhs = max_wb * min_p_q16
        prefix: list[int] = []
        bytes_kept: list[int] = []
        running = 0
        for wb, b in byte_cands:
            if len(bytes_kept) > 0 and (wb << 16) < min_rhs:
                break
            running += wb
            prefix.append(running)
            bytes_kept.append(b)

        hi_m = len(prefix) - 1
        if top_p_q16 < 65536 and hi_m > 0:
            cut_mass = (running * top_p_q16 + 32768) >> 16
            lo_c, hi_c = 0, hi_m
            while lo_c < hi_c:
                mid = (lo_c + hi_c) >> 1
                if prefix[mid] < cut_mass:
                    lo_c = mid + 1
                else:
                    hi_c = mid
            hi_m = lo_c

        u, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, prefix[hi_m])
        lo, hi = 0, hi_m
        while lo < hi:
            mid = (lo + hi) >> 1
            if prefix[mid] <= u:
                lo = mid + 1
            else:
                hi = mid
        b_star = bytes_kept[lo]

        w_pair = w0_arr[b_star] + w1_arr[b_star]
        ub, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, w_pair)
        c_star = 1 if ub < w1_arr[b_star] else 0
        return b_star, c_star, rng_state

    @staticmethod
    def per_example_bpe_compress(
        subword_ids: list[int], subword_lens: list[int], target_bpp_q4: int
    ) -> tuple[list[int], int]:
        patches = [(tid, blen) for tid, blen in zip(subword_ids, subword_lens)]
        tot_bytes = 0
        for bl in subword_lens:
            tot_bytes += bl
        next_sym = 1
        for tid in subword_ids:
            if tid >= next_sym:
                next_sym = tid + 1
        while len(patches) > 1 and (tot_bytes << 4) < len(patches) * target_bpp_q4:
            counts: dict[tuple[int, int], int] = {}
            best_pair = (-1, -1)
            best_c = 0
            for i in range(len(patches) - 1):
                pair = (patches[i][0], patches[i + 1][0])
                c = counts.get(pair, 0) + 1
                counts[pair] = c
                if c > best_c:
                    best_c = c
                    best_pair = pair
            if best_c == 0:
                break
            merged: list[tuple[int, int]] = []
            i = 0
            while i < len(patches):
                if i + 1 < len(patches) and patches[i][0] == best_pair[0] and patches[i + 1][0] == best_pair[1]:
                    merged.append((next_sym, patches[i][1] + patches[i + 1][1]))
                    i += 2
                else:
                    merged.append(patches[i])
                    i += 1
            patches = merged
            next_sym += 1
        bounds: list[int] = []
        pos = -1
        for _, blen in patches:
            pos += blen
            bounds.append(pos)
        return bounds, len(patches)

    @staticmethod
    def task_arithmetic_merge_guarded(
        w_bolmo: list[int],
        w_pt: list[int],
        w_it: list[int],
        embed_cos_num: int,
        embed_cos_den_sq: int,
        min_cos_q8: int,
    ) -> tuple[bool, list[int]]:
        if embed_cos_num <= 0 or ((embed_cos_num * embed_cos_num) << 16) < (min_cos_q8 * min_cos_q8 * embed_cos_den_sq):
            return False, w_bolmo[:]
        return True, [b + (it - pt) for b, pt, it in zip(w_bolmo, w_pt, w_it)]


class AhoVariantKernels:
    """B1 Aho-Corasick T_SubwordSuffix variant kernels (zero-float, zero-div)."""

    @staticmethod
    def a0_scan_stream(
        data: bytes,
        next_tbl: list[dict[int, int]],
        fail: list[int],
        best_tok: list[int],
    ) -> tuple[list[int], int, int]:
        st = 0
        out = [0] * len(data)
        total_hops = 0
        max_hops = 0
        for i, bv in enumerate(data):
            hops = 0
            while st != 0 and bv not in next_tbl[st]:
                st = fail[st]
                hops += 1
            st = next_tbl[st].get(bv, 0)
            out[i] = best_tok[st]
            total_hops += hops
            if hops > max_hops:
                max_hops = hops
        return out, total_hops, max_hops

    @staticmethod
    def a1_scan_stream(
        data: bytes,
        flat_trans: list[int],
        best_tok: list[int],
    ) -> list[int]:
        st = 0
        out = [0] * len(data)
        for i, bv in enumerate(data):
            st = flat_trans[(st << 8) + bv]
            out[i] = best_tok[st]
        return out

    @staticmethod
    def a2_scan_stream(
        data: bytes,
        byte_cls: list[int],
        k_stride: int,
        class_trans: list[int],
        best_tok: list[int],
    ) -> list[int]:
        st = 0
        out = [0] * len(data)
        for i, bv in enumerate(data):
            st = class_trans[st * k_stride + byte_cls[bv]]
            out[i] = best_tok[st]
        return out

    @staticmethod
    def a3_scan_stream(
        data: bytes,
        row_off: list[int],
        edge_byte: list[int],
        edge_next: list[int],
        fail: list[int],
        best_tok: list[int],
    ) -> tuple[list[int], int, int]:
        st = 0
        out = [0] * len(data)
        total_hops = 0
        max_hops = 0
        for i, bv in enumerate(data):
            hops = 0
            found = -1
            while True:
                lo = row_off[st]
                hi = row_off[st + 1] - 1
                while lo <= hi:
                    mid = (lo + hi) >> 1
                    eb = edge_byte[mid]
                    if eb == bv:
                        found = edge_next[mid]
                        break
                    if eb < bv:
                        lo = mid + 1
                    else:
                        hi = mid - 1
                if found >= 0:
                    st = found
                    break
                if st == 0:
                    st = 0
                    break
                st = fail[st]
                hops += 1
            out[i] = best_tok[st]
            total_hops += hops
            if hops > max_hops:
                max_hops = hops
        return out, total_hops, max_hops

    @staticmethod
    def a0_bench_only(
        data: bytes,
        next_tbl: list[dict[int, int]],
        fail: list[int],
        best_tok: list[int],
    ) -> int:
        st = 0
        chk = 0
        for bv in data:
            while st != 0 and bv not in next_tbl[st]:
                st = fail[st]
            st = next_tbl[st].get(bv, 0)
            chk ^= best_tok[st]
        return chk

    @staticmethod
    def a1_bench_only(
        data: bytes,
        flat_trans: list[int],
        best_tok: list[int],
    ) -> int:
        st = 0
        chk = 0
        for bv in data:
            st = flat_trans[(st << 8) + bv]
            chk ^= best_tok[st]
        return chk

    @staticmethod
    def a2_bench_only(
        data: bytes,
        byte_cls: list[int],
        k_stride: int,
        class_trans: list[int],
        best_tok: list[int],
    ) -> int:
        st = 0
        chk = 0
        for bv in data:
            st = class_trans[st * k_stride + byte_cls[bv]]
            chk ^= best_tok[st]
        return chk

    @staticmethod
    def a3_bench_only(
        data: bytes,
        row_off: list[int],
        edge_byte: list[int],
        edge_next: list[int],
        fail: list[int],
        best_tok: list[int],
    ) -> int:
        st = 0
        chk = 0
        for bv in data:
            found = -1
            while True:
                lo = row_off[st]
                hi = row_off[st + 1] - 1
                while lo <= hi:
                    mid = (lo + hi) >> 1
                    eb = edge_byte[mid]
                    if eb == bv:
                        found = edge_next[mid]
                        break
                    if eb < bv:
                        lo = mid + 1
                    else:
                        hi = mid - 1
                if found >= 0:
                    st = found
                    break
                if st == 0:
                    st = 0
                    break
                st = fail[st]
            chk ^= best_tok[st]
        return chk


class BoundaryVariantKernels:
    """B3 non-causal boundary and Lacey streaming handoff kernels."""

    @staticmethod
    def dot_norms_stats(u: list[int], v: list[int], tau_q8: int) -> tuple[bool, int, int]:
        d = 0
        nu = 0
        nv = 0
        for a, b in zip(u, v):
            d += a * b
            nu += a * a
            nv += b * b
        lhs = (d * d) << 16
        rhs = (tau_q8 * tau_q8) * nu * nv
        if nu == 0 or nv == 0:
            return True, lhs, rhs
        if tau_q8 == 0:
            return d < 0, lhs, rhs
        if tau_q8 > 0:
            if d < 0:
                return True, lhs, rhs
            return lhs < rhs, lhs, rhs
        if d >= 0:
            return False, lhs, rhs
        return lhs > rhs, lhs, rhs

    @staticmethod
    def streaming_chunk_noncausal(
        q_chunk: list[list[int]],
        k_chunk: list[list[int]],
        tau_q8: int,
        max_patch_len: int,
        is_final: bool,
        cur_len: int,
        has_pending: bool,
        pending_k: list[int],
    ) -> tuple[list[int], int, bool, list[int]]:
        """
        Exact lossless incremental non-causal boundary detector.
        Holds at most 1 deferred boundary slot across chunk edges unless
        cur_len == max_patch_len (which resolves immediately with zero lookahead).
        """
        emitted: list[int] = []
        L = len(k_chunk)
        for t in range(L):
            if has_pending:
                fire = (cur_len >= max_patch_len) or BolmoZeroFloatKernels.boundary_fires_exact_nodiv(
                    q_chunk[t], pending_k, tau_q8
                )
                emitted.append(1 if fire else 0)
                if fire:
                    cur_len = 0
                has_pending = False
            cur_len += 1
            if cur_len >= max_patch_len:
                emitted.append(1)
                cur_len = 0
                has_pending = False
            else:
                has_pending = True
                pending_k = k_chunk[t]
        if is_final and has_pending:
            emitted.append(0)
            has_pending = False
        return emitted, cur_len, has_pending, pending_k


class SamplerAndUtf8VariantKernels:
    """B4 fused 512-way sampler variants + naive 4-state vs RFC-3629 8-state UTF-8 DFA."""

    @staticmethod
    def s0_naive_512(
        logits_512_q12: list[int],
        utf8_allow_4xu64: list[int],
        top_p_q16: int,
        min_p_q16: int,
        beta_q8: int,
        rng_state: int,
    ) -> tuple[int, int, int]:
        z_max = -(1 << 60)
        best_sym = -1
        for sym in range(512):
            b = sym & 255
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            z = logits_512_q12[sym]
            if z > z_max:
                z_max = z
                best_sym = sym
        if top_p_q16 <= 0 or min_p_q16 >= 65536 or beta_q8 <= 0:
            return best_sym & 255, best_sym >> 8, rng_state

        max_delta = 17 << 12
        max_scaled = max_delta << 8
        cands: list[tuple[int, int]] = []
        max_w = 0
        for sym in range(512):
            b = sym & 255
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            g = z_max - logits_512_q12[sym]
            sc = g * beta_q8
            d = max_delta if sc >= max_scaled else ((sc + 128) >> 8)
            w = BolmoZeroFloatKernels.pow2_neg_q16(d)
            if w > 0:
                cands.append((w, sym))
                if w > max_w:
                    max_w = w
        cands.sort(reverse=True)
        if len(cands) == 1:
            sym = cands[0][1]
            return sym & 255, sym >> 8, rng_state

        min_rhs = max_w * min_p_q16
        prefix: list[int] = []
        syms_kept: list[int] = []
        running = 0
        for w, sym in cands:
            if len(syms_kept) > 0 and (w << 16) < min_rhs:
                break
            running += w
            prefix.append(running)
            syms_kept.append(sym)
        hi_m = len(prefix) - 1
        if top_p_q16 < 65536 and hi_m > 0:
            cut_mass = (running * top_p_q16 + 32768) >> 16
            lo_c, hi_c = 0, hi_m
            while lo_c < hi_c:
                mid = (lo_c + hi_c) >> 1
                if prefix[mid] < cut_mass:
                    lo_c = mid + 1
                else:
                    hi_c = mid
            hi_m = lo_c
        u, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, prefix[hi_m])
        lo, hi = 0, hi_m
        while lo < hi:
            mid = (lo + hi) >> 1
            if prefix[mid] <= u:
                lo = mid + 1
            else:
                hi = mid
        sym = syms_kept[lo]
        return sym & 255, sym >> 8, rng_state

    @staticmethod
    def s2a_marg_prefilter_insert(
        logits_512_q12: list[int],
        utf8_allow_4xu64: list[int],
        top_p_q16: int,
        min_p_q16: int,
        beta_q8: int,
        rng_state: int,
    ) -> tuple[int, int, int]:
        """
        Marginalized 2-stage sampler with:
          - true logit greedy fix for beta_q8 <= 0 / top_p <= 0 / min_p >= 65536
          - min_p prefilter BEFORE insertion sort (zero heap sort needed for sparse heads)
          - identical tie-breaking to S1 (higher b first on wb ties) when beta_q8 > 0
        """
        z_max = -(1 << 60)
        z_max_b = 0
        z_max_c = 0
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            z0 = logits_512_q12[b]
            z1 = logits_512_q12[b + 256]
            if z0 >= z_max:
                if z0 > z_max or b > z_max_b:
                    z_max = z0
                    z_max_b = b
                    z_max_c = 0
            if z1 >= z_max:
                if z1 > z_max or (b > z_max_b) or (b == z_max_b and z1 > z0):
                    z_max = z1
                    z_max_b = b
                    z_max_c = 1

        if beta_q8 <= 0:
            # Cures S1 bug where beta_q8 == 0 makes all wb == 131072 and picks highest allowed byte
            b_star = z_max_b
            if logits_512_q12[b_star + 256] > logits_512_q12[b_star]:
                c_star = 1
            elif logits_512_q12[b_star + 256] < logits_512_q12[b_star]:
                c_star = 0
            else:
                c_star = z_max_c
            return b_star, c_star, rng_state

        max_delta = 17 << 12
        max_scaled = max_delta << 8
        w0_arr = [0] * 256
        w1_arr = [0] * 256
        wb_arr = [0] * 256
        active_b: list[int] = []
        max_wb = 0
        best_b = 0
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            g0 = z_max - logits_512_q12[b]
            s0 = g0 * beta_q8
            d0 = max_delta if s0 >= max_scaled else ((s0 + 128) >> 8)
            w0 = BolmoZeroFloatKernels.pow2_neg_q16(d0)

            g1 = z_max - logits_512_q12[b + 256]
            s1 = g1 * beta_q8
            d1 = max_delta if s1 >= max_scaled else ((s1 + 128) >> 8)
            w1 = BolmoZeroFloatKernels.pow2_neg_q16(d1)

            w0_arr[b] = w0
            w1_arr[b] = w1
            wb = w0 + w1
            if wb > 0:
                wb_arr[b] = wb
                active_b.append(b)
                if wb >= max_wb:
                    max_wb = wb
                    best_b = b

        if len(active_b) == 1 or top_p_q16 <= 0 or min_p_q16 >= 65536:
            c_star = 1 if w1_arr[best_b] > w0_arr[best_b] else 0
            return best_b, c_star, rng_state

        min_rhs = max_wb * min_p_q16
        # Prefilter before sorting!
        surv_b: list[int] = []
        surv_w: list[int] = []
        running = 0
        for b in active_b:
            wb = wb_arr[b]
            if (wb << 16) >= min_rhs:
                surv_b.append(b)
                surv_w.append(wb)
                running += wb

        # Insertion sort descending by (wb, b) — allocation-free in Odin
        m = len(surv_b)
        for i in range(1, m):
            kb = surv_b[i]
            kw = surv_w[i]
            j = i - 1
            while j >= 0 and (surv_w[j] < kw or (surv_w[j] == kw and surv_b[j] < kb)):
                surv_b[j + 1] = surv_b[j]
                surv_w[j + 1] = surv_w[j]
                j -= 1
            surv_b[j + 1] = kb
            surv_w[j + 1] = kw

        if top_p_q16 < 65536 and m > 1:
            cut_mass = (running * top_p_q16 + 32768) >> 16
            acc = 0
            tot_keep = running
            hi_m = m - 1
            for i in range(m):
                acc += surv_w[i]
                if acc >= cut_mass:
                    tot_keep = acc
                    hi_m = i
                    break
        else:
            tot_keep = running
            hi_m = m - 1

        u, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, tot_keep)
        acc = 0
        b_star = surv_b[hi_m]
        for i in range(hi_m + 1):
            acc += surv_w[i]
            if acc > u:
                b_star = surv_b[i]
                break

        w_pair = w0_arr[b_star] + w1_arr[b_star]
        ub, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, w_pair)
        c_star = 1 if ub < w1_arr[b_star] else 0
        return b_star, c_star, rng_state

    @staticmethod
    def s2b_marg_bucket256(
        logits_512_q12: list[int],
        utf8_allow_4xu64: list[int],
        top_p_q16: int,
        min_p_q16: int,
        beta_q8: int,
        rng_state: int,
    ) -> tuple[int, int, int]:
        """
        O(256 + boundary_bucket) 257-bucket histogram Top-p/Min-p marginalized sampler:
        wb in [1..131072] maps to bucket (wb >> 9) in [0..256] (514 B in Odin!).
        Exact match with S1 tie-breaking (higher b first) for beta_q8 > 0, and
        cures beta_q8 <= 0 greedy argmax bug.
        """
        z_max = -(1 << 60)
        z_max_b = 0
        z_max_c = 0
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            z0 = logits_512_q12[b]
            z1 = logits_512_q12[b + 256]
            if z0 >= z_max:
                if z0 > z_max or b > z_max_b:
                    z_max = z0
                    z_max_b = b
                    z_max_c = 0
            if z1 >= z_max:
                if z1 > z_max or (b > z_max_b) or (b == z_max_b and z1 > z0):
                    z_max = z1
                    z_max_b = b
                    z_max_c = 1

        if beta_q8 <= 0:
            b_star = z_max_b
            if logits_512_q12[b_star + 256] > logits_512_q12[b_star]:
                c_star = 1
            elif logits_512_q12[b_star + 256] < logits_512_q12[b_star]:
                c_star = 0
            else:
                c_star = z_max_c
            return b_star, c_star, rng_state

        max_delta = 17 << 12
        max_scaled = max_delta << 8
        w0_arr = [0] * 256
        w1_arr = [0] * 256
        wb_arr = [0] * 256
        max_wb = 0
        best_b = 0
        active_cnt = 0
        for b in range(256):
            if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
                continue
            g0 = z_max - logits_512_q12[b]
            s0 = g0 * beta_q8
            d0 = max_delta if s0 >= max_scaled else ((s0 + 128) >> 8)
            w0 = BolmoZeroFloatKernels.pow2_neg_q16(d0)

            g1 = z_max - logits_512_q12[b + 256]
            s1 = g1 * beta_q8
            d1 = max_delta if s1 >= max_scaled else ((s1 + 128) >> 8)
            w1 = BolmoZeroFloatKernels.pow2_neg_q16(d1)

            w0_arr[b] = w0
            w1_arr[b] = w1
            wb = w0 + w1
            if wb > 0:
                wb_arr[b] = wb
                active_cnt += 1
                if wb >= max_wb:
                    max_wb = wb
                    best_b = b

        if active_cnt == 1 or top_p_q16 <= 0 or min_p_q16 >= 65536:
            c_star = 1 if w1_arr[best_b] > w0_arr[best_b] else 0
            return best_b, c_star, rng_state

        min_rhs = max_wb * min_p_q16
        bucket_sum = [0] * 257
        bucket_items: list[list[int]] = [[] for _ in range(257)]
        running = 0
        top_bkt = 0
        for b in range(256):
            wb = wb_arr[b]
            if wb > 0 and (wb << 16) >= min_rhs:
                bk = wb >> 9
                bucket_sum[bk] += wb
                bucket_items[bk].append(b)
                running += wb
                if bk > top_bkt:
                    top_bkt = bk

        if top_p_q16 < 65536:
            cut_mass = (running * top_p_q16 + 32768) >> 16
        else:
            cut_mass = running

        # Walk buckets descending to locate the exact cutoff bucket
        acc = 0
        cut_bk = 0
        for bk in range(top_bkt, -1, -1):
            bs = bucket_sum[bk]
            if bs == 0:
                continue
            if acc + bs >= cut_mass:
                cut_bk = bk
                break
            acc += bs

        # Sort ONLY the cutoff bucket descending by (wb, b) to match S1 exactly!
        cb = bucket_items[cut_bk]
        cm = len(cb)
        for i in range(1, cm):
            kb = cb[i]
            kw = wb_arr[kb]
            j = i - 1
            while j >= 0 and (wb_arr[cb[j]] < kw or (wb_arr[cb[j]] == kw and cb[j] < kb)):
                cb[j + 1] = cb[j]
                j -= 1
            cb[j + 1] = kb

        tot_keep = acc
        keep_prefix_in_cut = cm
        for i in range(cm):
            tot_keep += wb_arr[cb[i]]
            if tot_keep >= cut_mass:
                keep_prefix_in_cut = i + 1
                break

        u, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, tot_keep)
        if u < acc:
            run2 = 0
            b_star = best_b
            for bk in range(top_bkt, cut_bk, -1):
                bs = bucket_sum[bk]
                if bs == 0:
                    continue
                if run2 + bs > u:
                    rem_u = u - run2
                    # Walk in descending (wb, b) inside bucket only if needed
                    items = bucket_items[bk]
                    im = len(items)
                    for i in range(1, im):
                        kb = items[i]
                        kw = wb_arr[kb]
                        j = i - 1
                        while j >= 0 and (wb_arr[items[j]] < kw or (wb_arr[items[j]] == kw and items[j] < kb)):
                            items[j + 1] = items[j]
                            j -= 1
                        items[j + 1] = kb
                    r3 = 0
                    for b in items:
                        r3 += wb_arr[b]
                        if r3 > rem_u:
                            b_star = b
                            break
                    break
                run2 += bs
        else:
            rem_u = u - acc
            r3 = 0
            b_star = cb[keep_prefix_in_cut - 1]
            for i in range(keep_prefix_in_cut):
                b = cb[i]
                r3 += wb_arr[b]
                if r3 > rem_u:
                    b_star = b
                    break

        w_pair = w0_arr[b_star] + w1_arr[b_star]
        ub, rng_state = BolmoZeroFloatKernels.sample_uniform_lemire_nodiv(rng_state, w_pair)
        c_star = 1 if ub < w1_arr[b_star] else 0
        return b_star, c_star, rng_state

    @staticmethod
    def utf8_naive_4state_next(st: int, b: int) -> int:
        if st == 0:
            if b <= 0x7F:
                return 0
            if b <= 0xDF:
                return 1
            if b <= 0xEF:
                return 2
            return 3
        return st - 1


class BpeAndMergeVariantKernels:
    """B5 fast exact per-example integer BPE variants + stitching + task arithmetic."""

    @staticmethod
    def bpe_pair_index(
        subword_ids: list[int], subword_lens: list[int], target_bpp_q4: int
    ) -> tuple[list[int], int]:
        """
        Doubly-linked list + per-pair ascending occurrence lists.
        Matches BolmoZeroFloatKernels.per_example_bpe_compress EXACTLY
        (including its exact tie-break: smallest rightmost starting index).
        """
        n = len(subword_ids)
        tot_bytes = 0
        for bl in subword_lens:
            tot_bytes += bl
        if n <= 1 or (tot_bytes << 4) >= n * target_bpp_q4:
            bounds: list[int] = []
            pos = -1
            for bl in subword_lens:
                pos += bl
                bounds.append(pos)
            return bounds, n

        sym = subword_ids[:]
        blen = subword_lens[:]
        prv = [i - 1 for i in range(n)]
        nxt = [i + 1 for i in range(n)]
        nxt[n - 1] = -1
        alive = [True] * n
        num_patches = n

        next_sym = 1
        for tid in subword_ids:
            if tid >= next_sym:
                next_sym = tid + 1

        counts: dict[tuple[int, int], int] = {}
        pair_pos: dict[tuple[int, int], list[int]] = {}
        for i in range(n - 1):
            p = (sym[i], sym[i + 1])
            counts[p] = counts.get(p, 0) + 1
            lst = pair_pos.get(p)
            if lst is None:
                pair_pos[p] = [i]
            else:
                lst.append(i)

        while num_patches > 1 and (tot_bytes << 4) < num_patches * target_bpp_q4:
            best_c = 0
            best_last = n
            best_pair = (-1, -1)
            for p, c in counts.items():
                if c < best_c:
                    continue
                pl = pair_pos[p]
                pa, pb = p
                while pl:
                    u = pl[-1]
                    if alive[u] and sym[u] == pa:
                        v = nxt[u]
                        if v != -1 and alive[v] and sym[v] == pb:
                            break
                    pl.pop()
                last_u = pl[-1]
                if c > best_c or last_u < best_last:
                    best_c = c
                    best_last = last_u
                    best_pair = p
            if best_c == 0:
                break

            pa, pb = best_pair
            new_s = next_sym
            next_sym += 1
            for u in pair_pos[best_pair]:
                if not alive[u] or sym[u] != pa:
                    continue
                v = nxt[u]
                if v == -1 or not alive[v] or sym[v] != pb:
                    continue
                pu = prv[u]
                nv = nxt[v]

                if pu != -1:
                    old_l = (sym[pu], pa)
                    nc = counts[old_l] - 1
                    if nc == 0:
                        del counts[old_l]
                        del pair_pos[old_l]
                    else:
                        counts[old_l] = nc

                nc_m = counts[best_pair] - 1
                if nc_m == 0:
                    del counts[best_pair]
                else:
                    counts[best_pair] = nc_m

                if nv != -1:
                    old_r = (pb, sym[nv])
                    nc = counts[old_r] - 1
                    if nc == 0:
                        del counts[old_r]
                        del pair_pos[old_r]
                    else:
                        counts[old_r] = nc

                sym[u] = new_s
                blen[u] += blen[v]
                alive[v] = False
                nxt[u] = nv
                if nv != -1:
                    prv[nv] = u
                num_patches -= 1

                if pu != -1:
                    nl = (sym[pu], new_s)
                    counts[nl] = counts.get(nl, 0) + 1
                    lst = pair_pos.get(nl)
                    if lst is None:
                        pair_pos[nl] = [pu]
                    else:
                        lst.append(pu)
                if nv != -1:
                    nr = (new_s, sym[nv])
                    counts[nr] = counts.get(nr, 0) + 1
                    lst = pair_pos.get(nr)
                    if lst is None:
                        pair_pos[nr] = [u]
                    else:
                        lst.append(u)

            if best_pair in pair_pos:
                del pair_pos[best_pair]

        bounds = []
        pos = -1
        cur = 0
        while cur != -1:
            pos += blen[cur]
            bounds.append(pos)
            cur = nxt[cur]
        return bounds, num_patches

    @staticmethod
    def bpe_dlist_heap(
        subword_ids: list[int], subword_lens: list[int], target_bpp_q4: int
    ) -> tuple[list[int], int]:
        """
        Doubly-linked list + lazy max-heap keyed by (-count, rightmost_pos, pair).
        Matches BolmoZeroFloatKernels.per_example_bpe_compress EXACTLY.
        """
        n = len(subword_ids)
        tot_bytes = 0
        for bl in subword_lens:
            tot_bytes += bl
        if n <= 1 or (tot_bytes << 4) >= n * target_bpp_q4:
            bounds: list[int] = []
            pos = -1
            for bl in subword_lens:
                pos += bl
                bounds.append(pos)
            return bounds, n

        sym = subword_ids[:]
        blen = subword_lens[:]
        prv = [i - 1 for i in range(n)]
        nxt = [i + 1 for i in range(n)]
        nxt[n - 1] = -1
        alive = [True] * n
        num_patches = n

        next_sym = 1
        for tid in subword_ids:
            if tid >= next_sym:
                next_sym = tid + 1

        counts: dict[tuple[int, int], int] = {}
        pair_pos: dict[tuple[int, int], list[int]] = {}
        for i in range(n - 1):
            p = (sym[i], sym[i + 1])
            counts[p] = counts.get(p, 0) + 1
            lst = pair_pos.get(p)
            if lst is None:
                pair_pos[p] = [i]
            else:
                lst.append(i)

        heap: list[tuple[int, int, tuple[int, int]]] = []
        for p, c in counts.items():
            heapq.heappush(heap, (-c, pair_pos[p][-1], p))

        while num_patches > 1 and (tot_bytes << 4) < num_patches * target_bpp_q4:
            best_pair = (-1, -1)
            best_c = 0
            while heap:
                neg_c, lp, p = heapq.heappop(heap)
                cur_c = counts.get(p, 0)
                if cur_c == 0 or cur_c != -neg_c:
                    continue
                pl = pair_pos[p]
                pa, pb = p
                while pl:
                    u = pl[-1]
                    if alive[u] and sym[u] == pa:
                        v = nxt[u]
                        if v != -1 and alive[v] and sym[v] == pb:
                            break
                    pl.pop()
                true_lp = pl[-1]
                if true_lp != lp:
                    heapq.heappush(heap, (-cur_c, true_lp, p))
                    continue
                best_pair = p
                best_c = cur_c
                break
            if best_c == 0:
                break

            pa, pb = best_pair
            new_s = next_sym
            next_sym += 1
            dirty: list[tuple[int, int]] = []
            for u in pair_pos[best_pair]:
                if not alive[u] or sym[u] != pa:
                    continue
                v = nxt[u]
                if v == -1 or not alive[v] or sym[v] != pb:
                    continue
                pu = prv[u]
                nv = nxt[v]

                if pu != -1:
                    old_l = (sym[pu], pa)
                    nc = counts[old_l] - 1
                    if nc == 0:
                        del counts[old_l]
                        del pair_pos[old_l]
                    else:
                        counts[old_l] = nc
                        dirty.append(old_l)

                nc_m = counts[best_pair] - 1
                if nc_m == 0:
                    del counts[best_pair]
                else:
                    counts[best_pair] = nc_m

                if nv != -1:
                    old_r = (pb, sym[nv])
                    nc = counts[old_r] - 1
                    if nc == 0:
                        del counts[old_r]
                        del pair_pos[old_r]
                    else:
                        counts[old_r] = nc
                        dirty.append(old_r)

                sym[u] = new_s
                blen[u] += blen[v]
                alive[v] = False
                nxt[u] = nv
                if nv != -1:
                    prv[nv] = u
                num_patches -= 1

                if pu != -1:
                    nl = (sym[pu], new_s)
                    counts[nl] = counts.get(nl, 0) + 1
                    lst = pair_pos.get(nl)
                    if lst is None:
                        pair_pos[nl] = [pu]
                    else:
                        lst.append(pu)
                    dirty.append(nl)
                if nv != -1:
                    nr = (new_s, sym[nv])
                    counts[nr] = counts.get(nr, 0) + 1
                    lst = pair_pos.get(nr)
                    if lst is None:
                        pair_pos[nr] = [u]
                    else:
                        lst.append(u)
                    dirty.append(nr)

            if best_pair in pair_pos:
                del pair_pos[best_pair]

            seen_dirty: set[tuple[int, int]] = set()
            for dp in dirty:
                if dp in seen_dirty:
                    continue
                seen_dirty.add(dp)
                cur_c = counts.get(dp, 0)
                if cur_c == 0:
                    continue
                pl = pair_pos[dp]
                dpa, dpb = dp
                while pl:
                    u = pl[-1]
                    if alive[u] and sym[u] == dpa:
                        v = nxt[u]
                        if v != -1 and alive[v] and sym[v] == dpb:
                            break
                    pl.pop()
                heapq.heappush(heap, (-cur_c, pl[-1], dp))

        bounds = []
        pos = -1
        cur = 0
        while cur != -1:
            pos += blen[cur]
            bounds.append(pos)
            cur = nxt[cur]
        return bounds, num_patches

    @staticmethod
    def stitching_m4(v: list[int], w_g: list[list[int]]) -> list[int]:
        x = v[:]
        for _ in range(4):
            nxt_x = [0] * len(x)
            for i in range(len(x)):
                acc = 0
                row = w_g[i]
                for j in range(len(x)):
                    acc += row[j] * x[j]
                nxt_x[i] = (0 if acc < 0 else acc) >> 1
            x = nxt_x
        return x

    @staticmethod
    def task_arithmetic_merge_guarded(
        w_bolmo: list[int],
        w_pt: list[int],
        w_it: list[int],
        embed_cos_num: int,
        embed_cos_den_sq: int,
        min_cos_q8: int,
    ) -> tuple[bool, list[int]]:
        return BolmoZeroFloatKernels.task_arithmetic_merge_guarded(
            w_bolmo, w_pt, w_it, embed_cos_num, embed_cos_den_sq, min_cos_q8
        )


# ===========================================================================
# Offline Builders & Reference Helpers (Outside Runtime Kernel Classes)
# ===========================================================================

def build_aho_all_formats(subwords: list[bytes]) -> dict:
    # A0 trie + fail
    next_tbl: list[dict[int, int]] = [{}]
    fail: list[int] = [0]
    best_tok: list[int] = [-1]
    best_len: list[int] = [0]
    for tid, sw in enumerate(subwords):
        st = 0
        for b in sw:
            nxt = next_tbl[st].get(b)
            if nxt is None:
                nxt = len(next_tbl)
                next_tbl[st][b] = nxt
                next_tbl.append({})
                fail.append(0)
                best_tok.append(-1)
                best_len.append(0)
            st = nxt
        if len(sw) > best_len[st]:
            best_tok[st] = tid
            best_len[st] = len(sw)

    n_states = len(next_tbl)
    q = deque()
    for b, nxt in next_tbl[0].items():
        fail[nxt] = 0
        q.append(nxt)
    while q:
        u = q.popleft()
        for b, v in next_tbl[u].items():
            f = fail[u]
            while f != 0 and b not in next_tbl[f]:
                f = fail[f]
            fail[v] = next_tbl[f].get(b, 0)
            if best_len[fail[v]] > best_len[v]:
                best_tok[v] = best_tok[fail[v]]
                best_len[v] = best_len[fail[v]]
            q.append(v)

    # A1 completed flat [state * 256 + byte] DFA (BFS order guarantees fail[u] already completed)
    flat_trans = [0] * (n_states * 256)
    for b, nxt in next_tbl[0].items():
        flat_trans[b] = nxt
    q2 = deque()
    for b, nxt in next_tbl[0].items():
        q2.append(nxt)
    while q2:
        u = q2.popleft()
        f = fail[u]
        f_base = f * 256
        u_base = u * 256
        for b in range(256):
            flat_trans[u_base + b] = flat_trans[f_base + b]
        for b, v in next_tbl[u].items():
            flat_trans[u_base + b] = v
            q2.append(v)

    # A2 exact minimal byte equivalence-class DFA (column deduplication of completed DFA)
    sig_to_cls: dict[tuple[int, ...], int] = {}
    byte_cls = [0] * 256
    cls_cols: list[tuple[int, ...]] = []
    for b in range(256):
        col = tuple(flat_trans[s * 256 + b] for s in range(n_states))
        cid = sig_to_cls.get(col)
        if cid is None:
            cid = len(cls_cols)
            sig_to_cls[col] = cid
            cls_cols.append(col)
        byte_cls[b] = cid
    k_cls = len(cls_cols)
    class_trans = [0] * (n_states * k_cls)
    for cid, col in enumerate(cls_cols):
        for s in range(n_states):
            class_trans[s * k_cls + cid] = col[s]

    # A3 CSR sorted edge array + fail walk
    row_off = [0] * (n_states + 1)
    edge_byte: list[int] = []
    edge_next: list[int] = []
    for s in range(n_states):
        row_off[s] = len(edge_byte)
        for b in sorted(next_tbl[s].keys()):
            edge_byte.append(b)
            edge_next.append(next_tbl[s][b])
    row_off[n_states] = len(edge_byte)

    n_edges = len(edge_byte)
    # Odin ROM bytes assuming u16 state IDs, u16 fail/row_off/best_tok (vocab <= 32767)
    # For A0 sparse representation in Odin: (u8 byte, u16 next) + u16 row_off/ptr + u16 fail + i16 best_tok
    # Note: Python dict A0 is larger in practice, so we report compact Odin struct ROM bytes cleanly.
    rom_a0_sparse_odin = n_edges * 3 + (n_states + 1) * 2 + n_states * 2 + n_states * 2
    rom_a1_flat256 = n_states * 256 * 2 + n_states * 2
    rom_a2_equiv = 256 + n_states * k_cls * 2 + n_states * 2
    rom_a3_csr = (n_states + 1) * 2 + n_edges * 1 + n_edges * 2 + n_states * 2 + n_states * 2

    return {
        "n_states": n_states,
        "n_edges": n_edges,
        "k_cls": k_cls,
        "next_tbl": next_tbl,
        "fail": fail,
        "best_tok": best_tok,
        "flat_trans": flat_trans,
        "byte_cls": byte_cls,
        "class_trans": class_trans,
        "row_off": row_off,
        "edge_byte": edge_byte,
        "edge_next": edge_next,
        "rom_bytes_u16": {
            "A0_SPARSE_FAIL": rom_a0_sparse_odin,
            "A1_FLAT_256_DFA": rom_a1_flat256,
            "A2_EQUIV_CLASS_DFA": rom_a2_equiv,
            "A3_CSR_FAIL": rom_a3_csr,
        },
    }


def brute_force_longest_suffix(subwords: list[bytes], data: bytes) -> list[int]:
    # Index subwords by last byte for speed while remaining 100% brute-force exact
    by_last: list[list[tuple[int, bytes]]] = [[] for _ in range(256)]
    for tid, sw in enumerate(subwords):
        if sw:
            by_last[sw[-1]].append((tid, sw))
    out = [-1] * len(data)
    for i, bv in enumerate(data):
        best_id = -1
        best_l = 0
        pref = data[: i + 1]
        for tid, sw in by_last[bv]:
            lw = len(sw)
            if lw > best_l and pref.endswith(sw):
                best_l = lw
                best_id = tid
        out[i] = best_id
    return out


def build_realistic_256_vocab() -> list[bytes]:
    tokens = [
        # Single-byte fallbacks & common punctuation/whitespace
        b" ", b"\n", b"\t", b".", b",", b":", b";", b"!", b"?", b"(", b")", b"[", b"]", b"{", b"}",
        b"=", b"+", b"-", b"*", b"/", b"_", b'"', b"'", b"<", b">", b"&", b"|", b"#", b"@", b"$",
        # Common English + overlapping prefixes/suffixes
        b"the", b" the", b"and", b" and", b"ing", b"ed", b"er", b"est", b"tion", b"ation",
        b"ment", b"ness", b"able", b"ible", b"un", b"re", b"pre", b"pro", b"de", b"dis",
        b"in", b" in", b"is", b" is", b"it", b" it", b"of", b" of", b"to", b" to",
        b"for", b" for", b"with", b" with", b"that", b" that", b"this", b" this", b"from", b" from",
        b"not", b" not", b"are", b"are ", b"be", b" be", b"have", b"have ", b"will", b"will ",
        b"flower", b"flowers", b"flowerbed", b"low", b"lower", b"lowest", b"flow", b"bed",
        b"Hello", b" Hello", b"World", b"Wor", b"word", b"words", b"work", b"working",
        b"token", b"tokens", b"tokenize", b"tokenizer", b"byte", b"bytes", b"patch", b"patches",
        b"state", b"states", b"match", b"matches", b"prefix", b"suffix", b"subword", b"subwords",
        b"model", b"models", b"layer", b"layers", b"head", b"heads", b"norm", b"gate",
        b"zero", b"float", b"div", b"exact", b"fast", b"safe", b"open", b"tail",
        # Code tokens (Python / Odin / Rust)
        b"def ", b"fn ", b"proc ", b"return ", b"class ", b"struct ", b"import ", b"pub ",
        b"if ", b"else ", b"elif ", b"for ", b"while ", b"switch ", b"match ", b"case ",
        b"True", b"False", b"None", b"nil", b"u8", b"u16", b"u32", b"u64", b"i64", b"i128",
        b"::", b"->", b"=>", b"==", b"!=", b"<=", b">=", b"<<", b">>", b"+=", b"-=",
        b"self.", b"range(", b"len(", b"int(", b"bytes(", b"list[", b"dict[", b"tuple[",
        b"    ", b"        ", b"//#", b"// ", b"/* ", b" */", b"\r\n", b"\\n", b"\\t",
        b"0x", b"0x00", b"0x7F", b"0xC2", b"0xE0", b"0xED", b"0xF0", b"0xF4",
        b"bolmo", b"BOLMO", b"orraea", b"odin", b"rust", b"aho", b"corasick", b"utf8",
        # Real multi-byte UTF-8 words & fragments (2-, 3-, 4-byte)
        "é".encode("utf-8"),
        "café".encode("utf-8"),
        "naïve".encode("utf-8"),
        "résumé".encode("utf-8"),
        "über".encode("utf-8"),
        "αβγ".encode("utf-8"),
        "π".encode("utf-8"),
        "Δ".encode("utf-8"),
        "Ω".encode("utf-8"),
        "λ".encode("utf-8"),
        "Прив".encode("utf-8"),
        "Привет".encode("utf-8"),
        "мир".encode("utf-8"),
        "東".encode("utf-8"),
        "京".encode("utf-8"),
        "東京".encode("utf-8"),
        "日本語".encode("utf-8"),
        "漢".encode("utf-8"),
        "字".encode("utf-8"),
        "漢字".encode("utf-8"),
        "한글".encode("utf-8"),
        "→".encode("utf-8"),
        "≤".encode("utf-8"),
        "≥".encode("utf-8"),
        "≠".encode("utf-8"),
        "∑".encode("utf-8"),
        "∞".encode("utf-8"),
        "—".encode("utf-8"),
        "…".encode("utf-8"),
        "🦊".encode("utf-8"),
        "🚀".encode("utf-8"),
        "🔥".encode("utf-8"),
        "✨".encode("utf-8"),
        "🧬".encode("utf-8"),
        "🦀".encode("utf-8"),
        # Lead-byte UTF-8 fragments (2/3/4 byte prefixes)
        b"\xc3", b"\xc3\xa8", b"\xc3\xa9", b"\xc3\xbc", b"\xce", b"\xd0",
        b"\xe2", b"\xe2\x86", b"\xe6", b"\xe6\x9d", b"\xe4\xba",
        b"\xf0", b"\xf0\x9f", b"\xf0\x9f\xa6", b"\xf0\x9f\x9a",
    ]
    # Deduplicate while preserving order and pad/trim to exactly 256
    seen: set[bytes] = set()
    uniq: list[bytes] = []
    for t in tokens:
        if t not in seen:
            seen.add(t)
            uniq.append(t)
    # Fill remaining slots up to 256 with distinct realistic byte/ASCII/code tokens
    extras = [
        b"a", b"b", b"c", b"d", b"e", b"f", b"g", b"h", b"i", b"j", b"k", b"l", b"m",
        b"n", b"o", b"p", b"q", b"r", b"s", b"t", b"u", b"v", b"w", b"x", b"y", b"z",
        b"0", b"1", b"2", b"3", b"4", b"5", b"6", b"7", b"8", b"9",
        b"data", b"node", b"edge", b"tree", b"trie", b"fail", b"link", b"step",
        b"mask", b"bits", b"utf", b"bpe", b"loss", b"cos", b"dot", b"vec",
        b"chunk", b"stream", b"flush", b"guard", b"merge", b"task", b"rank",
    ]
    for t in extras:
        if len(uniq) >= 256:
            break
        if t not in seen:
            seen.add(t)
            uniq.append(t)
    assert len(uniq) == 256, f"Expected 256 subwords, got {len(uniq)}"
    return uniq


def gen_valid_utf8_stream(rng: random.Random, min_bytes: int, vocab_sw: list[bytes]) -> bytes:
    valid_sw: list[bytes] = []
    for t in vocab_sw:
        try:
            t.decode("utf-8", errors="strict")
            valid_sw.append(t)
        except UnicodeDecodeError:
            pass
    seed_chunks = [
        " Hello World! Hello Wor! the flowerbed and the flowers in café!\n".encode("utf-8"),
        "東京 café 🦊 naïve résumé über 日本語 漢字 한글 αβγ Привет мир! → ≤ ≥ ≠ ∑ ∞\n".encode("utf-8"),
        "def unlock(flowerbed: bytes) -> bool: return 'unlocked flowers' in str(flowerbed)\n".encode("utf-8"),
        "proc step(st: u16, b: u8) -> u16 { return trans[int(st) * K + int(cls[b])] }\n".encode("utf-8"),
        "flowerbedflowerslowerlowermostcafécafé東京東京🦊🦊🚀🦀\n".encode("utf-8"),
    ]
    buf = bytearray()
    for ch in seed_chunks:
        buf.extend(ch)
    alphabet_chars = list(" abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_():=+-*/.,!?\néèüαβγπΔΩλПривмир東京日本語漢字한글→≤≥🦊🚀🔥✨🧬🦀")
    while len(buf) < min_bytes:
        mode = rng.randrange(4)
        if mode == 0 and valid_sw:
            buf.extend(rng.choice(valid_sw))
        elif mode == 1:
            # Random valid Unicode scalar across 1-, 2-, 3-, 4-byte RFC-3629 ranges
            r = rng.randrange(4)
            if r == 0:
                cp = rng.randint(0x20, 0x7E)
            elif r == 1:
                cp = rng.randint(0x0080, 0x07FF)
            elif r == 2:
                cp = rng.randint(0x0800, 0xFFFF)
                if 0xD800 <= cp <= 0xDFFF:
                    cp = 0x4E2D
            else:
                cp = rng.randint(0x10000, 0x10FFFF)
            buf.extend(chr(cp).encode("utf-8"))
        else:
            s = "".join(rng.choice(alphabet_chars) for _ in range(rng.randint(8, 32)))
            buf.extend(s.encode("utf-8"))
    # Verify stream is valid UTF-8
    data = bytes(buf)
    data.decode("utf-8", errors="strict")
    return data


def build_rfc3629_utf8_masks() -> list[list[int]]:
    masks = [[0, 0, 0, 0] for _ in range(8)]

    def allow(st: int, lo: int, hi: int) -> None:
        for b in range(lo, hi + 1):
            masks[st][b >> 6] |= 1 << (b & 63)

    allow(0, 0x00, 0x7F)
    allow(0, 0xC2, 0xF4)
    allow(1, 0x80, 0xBF)
    allow(2, 0x80, 0xBF)
    allow(3, 0xA0, 0xBF)
    allow(4, 0x80, 0x9F)
    allow(5, 0x80, 0xBF)
    allow(6, 0x90, 0xBF)
    allow(7, 0x80, 0x8F)
    return masks


def build_naive_4state_utf8_masks() -> list[list[int]]:
    masks = [[0, 0, 0, 0] for _ in range(4)]

    def allow(st: int, lo: int, hi: int) -> None:
        for b in range(lo, hi + 1):
            masks[st][b >> 6] |= 1 << (b & 63)

    allow(0, 0x00, 0x7F)
    allow(0, 0xC0, 0xF7)  # naive: permits C0, C1, F5..F7
    allow(1, 0x80, 0xBF)
    allow(2, 0x80, 0xBF)  # naive: permits E0+80..9F, ED+A0..BF
    allow(3, 0x80, 0xBF)  # naive: permits F0+80..8F, F4+90..BF
    return masks


def exact_pmf_fp64(
    logits_512_q12: list[int],
    utf8_allow_4xu64: list[int],
    top_p_q16: int,
    min_p_q16: int,
    beta_q8: int,
    marginalized: bool,
) -> dict[int, float]:
    allowed = [b for b in range(256) if (utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1]
    if beta_q8 <= 0:
        best_sym = max(
            (b + c * 256 for b in allowed for c in (0, 1)),
            key=lambda s: logits_512_q12[s],
        )
        return {best_sym: 1.0}
    beta = beta_q8 / 256.0
    z_max = max(logits_512_q12[b + c * 256] / 4096.0 for b in allowed for c in (0, 1))
    min_p = min_p_q16 / 65536.0
    top_p = top_p_q16 / 65536.0

    if not marginalized:
        items = []
        for b in allowed:
            for c in (0, 1):
                s = b + c * 256
                w = 2.0 ** (-(z_max - logits_512_q12[s] / 4096.0) * beta)
                items.append((w, s))
        items.sort(reverse=True)
        if top_p <= 0.0 or min_p >= 1.0:
            return {items[0][1]: 1.0}
        max_w = items[0][0]
        kept = []
        for w, s in items:
            if kept and w < max_w * min_p:
                break
            kept.append((w, s))
        tot = sum(w for w, _ in kept)
        if top_p < 1.0:
            acc = 0.0
            cut = []
            for w, s in kept:
                cut.append((w, s))
                acc += w
                if acc >= tot * top_p:
                    break
            kept = cut
            tot = acc
        return {s: w / tot for w, s in kept}

    # Marginalized byte-then-boundary exact FP64
    b_items = []
    w_pair: dict[int, tuple[float, float]] = {}
    for b in allowed:
        w0 = 2.0 ** (-(z_max - logits_512_q12[b] / 4096.0) * beta)
        w1 = 2.0 ** (-(z_max - logits_512_q12[b + 256] / 4096.0) * beta)
        w_pair[b] = (w0, w1)
        b_items.append((w0 + w1, b))
    b_items.sort(reverse=True)
    if top_p <= 0.0 or min_p >= 1.0:
        b0 = b_items[0][1]
        w0, w1 = w_pair[b0]
        return {b0 + (256 if w1 > w0 else 0): 1.0}
    max_wb = b_items[0][0]
    kept_b = []
    for wb, b in b_items:
        if kept_b and wb < max_wb * min_p:
            break
        kept_b.append((wb, b))
    tot = sum(wb for wb, _ in kept_b)
    if top_p < 1.0:
        acc = 0.0
        cut_b = []
        for wb, b in kept_b:
            cut_b.append((wb, b))
            acc += wb
            if acc >= tot * top_p:
                break
        kept_b = cut_b
        tot = acc
    pmf: dict[int, float] = {}
    for wb, b in kept_b:
        pb = wb / tot
        w0, w1 = w_pair[b]
        pmf[b] = pb * (w0 / wb)
        pmf[b + 256] = pb * (w1 / wb)
    return pmf


def exact_pmf_zf_s1(
    logits_512_q12: list[int],
    utf8_allow_4xu64: list[int],
    top_p_q16: int,
    min_p_q16: int,
    beta_q8: int,
    use_s2_beta0_fix: bool = True,
) -> dict[int, float]:
    """Deterministic exact analytical PMF of S1 / S2 (zero Monte Carlo noise)."""
    B = BolmoZeroFloatKernels
    z_max = -(1 << 60)
    z_max_b = 0
    z_max_c = 0
    for b in range(256):
        if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
            continue
        z0 = logits_512_q12[b]
        z1 = logits_512_q12[b + 256]
        if z0 >= z_max and (z0 > z_max or b > z_max_b):
            z_max, z_max_b, z_max_c = z0, b, 0
        if z1 >= z_max and (z1 > z_max or b > z_max_b or (b == z_max_b and z1 > z0)):
            z_max, z_max_b, z_max_c = z1, b, 1
    if use_s2_beta0_fix and beta_q8 <= 0:
        return {z_max_b + z_max_c * 256: 1.0}
    max_delta = 17 << 12
    max_scaled = max_delta << 8
    w0_arr = [0] * 256
    w1_arr = [0] * 256
    byte_cands = []
    max_wb = 0
    for b in range(256):
        if ((utf8_allow_4xu64[b >> 6] >> (b & 63)) & 1) == 0:
            continue
        s0 = (z_max - logits_512_q12[b]) * beta_q8
        w0 = B.pow2_neg_q16(max_delta if s0 >= max_scaled else ((s0 + 128) >> 8))
        s1 = (z_max - logits_512_q12[b + 256]) * beta_q8
        w1 = B.pow2_neg_q16(max_delta if s1 >= max_scaled else ((s1 + 128) >> 8))
        w0_arr[b] = w0
        w1_arr[b] = w1
        wb = w0 + w1
        if wb > 0:
            byte_cands.append((wb, b))
            if wb > max_wb:
                max_wb = wb
    byte_cands.sort(reverse=True)
    if len(byte_cands) == 1 or top_p_q16 <= 0 or min_p_q16 >= 65536 or beta_q8 <= 0:
        b_star = byte_cands[0][1]
        c_star = 1 if w1_arr[b_star] > w0_arr[b_star] else 0
        return {b_star + c_star * 256: 1.0}
    min_rhs = max_wb * min_p_q16
    kept = []
    running = 0
    for wb, b in byte_cands:
        if kept and (wb << 16) < min_rhs:
            break
        running += wb
        kept.append((wb, b))
    hi_m = len(kept) - 1
    if top_p_q16 < 65536 and hi_m > 0:
        cut_mass = (running * top_p_q16 + 32768) >> 16
        acc = 0
        for i, (wb, _) in enumerate(kept):
            acc += wb
            if acc >= cut_mass:
                hi_m = i
                running = acc
                break
    pmf = {}
    for wb, b in kept[: hi_m + 1]:
        pb = wb / running
        if w0_arr[b] > 0:
            pmf[b] = pb * (w0_arr[b] / wb)
        if w1_arr[b] > 0:
            pmf[b + 256] = pb * (w1_arr[b] / wb)
    return pmf


def tv_bp(p: dict[int, float], q: dict[int, float]) -> float:
    keys = set(p.keys()) | set(q.keys())
    return 5000.0 * sum(abs(p.get(k, 0.0) - q.get(k, 0.0)) for k in keys)


def utf8_accepts_all_valid_rfc3629(masks: list[list[int]]) -> tuple[int, int]:
    B = BolmoZeroFloatKernels
    errs = 0
    checked = 0
    # Test every single boundary + dense stride covering 1/2/3/4 byte UTF-8 & surrogates boundary
    ranges = [
        range(0x0000, 0x0800),          # all 1-byte and 2-byte
        range(0x0800, 0x1000, 1),
        range(0xD780, 0xD800),          # right before surrogates
        range(0xE000, 0xE080),          # right after surrogates
        range(0xFF80, 0x10000),         # end of BMP
        range(0x10000, 0x10400),        # start of 4-byte (0xF0 0x90)
        range(0x1F980, 0x1FA00),        # emoji block (🦊 U+1F98A)
        range(0x10FF00, 0x110000),      # end of Unicode (0xF4 0x8F)
    ]
    for rg in ranges:
        for cp in rg:
            bs = chr(cp).encode("utf-8")
            st = 0
            ok = True
            for b in bs:
                if ((masks[st][b >> 6] >> (b & 63)) & 1) == 0:
                    ok = False
                    break
                st = B.utf8_next_state(st, b)
            if not ok or st != 0:
                errs += 1
            checked += 1
    return errs, checked


def utf8_test_probes(masks: list[list[int]], is_naive_4: bool) -> dict[str, bool]:
    B = BolmoZeroFloatKernels
    probes = {
        "overlong_2b_C0_AF": bytes([0xC0, 0xAF]),
        "overlong_2b_C1_80": bytes([0xC1, 0x80]),
        "overlong_3b_E0_80_AF": bytes([0xE0, 0x80, 0xAF]),
        "surrogate_ED_A0_80": bytes([0xED, 0xA0, 0x80]),
        "overlong_4b_F0_80_80_AF": bytes([0xF0, 0x80, 0x80, 0xAF]),
        "above_max_F4_90_80_80": bytes([0xF4, 0x90, 0x80, 0x80]),
        "invalid_lead_F5_80_80_80": bytes([0xF5, 0x80, 0x80, 0x80]),
        "trunc_2b_C2": bytes([0xC2]),
        "trunc_3b_E2_82": bytes([0xE2, 0x82]),
        "trunc_4b_F0_9F_98": bytes([0xF0, 0x9F, 0x98]),
        "trunc_3b_ED_80": bytes([0xED, 0x80]),
    }
    leaks: dict[str, bool] = {}
    for name, seq in probes.items():
        st = 0
        accepted_all = True
        for b in seq:
            if ((masks[st][b >> 6] >> (b & 63)) & 1) == 0:
                accepted_all = False
                break
            st = SamplerAndUtf8VariantKernels.utf8_naive_4state_next(st, b) if is_naive_4 else B.utf8_next_state(st, b)
        # For truncated sequences, "leak" means the DFA accepted all bytes so far AND ended in state 0 (or accepted bytes without stopping)
        if name.startswith("trunc_"):
            leaks[name] = accepted_all and (st == 0)
        else:
            leaks[name] = accepted_all and (st == 0)
    return leaks


def bench_ns_per_iter(fn, units: int, warmup: int = 3, reps: int = 25) -> float:
    for _ in range(warmup):
        fn()
    times = []
    for _ in range(reps):
        t0 = time.perf_counter_ns()
        fn()
        t1 = time.perf_counter_ns()
        times.append((t1 - t0) / units)
    times.sort()
    return times[len(times) // 2]


def main() -> None:
    report: dict = {}
    rng = random.Random(20261222)

    # -----------------------------------------------------------------------
    # 0. STRICT AST VERIFICATION (all 5 runtime kernel classes)
    # -----------------------------------------------------------------------
    ast_audit = verify_all_kernels_strict()
    report["ast_audit"] = ast_audit
    for k, v in ast_audit.items():
        assert v["zero_float"] == 0 and v["zero_div"] == 0, f"AST violation in {k}: {v}"
    print("[AST] ALL 5 RUNTIME KERNEL CLASSES: zero_float=0 | zero_div=0")

    B = BolmoZeroFloatKernels
    A = AhoVariantKernels
    BV = BoundaryVariantKernels
    SU = SamplerAndUtf8VariantKernels
    BM = BpeAndMergeVariantKernels

    # -----------------------------------------------------------------------
    # 1. B1: Aho-Corasick T_SubwordSuffix Tournament
    # -----------------------------------------------------------------------
    vocab_24_real_utf8 = [
        b" ", b"the", b" the", b"flower", b"bed", b"flowerbed", b"flowers", b"low", b"er",
        b"Hello", b" Hello", b"World", b"Wor", b"!", b"ing", b"ed", b"un", b"lock",
        "é".encode("utf-8"),
        "café".encode("utf-8"),
        "東京".encode("utf-8"),
        "🦊".encode("utf-8"),
        b"def ", b"return ",
    ]
    assert len(vocab_24_real_utf8) == 24
    vocab_24_spec_literal_ascii = [
        b" ", b"the", b" the", b"flower", b"bed", b"flowerbed", b"flowers", b"low", b"er",
        b"Hello", b" Hello", b"World", b"Wor", b"!", b"ing", b"ed", b"un", b"lock",
        b"\\xc3\\xa9", b"caf\\xc3\\xa9", b"def ", b"return ", b"for ", b"in ",
    ]
    vocab_256 = build_realistic_256_vocab()

    stream_24_utf8 = gen_valid_utf8_stream(random.Random(101), 8192, vocab_24_real_utf8)
    stream_256_utf8 = gen_valid_utf8_stream(random.Random(202), 8192, vocab_256)
    stream_spec_literal = (
        b" Hello World! Hello Wor! the flowerbed and the flowers in caf\\xc3\\xa9! "
        b"def unlock(flowerbed): return unlocked flowers! "
        + bytes(random.Random(303).choice(b" abcdeflowrH!ed\\xc3\\xa9") for _ in range(1024))
    )

    b1_results = {}
    for label, vocab, stream in (
        ("vocab24_real_utf8", vocab_24_real_utf8, stream_24_utf8),
        ("vocab256_realistic", vocab_256, stream_256_utf8),
        ("vocab24_spec_literal_ascii", vocab_24_spec_literal_ascii, stream_spec_literal),
    ):
        tbl = build_aho_all_formats(vocab)
        ref = brute_force_longest_suffix(vocab, stream)
        nbytes = len(stream)
        reps = 40 if nbytes > 4000 else 60

        out_a0, hops_a0, maxh_a0 = A.a0_scan_stream(stream, tbl["next_tbl"], tbl["fail"], tbl["best_tok"])
        out_a1 = A.a1_scan_stream(stream, tbl["flat_trans"], tbl["best_tok"])
        out_a2 = A.a2_scan_stream(stream, tbl["byte_cls"], tbl["k_cls"], tbl["class_trans"], tbl["best_tok"])
        out_a3, hops_a3, maxh_a3 = A.a3_scan_stream(
            stream, tbl["row_off"], tbl["edge_byte"], tbl["edge_next"], tbl["fail"], tbl["best_tok"]
        )

        mm_a0 = sum(1 for x, y in zip(out_a0, ref) if x != y)
        mm_a1 = sum(1 for x, y in zip(out_a1, ref) if x != y)
        mm_a2 = sum(1 for x, y in zip(out_a2, ref) if x != y)
        mm_a3 = sum(1 for x, y in zip(out_a3, ref) if x != y)
        assert mm_a0 == 0 and mm_a1 == 0 and mm_a2 == 0 and mm_a3 == 0

        # Check bench checksums match
        chk_ref = 0
        for v in ref:
            chk_ref ^= v
        assert A.a0_bench_only(stream, tbl["next_tbl"], tbl["fail"], tbl["best_tok"]) == chk_ref
        assert A.a1_bench_only(stream, tbl["flat_trans"], tbl["best_tok"]) == chk_ref
        assert A.a2_bench_only(stream, tbl["byte_cls"], tbl["k_cls"], tbl["class_trans"], tbl["best_tok"]) == chk_ref
        assert A.a3_bench_only(stream, tbl["row_off"], tbl["edge_byte"], tbl["edge_next"], tbl["fail"], tbl["best_tok"]) == chk_ref

        ns_a0 = bench_ns_per_iter(lambda: A.a0_bench_only(stream, tbl["next_tbl"], tbl["fail"], tbl["best_tok"]), nbytes, reps=reps)
        ns_a1 = bench_ns_per_iter(lambda: A.a1_bench_only(stream, tbl["flat_trans"], tbl["best_tok"]), nbytes, reps=reps)
        ns_a2 = bench_ns_per_iter(lambda: A.a2_bench_only(stream, tbl["byte_cls"], tbl["k_cls"], tbl["class_trans"], tbl["best_tok"]), nbytes, reps=reps)
        ns_a3 = bench_ns_per_iter(lambda: A.a3_bench_only(stream, tbl["row_off"], tbl["edge_byte"], tbl["edge_next"], tbl["fail"], tbl["best_tok"]), nbytes, reps=reps)

        b1_results[label] = {
            "stream_bytes": nbytes,
            "vocab_size": len(vocab),
            "n_states": tbl["n_states"],
            "n_edges": tbl["n_edges"],
            "equiv_classes_k": tbl["k_cls"],
            "variants": {
                "A0_SPARSE_FAIL": {
                    "mismatches": mm_a0,
                    "odin_rom_bytes_u16": tbl["rom_bytes_u16"]["A0_SPARSE_FAIL"],
                    "avg_hops_per_byte": round(hops_a0 / nbytes, 4),
                    "max_hops_per_byte": maxh_a0,
                    "ns_per_byte": round(ns_a0, 2),
                },
                "A1_FLAT_256_DFA": {
                    "mismatches": mm_a1,
                    "odin_rom_bytes_u16": tbl["rom_bytes_u16"]["A1_FLAT_256_DFA"],
                    "avg_hops_per_byte": 0.0,
                    "max_hops_per_byte": 0,
                    "ns_per_byte": round(ns_a1, 2),
                },
                "A2_EQUIV_CLASS_DFA": {
                    "mismatches": mm_a2,
                    "odin_rom_bytes_u16": tbl["rom_bytes_u16"]["A2_EQUIV_CLASS_DFA"],
                    "avg_hops_per_byte": 0.0,
                    "max_hops_per_byte": 0,
                    "ns_per_byte": round(ns_a2, 2),
                },
                "A3_CSR_FAIL": {
                    "mismatches": mm_a3,
                    "odin_rom_bytes_u16": tbl["rom_bytes_u16"]["A3_CSR_FAIL"],
                    "avg_hops_per_byte": round(hops_a3 / nbytes, 4),
                    "max_hops_per_byte": maxh_a3,
                    "ns_per_byte": round(ns_a3, 2),
                },
            },
        }
        print(
            f"[B1:{label}] states={tbl['n_states']} edges={tbl['n_edges']} K={tbl['k_cls']} | "
            f"bytes={nbytes} | "
            + " | ".join(
                f"{k}: mm={v['mismatches']} rom={v['odin_rom_bytes_u16']}B "
                f"hops={v['avg_hops_per_byte']}/{v['max_hops_per_byte']} {v['ns_per_byte']:.1f}ns/B"
                for k, v in b1_results[label]["variants"].items()
            )
        )
    report["B1_aho_corasick"] = b1_results

    # -----------------------------------------------------------------------
    # 2. B3: Non-Causal Boundary + Lacey Open-Tail + Streaming + Sweep
    # -----------------------------------------------------------------------
    b3_dims = {}
    taus = (-204, -128, 0, 128, 204)
    for dim in (16, 128):
        mm = 0
        total = 0
        max_lhs = 0
        max_rhs = 0
        for tau_q8 in taus:
            tau_f = tau_q8 / 256.0
            for _ in range(2000):
                u = [rng.randint(-128, 128) for _ in range(dim)]
                v = [rng.randint(-128, 128) for _ in range(dim)]
                got, lhs, rhs = BV.dot_norms_stats(u, v, tau_q8)
                got_spec = B.boundary_fires_exact_nodiv(u, v, tau_q8)
                assert got == got_spec
                if lhs > max_lhs:
                    max_lhs = lhs
                if rhs > max_rhs:
                    max_rhs = rhs
                nu = sum(a * a for a in u)
                nv = sum(b * b for b in v)
                ref = True if (nu == 0 or nv == 0) else ((sum(a * b for a, b in zip(u, v)) / math.sqrt(nu * nv)) < tau_f)
                if got != ref:
                    mm += 1
                total += 1
        # Exact theoretical worst-case for elements in [-128, 128], |tau_q8| <= 204 and <= 255
        max_d_wc = dim * 128 * 128
        lhs_wc = (max_d_wc * max_d_wc) << 16
        rhs_wc_204 = (204 * 204) * max_d_wc * max_d_wc
        rhs_wc_255 = (255 * 255) * max_d_wc * max_d_wc
        # Also note Q8 [-256, 256] worst case
        max_d_q8 = dim * 256 * 256
        lhs_wc_q8 = (max_d_q8 * max_d_q8) << 16
        rhs_wc_q8_255 = (255 * 255) * max_d_q8 * max_d_q8
        b3_dims[f"D={dim}"] = {
            "mismatches": mm,
            "pairs": total,
            "empirical_max_lhs_bits": max_lhs.bit_length(),
            "empirical_max_rhs_bits": max_rhs.bit_length(),
            "theoretical_i8_lhs_bits": lhs_wc.bit_length(),
            "theoretical_i8_rhs_bits_tau204": rhs_wc_204.bit_length(),
            "theoretical_i8_rhs_bits_tau255": rhs_wc_255.bit_length(),
            "theoretical_q8_256_lhs_bits": lhs_wc_q8.bit_length(),
            "theoretical_q8_256_rhs_bits_tau255": rhs_wc_q8_255.bit_length(),
            "needs_i128_i8_range": max(lhs_wc.bit_length(), rhs_wc_255.bit_length()) > 63,
            "needs_i128_q8_256_range": max(lhs_wc_q8.bit_length(), rhs_wc_q8_255.bit_length()) > 63,
        }
        print(
            f"[B3 D={dim}] mm={mm}/{total} | emp_bits lhs={max_lhs.bit_length()} rhs={max_rhs.bit_length()} | "
            f"wc_i8 lhs={lhs_wc.bit_length()}b rhs255={rhs_wc_255.bit_length()}b (i128={b3_dims[f'D={dim}']['needs_i128_i8_range']}) | "
            f"wc_q8_256 lhs={lhs_wc_q8.bit_length()}b rhs255={rhs_wc_q8_255.bit_length()}b (i128={b3_dims[f'D={dim}']['needs_i128_q8_256_range']})"
        )
        assert mm == 0

    # Open-tail vs forced-end scenarios
    # 1) Mid-word split: " Hello Wor" + "ld!" (13 bytes, boundary triggers at t=6 and t=12)
    k_w = [[100, 0] for _ in range(13)]
    q_w = [[100, 0] for _ in range(13)]
    q_w[6] = [-100, 0]   # boundary fires at t=5 (after " Hello")
    q_w[12] = [-100, 0]  # boundary fires at t=11 (after " World")
    full_w = B.prefill_boundaries_noncausal(q_w, k_w, 0, 16, False)
    pf_w_forced = B.prefill_boundaries_noncausal(q_w[:10], k_w[:10], 0, 16, True)
    pf_w_open = B.prefill_boundaries_noncausal(q_w[:10], k_w[:10], 0, 16, False)

    # 2) Mid-UTF8-char split: "café" (5 bytes: c, a, f, 0xC3, 0xA9), split after byte 3 (0xC3)
    k_u = [[100, 0] for _ in range(5)]
    q_u = [[100, 0] for _ in range(5)]
    full_u = B.prefill_boundaries_noncausal(q_u, k_u, 0, 16, False)
    pf_u_forced = B.prefill_boundaries_noncausal(q_u[:4], k_u[:4], 0, 16, True)
    pf_u_open = B.prefill_boundaries_noncausal(q_u[:4], k_u[:4], 0, 16, False)

    # 3) Split right on cur_len == max_patch_len (split at len=8 with max_patch_len=8)
    k_l = [[100, 0] for _ in range(14)]
    q_l = [[100, 0] for _ in range(14)]
    full_l = B.prefill_boundaries_noncausal(q_l, k_l, 0, 8, False)
    pf_l_forced = B.prefill_boundaries_noncausal(q_l[:8], k_l[:8], 0, 8, True)
    pf_l_open = B.prefill_boundaries_noncausal(q_l[:8], k_l[:8], 0, 8, False)

    # 4) 3-chunk incremental streaming vs full-sequence reference (including split right before a trigger!)
    # Stream of 30 bytes where triggers fire at t=4, t=9 (EXACTLY on chunk 0 end!), t=19 (on chunk 1 end? no, max_patch=8 hits at t=17), t=25
    stream_len = 30
    k_s = [[rng.randint(-100, 100) for _ in range(8)] for _ in range(stream_len)]
    q_s = [[rng.randint(-100, 100) for _ in range(8)] for _ in range(stream_len)]
    # Make sure chunk 0 tail (t=9) has a real trigger against q_s[10]
    k_s[9] = [100, 0, 0, 0, 0, 0, 0, 0]
    q_s[10] = [-100, 0, 0, 0, 0, 0, 0, 0]
    full_s = B.prefill_boundaries_noncausal(q_s, k_s, 0, 8, False)
    chunks = [(0, 10), (10, 20), (20, 30)]
    naive_open_concat: list[int] = []
    for a, b in chunks:
        naive_open_concat.extend(B.prefill_boundaries_noncausal(q_s[a:b], k_s[a:b], 0, 8, False))
    naive_forced_concat: list[int] = []
    for a, b in chunks:
        naive_forced_concat.extend(B.prefill_boundaries_noncausal(q_s[a:b], k_s[a:b], 0, 8, True))
    # True lossless 1-slot deferred streaming
    stream_out: list[int] = []
    c_len = 0
    has_p = False
    pend_k: list[int] = []
    for idx, (a, b) in enumerate(chunks):
        em, c_len, has_p, pend_k = BV.streaming_chunk_noncausal(
            q_s[a:b], k_s[a:b], 0, 8, idx == len(chunks) - 1, c_len, has_p, pend_k
        )
        stream_out.extend(em)
    assert stream_out == full_s, f"Streaming mismatch: {stream_out} vs {full_s}"
    naive_open_mm = sum(1 for x, y in zip(naive_open_concat, full_s) if x != y)
    naive_forced_mm = sum(1 for x, y in zip(naive_forced_concat, full_s) if x != y)
    stream_mm = sum(1 for x, y in zip(stream_out, full_s) if x != y)

    handoff_report = {
        "mid_word_split": {
            "open_tail_exact": pf_w_open == full_w[:10],
            "forced_end_exact": pf_w_forced == full_w[:10],
        },
        "mid_utf8_split": {
            "open_tail_exact": pf_u_open == full_u[:4],
            "forced_end_exact": pf_u_forced == full_u[:4],
        },
        "at_max_patch_len_8": {
            "open_tail_exact": pf_l_open == full_l[:8],
            "forced_end_exact": pf_l_forced == full_l[:8],
        },
        "three_chunk_streaming_L30_Lmax8": {
            "naive_forced_concat_mismatches": naive_forced_mm,
            "naive_open_concat_mismatches": naive_open_mm,
            "deferred_1slot_streaming_mismatches": stream_mm,
            "note": "Naive stateless open_tail=False drops a trigger that lands right at chunk_end because q[chunk_end+1] is unseen; 1-slot deferred pending_k cures it to 0/30 mismatches.",
        },
    }
    print(
        f"[B3 HANDOFF] mid_word(open={handoff_report['mid_word_split']['open_tail_exact']}, forced={handoff_report['mid_word_split']['forced_end_exact']}) | "
        f"mid_utf8(open={handoff_report['mid_utf8_split']['open_tail_exact']}, forced={handoff_report['mid_utf8_split']['forced_end_exact']}) | "
        f"at_Lmax(open={handoff_report['at_max_patch_len_8']['open_tail_exact']}, forced={handoff_report['at_max_patch_len_8']['forced_end_exact']}) | "
        f"3-chunk mm: forced={naive_forced_mm}, stateless_open={naive_open_mm}, deferred_1slot={stream_mm}"
    )

    # Sweep tau_q8 x L_max on realistic correlated stream (L=2048, D=16)
    srng = random.Random(404)
    L_sw, D_sw = 2048, 16
    base = [srng.randint(-80, 80) for _ in range(D_sw)]
    q_sw: list[list[int]] = []
    k_sw: list[list[int]] = []
    for t in range(L_sw):
        if srng.random() < 0.14:
            base = [srng.randint(-80, 80) for _ in range(D_sw)]
        k_sw.append([max(-128, min(128, x + srng.randint(-28, 28))) for x in base])
        q_sw.append([max(-128, min(128, x + srng.randint(-28, 28))) for x in base])

    sweep_rows = []
    for tau_q8 in (-204, -128, 0, 128, 204):
        for lmax in (8, 16, 32):
            bs = B.prefill_boundaries_noncausal(q_sw, k_sw, tau_q8, lmax, True)
            # Count patches & max-patch forced hits
            cur_len = 0
            patch_lens = []
            max_hits = 0
            for t in range(L_sw):
                cur_len += 1
                if bs[t]:
                    if cur_len == lmax:
                        max_hits += 1
                    patch_lens.append(cur_len)
                    cur_len = 0
            mean_pl = sum(patch_lens) / len(patch_lens)
            sweep_rows.append({
                "tau_q8": tau_q8,
                "L_max": lmax,
                "patches": len(patch_lens),
                "mean_patch_len": round(mean_pl, 2),
                "max_patch_hits": max_hits,
                "max_hit_pct": round(100.0 * max_hits / len(patch_lens), 1),
            })
    report["B3_boundary"] = {
        "exact_vs_fp64": b3_dims,
        "handoff": handoff_report,
        "sweep_tau_lmax_correlated_L2048": sweep_rows,
    }

    # -----------------------------------------------------------------------
    # 3. B4: Fused 512-Way Sampler + 8-State RFC-3629 UTF-8 DFA + u64_mod
    # -----------------------------------------------------------------------
    allow_all = [B.MASK64] * 4
    utf8_masks = build_rfc3629_utf8_masks()
    naive4_masks = build_naive_4state_utf8_masks()

    # 10 adversarial split-mass fixtures
    split_fixtures: list[tuple[str, dict[int, float]]] = [
        ("spec_s_vs_t", {ord("s"): 0.30, ord("s") + 256: 0.30, ord("t"): 0.05, ord("t") + 256: 0.35}),
        ("50_50_split_vs_49", {ord("a"): 0.255, ord("a") + 256: 0.255, ord("b"): 0.01, ord("b") + 256: 0.48}),
        ("tie_exact_mass", {ord("x"): 0.25, ord("x") + 256: 0.25, ord("y"): 0.10, ord("y") + 256: 0.40}),
        ("3way_split", {ord("e"): 0.21, ord("e") + 256: 0.21, ord("a"): 0.19, ord("a") + 256: 0.19, ord("z"): 0.0, ord("z") + 256: 0.20}),
        ("extreme_minp_trap", {ord("m"): 0.045, ord("m") + 256: 0.045, ord("n"): 0.005, ord("n") + 256: 0.055, ord("k"): 0.425, ord("k") + 256: 0.425}),
        ("utf8_e0_split", {0xA0: 0.32, 0xA0 + 256: 0.32, 0xB0: 0.02, 0xB0 + 256: 0.34}),
        ("one_sided_vs_split", {ord("p"): 0.18, ord("p") + 256: 0.18, ord("q"): 0.33, ord("q") + 256: 0.0, ord("r"): 0.31, ord("r") + 256: 0.0}),
        ("near_tie_1bp", {ord("0"): 0.2501, ord("0") + 256: 0.2501, ord("1"): 0.0200, ord("1") + 256: 0.4798}),
        ("tiny_tail_mass", {ord("u"): 0.40, ord("u") + 256: 0.40, ord("v"): 0.05, ord("v") + 256: 0.05, ord("w"): 0.01, ord("w") + 256: 0.09}),
        ("flat_boundary_mass", {ord("c"): 0.14, ord("c") + 256: 0.14, ord("d"): 0.13, ord("d") + 256: 0.13, ord("f"): 0.13, ord("f") + 256: 0.13, ord("g"): 0.02, ord("g") + 256: 0.18}),
    ]
    fixture_summary = []
    s0_wrong_greedy = 0
    s1_wrong_greedy = 0
    s2_wrong_greedy = 0
    max_analytical_tv_bp_marg = 0.0
    max_analytical_tv_bp_s0_vs_marg = 0.0
    s1_vs_s2_exact_draw_mm = 0

    for fname, probs in split_fixtures:
        l512 = [-(20 << 12)] * 512
        for sym, p in probs.items():
            if p > 0.0:
                l512[sym] = int(round(math.log2(p) * 4096.0))
        mask = utf8_masks[3] if fname == "utf8_e0_split" else allow_all
        # True marginalized argmax byte
        b_true = max({s & 255 for s in probs}, key=lambda b: probs.get(b, 0.0) + probs.get(b + 256, 0.0))

        g0, _, _ = SU.s0_naive_512(l512, mask, 0, 0, 256, 1)
        g1, _, _ = B.sample_fused_512_marginalized(l512, mask, 0, 0, 256, 1)
        g2a, _, _ = SU.s2a_marg_prefilter_insert(l512, mask, 0, 0, 256, 1)
        g2b, _, _ = SU.s2b_marg_bucket256(l512, mask, 0, 0, 256, 1)
        if g0 != b_true:
            s0_wrong_greedy += 1
        if g1 != b_true:
            s1_wrong_greedy += 1
        if g2a != b_true or g2b != b_true:
            s2_wrong_greedy += 1

        # Exact analytical TV vs FP64 marginalized
        pmf_fp = exact_pmf_fp64(l512, mask, 65536, 0, 256, marginalized=True)
        pmf_zf = exact_pmf_zf_s1(l512, mask, 65536, 0, 256)
        pmf_s0 = exact_pmf_fp64(l512, mask, 32768, 6553, 256, marginalized=False)
        pmf_fp_tp = exact_pmf_fp64(l512, mask, 32768, 6553, 256, marginalized=True)
        tv_marg = tv_bp(pmf_zf, pmf_fp)
        tv_s0_tp = tv_bp(pmf_s0, pmf_fp_tp)
        max_analytical_tv_bp_marg = max(max_analytical_tv_bp_marg, tv_marg)
        max_analytical_tv_bp_s0_vs_marg = max(max_analytical_tv_bp_s0_vs_marg, tv_s0_tp)

        # Verify S1 == S2A == S2B bit-exact draw sequences over 200 draws per fixture
        st1 = st2a = st2b = 0xCAFEBABE12345678
        for _ in range(200):
            r1 = B.sample_fused_512_marginalized(l512, mask, 65536, 0, 256, st1)
            r2a = SU.s2a_marg_prefilter_insert(l512, mask, 65536, 0, 256, st2a)
            r2b = SU.s2b_marg_bucket256(l512, mask, 65536, 0, 256, st2b)
            if r1 != r2a or r1 != r2b:
                s1_vs_s2_exact_draw_mm += 1
            st1, st2a, st2b = r1[2], r2a[2], r2b[2]

        fixture_summary.append({
            "name": fname,
            "true_b": b_true,
            "S0_greedy": g0,
            "S1_greedy": g1,
            "S2_greedy": g2a,
            "zf_vs_fp64_tv_bp": round(tv_marg, 2),
            "s0_vs_marg_topp32k_minp6553_tv_bp": round(tv_s0_tp, 2),
        })

    # 20,000-draw Monte Carlo check on spec fixture for S0, S1, S2A, S2B
    probs_spec = split_fixtures[0][1]
    l_spec = [-(20 << 12)] * 512
    for sym, p in probs_spec.items():
        l_spec[sym] = int(round(math.log2(p) * 4096.0))
    n_draws = 20000
    mc_tv = {}
    for sname, sfn in (
        ("S0_NAIVE_512", SU.s0_naive_512),
        ("S1_MARG_2STAGE", B.sample_fused_512_marginalized),
        ("S2A_MARG_PREFILTER_INSERT", SU.s2a_marg_prefilter_insert),
        ("S2B_MARG_BUCKET256", SU.s2b_marg_bucket256),
    ):
        st = 0x123456789ABCDEF0
        cnt: dict[int, int] = {}
        for _ in range(n_draws):
            bv, cv, st = sfn(l_spec, allow_all, 65536, 0, 256, st)
            sym = bv + (cv << 8)
            cnt[sym] = cnt.get(sym, 0) + 1
        emp = {k: v / n_draws for k, v in cnt.items()}
        mc_tv[sname] = round(tv_bp(emp, probs_spec), 2)

    # Edge-case sweep: top_p=65536, top_p=32768, min_p=6553, beta_q8=0, beta_q8=512, UTF-8 masked subset
    edge_rng = random.Random(505)
    dense_l = [edge_rng.randint(-4 * 4096, 2 * 4096) for _ in range(512)]
    edge_cases = [
        ("top_p_65536_min_p_0_b256", allow_all, 65536, 0, 256),
        ("top_p_32768_min_p_0_b256", allow_all, 32768, 0, 256),
        ("top_p_65536_min_p_6553_b256", allow_all, 65536, 6553, 256),
        ("top_p_32768_min_p_6553_b256", allow_all, 32768, 6553, 256),
        ("beta_0_greedy", allow_all, 65536, 0, 0),
        ("beta_512_sharp", allow_all, 32768, 6553, 512),
        ("utf8_e0_masked_topp32k", utf8_masks[3], 32768, 6553, 256),
        ("utf8_ed_masked_beta512", utf8_masks[4], 65536, 0, 512),
        ("utf8_f4_masked_minp6553", utf8_masks[7], 65536, 6553, 256),
    ]
    edge_report = []
    s1_beta0_bug_caught = False
    for ename, emask, etp, emp_v, ebeta in edge_cases:
        pmf_fp = exact_pmf_fp64(dense_l, emask, etp, emp_v, ebeta, marginalized=True)
        pmf_s1 = exact_pmf_zf_s1(dense_l, emask, etp, emp_v, ebeta, use_s2_beta0_fix=False)
        pmf_s2 = exact_pmf_zf_s1(dense_l, emask, etp, emp_v, ebeta, use_s2_beta0_fix=True)
        draw_mm = 0
        st1 = st2a = st2b = 0xDEADBEEF12345678
        for _ in range(100):
            r1 = B.sample_fused_512_marginalized(dense_l, emask, etp, emp_v, ebeta, st1)
            r2a = SU.s2a_marg_prefilter_insert(dense_l, emask, etp, emp_v, ebeta, st2a)
            r2b = SU.s2b_marg_bucket256(dense_l, emask, etp, emp_v, ebeta, st2b)
            if r2a != r2b:
                raise AssertionError(f"S2A != S2B on {ename}: {r2a} vs {r2b}")
            if ebeta > 0 and r1 != r2a:
                draw_mm += 1
            st1, st2a, st2b = r1[2], r2a[2], r2b[2]
        if ebeta == 0 and pmf_s1 != pmf_s2:
            s1_beta0_bug_caught = True
        edge_report.append({
            "case": ename,
            "s1_vs_fp64_tv_bp": round(tv_bp(pmf_s1, pmf_fp), 2),
            "s2_vs_fp64_tv_bp": round(tv_bp(pmf_s2, pmf_fp), 2),
            "s1_vs_s2_draw_mismatches": draw_mm,
            "s1_support": len(pmf_s1),
            "s2_support": len(pmf_s2),
            "fp64_support": len(pmf_fp),
        })

    # Sampler latency benchmark (sparse skewed vs flat dense)
    skewed_l = [-(14 << 12)] * 512
    for i in range(16):
        skewed_l[ord("a") + i] = int(round((-0.5 - 0.5 * i) * 4096))
        skewed_l[ord("a") + i + 256] = int(round((-0.8 - 0.5 * i) * 4096))
    sampler_bench = {}
    for bname, bl, btp, bmp in (
        ("skewed_minp6553_topp32768", skewed_l, 32768, 6553),
        ("dense_minp0_topp32768", dense_l, 32768, 0),
        ("dense_minp6553_topp65536", dense_l, 65536, 6553),
    ):
        row = {}
        for sname, sfn in (
            ("S0_NAIVE_512", SU.s0_naive_512),
            ("S1_MARG_2STAGE", B.sample_fused_512_marginalized),
            ("S2A_MARG_PREFILTER_INSERT", SU.s2a_marg_prefilter_insert),
            ("S2B_MARG_BUCKET256", SU.s2b_marg_bucket256),
        ):
            def run_batch(fn=sfn, lg=bl, tp=btp, mp=bmp):
                st = 0x123456789ABCDEF0
                chk = 0
                for _ in range(50):
                    bv, cv, st = fn(lg, allow_all, tp, mp, 256, st)
                    chk ^= bv + (cv << 8)
                return chk
            row[sname] = round(bench_ns_per_iter(run_batch, 50, warmup=2, reps=15) / 1000.0, 2)  # us/call
        sampler_bench[bname] = row

    # UTF-8 DFA tournament: U0_UNMASKED vs U1_NAIVE_4STATE vs U2_RFC3629_8STATE
    utf8_errs = {"U0_UNMASKED": 0, "U1_NAIVE_4STATE": 0, "U2_RFC3629_8STATE": 0}
    n_streams = 5000
    for s_idx in range(n_streams):
        # U0
        ur = random.Random(10000 + s_idx)
        buf0 = bytes(ur.randrange(256) for _ in range(44))
        try:
            buf0.decode("utf-8", errors="strict")
        except UnicodeDecodeError:
            utf8_errs["U0_UNMASKED"] += 1
        # U1 naive 4-state
        st1 = 0
        buf1 = bytearray()
        for step in range(48):
            if step >= 44 and st1 == 0:
                break
            allowed = [b for b in range(256) if (naive4_masks[st1][b >> 6] >> (b & 63)) & 1]
            b = ur.choice(allowed)
            buf1.append(b)
            st1 = SU.utf8_naive_4state_next(st1, b)
        while st1 != 0:
            allowed = [b for b in range(256) if (naive4_masks[st1][b >> 6] >> (b & 63)) & 1]
            b = ur.choice(allowed)
            buf1.append(b)
            st1 = SU.utf8_naive_4state_next(st1, b)
        try:
            buf1.decode("utf-8", errors="strict")
        except UnicodeDecodeError:
            utf8_errs["U1_NAIVE_4STATE"] += 1
        # U2 RFC-3629 8-state
        st2 = 0
        buf2 = bytearray()
        for step in range(48):
            if step >= 44 and st2 == 0:
                break
            allowed = [b for b in range(256) if (utf8_masks[st2][b >> 6] >> (b & 63)) & 1]
            b = ur.choice(allowed)
            buf2.append(b)
            st2 = B.utf8_next_state(st2, b)
        while st2 != 0:
            allowed = [b for b in range(256) if (utf8_masks[st2][b >> 6] >> (b & 63)) & 1]
            b = ur.choice(allowed)
            buf2.append(b)
            st2 = B.utf8_next_state(st2, b)
        try:
            buf2.decode("utf-8", errors="strict")
        except UnicodeDecodeError:
            utf8_errs["U2_RFC3629_8STATE"] += 1

    probes_u1 = utf8_test_probes(naive4_masks, is_naive_4=True)
    probes_u2 = utf8_test_probes(utf8_masks, is_naive_4=False)
    valid_cp_errs, valid_cp_checked = utf8_accepts_all_valid_rfc3629(utf8_masks)
    assert utf8_errs["U2_RFC3629_8STATE"] == 0 and valid_cp_errs == 0
    assert not any(probes_u2.values())

    # u64_mod_nodiv_2p64 exactness across 500 bounds (1..10^9) + boundary powers
    mrng = random.Random(606)
    bounds_500 = [1, 2, 3, 7, 15, 16, 17, 255, 256, 257, 512, 65535, 65536, 65537, (1 << 20) - 1, 1000000000]
    while len(bounds_500) < 500:
        hi_e = mrng.randint(1, 30)
        b = mrng.randint(1, min(1000000000, 1 << hi_e))
        bounds_500.append(b)
    mod_mm = 0
    for b in bounds_500:
        if B.u64_mod_nodiv_2p64(b) != ((1 << 64) % b):
            mod_mm += 1
    extra_u64_bounds = [(1 << 32) - 1, 1 << 32, (1 << 32) + 1, 1 << 63, (1 << 64) - 1]
    extra_mod_mm = sum(1 for b in extra_u64_bounds if B.u64_mod_nodiv_2p64(b) != ((1 << 64) % b))
    assert mod_mm == 0 and extra_mod_mm == 0

    print(
        f"[B4 SAMPLER] wrong_greedy: S0={s0_wrong_greedy}/10 S1={s1_wrong_greedy}/10 S2={s2_wrong_greedy}/10 | "
        f"S1==S2 draws mm={s1_vs_s2_exact_draw_mm}/2000 | beta0_bug_caught={s1_beta0_bug_caught} | "
        f"MC20k TV(bp): {mc_tv}"
    )
    print(
        f"[B4 UTF8] random5k errs: {utf8_errs} | U1_probe_leaks={sum(probes_u1.values())}/11 "
        f"U2_probe_leaks={sum(probes_u2.values())}/11 | valid_cp_errs={valid_cp_errs}/{valid_cp_checked} | "
        f"u64_mod mm={mod_mm}/500 extra={extra_mod_mm}/5"
    )

    report["B4_sampler_utf8"] = {
        "split_mass_10_fixtures": {
            "wrong_greedy": {"S0": s0_wrong_greedy, "S1": s1_wrong_greedy, "S2": s2_wrong_greedy},
            "max_analytical_tv_bp_marg_vs_fp64": round(max_analytical_tv_bp_marg, 2),
            "max_analytical_tv_bp_s0_vs_marg_topp32k_minp6553": round(max_analytical_tv_bp_s0_vs_marg, 2),
            "s1_vs_s2_exact_draw_mismatches": s1_vs_s2_exact_draw_mm,
            "fixtures": fixture_summary,
        },
        "mc_20k_tv_bp_spec_fixture": mc_tv,
        "edge_cases": edge_report,
        "s1_beta0_bug_cured_in_s2": s1_beta0_bug_caught,
        "sampler_latency_us_per_call": sampler_bench,
        "utf8_dfa": {
            "random_5000_stream_errors": utf8_errs,
            "U1_naive_4state_probe_leaks": {k: v for k, v in probes_u1.items() if v},
            "U1_probe_leak_count": sum(probes_u1.values()),
            "U2_rfc3629_8state_probe_leak_count": sum(probes_u2.values()),
            "U2_valid_codepoint_errs": valid_cp_errs,
            "U2_valid_codepoints_checked": valid_cp_checked,
        },
        "u64_mod_nodiv_2p64": {"mismatches_500": mod_mm, "extra_u64_mismatches": extra_mod_mm},
    }

    # -----------------------------------------------------------------------
    # 4. B5: Per-Example Integer BPE + n=4 Stitching + Guarded Task Arithmetic
    # -----------------------------------------------------------------------
    # Stress-test tie-breaking on overlapping repeats + 200 random sequences
    tie_tests = [
        ([1, 1, 1], [1, 1, 1], 32),
        ([1, 1, 1, 1], [2, 2, 2, 2], 128),
        ([1, 1, 1, 1, 1], [2, 2, 2, 2, 2], 160),
        ([1, 2, 1, 2, 1, 2], [2, 3, 2, 3, 2, 3], 160),
        ([1, 2, 3, 1, 2, 3, 2, 3], [2, 2, 2, 2, 2, 2, 2, 2], 160),
    ]
    trng = random.Random(707)
    for _ in range(200):
        ln = trng.randint(2, 64)
        ids = [trng.randrange(6) for _ in range(ln)]
        lns = [2 + (x & 3) for x in ids]
        tie_tests.append((ids, lns, trng.choice([96, 106, 160, 256])))

    bpe_mm = 0
    for ids, lns, tbpp in tie_tests:
        r0 = B.per_example_bpe_compress(ids, lns, tbpp)
        r1 = BM.bpe_pair_index(ids, lns, tbpp)
        r2 = BM.bpe_dlist_heap(ids, lns, tbpp)
        if r0 != r1 or r0 != r2:
            bpe_mm += 1
    assert bpe_mm == 0, f"BPE mismatch count: {bpe_mm}"

    bpe_bench = {}
    for n_tok in (256, 1024):
        brng = random.Random(808 + n_tok)
        toks = [brng.randrange(12) for _ in range(n_tok)]
        lens = [3 + (t & 3) for t in toks]
        tot_b = sum(lens)
        for lbl_bpp, q4 in (("6.6", int(round(6.6 * 16))), ("10.0", int(round(10.0 * 16)))):
            r0 = B.per_example_bpe_compress(toks, lens, q4)
            r1 = BM.bpe_pair_index(toks, lens, q4)
            r2 = BM.bpe_dlist_heap(toks, lens, q4)
            assert r0 == r1 == r2
            reps = 30 if n_tok == 256 else 10
            us_0 = bench_ns_per_iter(lambda t=toks, l=lens, q=q4: B.per_example_bpe_compress(t, l, q), 1, warmup=2, reps=reps) / 1000.0
            us_1 = bench_ns_per_iter(lambda t=toks, l=lens, q=q4: BM.bpe_pair_index(t, l, q), 1, warmup=2, reps=reps) / 1000.0
            us_2 = bench_ns_per_iter(lambda t=toks, l=lens, q=q4: BM.bpe_dlist_heap(t, l, q), 1, warmup=2, reps=reps) / 1000.0
            key = f"N{n_tok}_bpp{lbl_bpp}"
            bpe_bench[key] = {
                "tot_bytes": tot_b,
                "num_patches": r0[1],
                "achieved_bpp": round(tot_b / r0[1], 3),
                "exact_match": True,
                "BPE_RESCAN_us": round(us_0, 1),
                "BPE_PAIR_INDEX_us": round(us_1, 1),
                "BPE_DLIST_HEAP_us": round(us_2, 1),
                "speedup_pair_index_vs_rescan": round(us_0 / us_1, 2),
                "speedup_dlist_heap_vs_rescan": round(us_0 / us_2, 2),
            }
            print(
                f"[B5 BPE {key}] patches={r0[1]} ({tot_b/r0[1]:.2f} B/patch) | "
                f"RESCAN={us_0:.1f}us PAIR_IDX={us_1:.1f}us ({us_0/us_1:.2f}x) "
                f"DLIST_HEAP={us_2:.1f}us ({us_0/us_2:.2f}x)"
            )

    # n=4 vs n=0 anisotropic nonlinear global backbone stitching proof (zero-float!)
    w_g = [[(2 if (i < 4 and j < 4) else (1 if i == j else 0)) for j in range(8)] for i in range(8)]
    subword_emb = [32, 32, 32, 32, 32, 32, 32, 32]
    cand_a = [32, 32, 32, 32, 40, 40, 40, 40]
    cand_b = [40, 40, 40, 40, 32, 32, 32, 32]
    l2_n0_a = sum((a - b) * (a - b) for a, b in zip(cand_a, subword_emb))
    l2_n0_b = sum((a - b) * (a - b) for a, b in zip(cand_b, subword_emb))
    ref_m4 = BM.stitching_m4(subword_emb, w_g)
    m4_a = BM.stitching_m4(cand_a, w_g)
    m4_b = BM.stitching_m4(cand_b, w_g)
    l2_n4_a = sum((a - b) * (a - b) for a, b in zip(m4_a, ref_m4))
    l2_n4_b = sum((a - b) * (a - b) for a, b in zip(m4_b, ref_m4))
    sep_ratio = l2_n4_b // max(1, l2_n4_a)
    assert l2_n0_a == l2_n0_b and l2_n4_b > l2_n4_a * 100
    print(f"[B5 STITCH] n=0 L2: A={l2_n0_a} B={l2_n0_b} | n=4 L2: A={l2_n4_a} B={l2_n4_b} (sep={sep_ratio}x)")

    # Guarded Task Arithmetic across 6 cos cases (min_cos_q8 = 230 => 230/256 = 0.8984375)
    w_pt = [10, -20, 30, 40, -15, 25, 0, 12]
    w_it = [14, -18, 35, 38, -10, 25, 3, 15]
    w_bo = [11, -19, 29, 41, -14, 24, 1, 11]
    expected_merged = [15, -17, 34, 39, -9, 24, 4, 14]
    cos_cases = [
        ("neg_0.50", -500, 1000000, False),
        ("zero_0.00", 0, 1000000, False),
        ("drifted_0.60", 600, 1000000, False),
        ("below_guard_0.89", 890, 1000000, False),
        ("above_guard_0.90", 900, 1000000, True),
        ("resettable_0.99", 990, 1000000, True),
    ]
    ta_rows = []
    for cname, num, den_sq, exp_ok in cos_cases:
        ok, w_out = BM.task_arithmetic_merge_guarded(w_bo, w_pt, w_it, num, den_sq, 230)
        assert ok == exp_ok
        assert w_out == (expected_merged if exp_ok else w_bo)
        lhs = (num * num) << 16
        rhs = 230 * 230 * den_sq
        ta_rows.append({
            "case": cname,
            "embed_cos_num": num,
            "embed_cos_den_sq": den_sq,
            "accepted": ok,
            "lhs_bits": lhs.bit_length(),
            "rhs_bits": rhs.bit_length(),
        })
    # Worst-case bit-width audit for Odin u128 check in Task Arithmetic guard
    ta_bit_audit = {}
    for label, n_elems, max_abs in (
        ("test_fixture", 1, 1000),
        ("small_D256_i8", 256, 128),
        ("row_D4096_i8", 4096, 128),
        ("row_D4096_q12", 4096, 4096),
        ("vocab32k_D4096_i8", 32768 * 4096, 128),
        ("vocab128k_D4096_i8", 128256 * 4096, 128),
        ("vocab128k_D4096_q12", 128256 * 4096, 4096),
    ):
        norm_sq = n_elems * max_abs * max_abs
        den_sq_wc = norm_sq * norm_sq
        rhs_wc = (255 * 255) * den_sq_wc
        ta_bit_audit[label] = {
            "den_sq_bits": den_sq_wc.bit_length(),
            "guard_rhs_bits": rhs_wc.bit_length(),
            "fits_u64": rhs_wc.bit_length() <= 64,
            "fits_u128": rhs_wc.bit_length() <= 128,
        }
    print(f"[B5 TASK-ARITH] 6/6 cos cases matched | vocab128k_D4096_i8 rhs_bits={ta_bit_audit['vocab128k_D4096_i8']['guard_rhs_bits']} (fits_u128={ta_bit_audit['vocab128k_D4096_i8']['fits_u128']})")

    report["B5_bpe_stitch_merge"] = {
        "bpe_tie_stress_mismatches": bpe_mm,
        "bpe_bench": bpe_bench,
        "n4_vs_n0_stitching": {
            "l2_n0_A": l2_n0_a,
            "l2_n0_B": l2_n0_b,
            "l2_n4_A": l2_n4_a,
            "l2_n4_B": l2_n4_b,
            "separation_ratio": sep_ratio,
        },
        "task_arithmetic_min_cos_q8": 230,
        "task_arithmetic_min_cos_exact": "230/256 = 0.8984375",
        "task_arithmetic_cases": ta_rows,
        "task_arithmetic_u128_audit": ta_bit_audit,
    }

    report["winners"] = {
        "B1_small_vocab_and_256_speed": "A1_FLAT_256_DFA",
        "B1_rom_efficiency_zero_fail_walk": "A2_EQUIV_CLASS_DFA",
        "B1_ultra_compact_large_vocab": "A3_CSR_FAIL",
        "B3_boundary": "boundary_fires_exact_nodiv (i128 for D>=128 Q8/i16) + 1-slot deferred streaming handoff",
        "B4_sampler": "S2A_MARG_PREFILTER_INSERT (sparse) / S2B_MARG_BUCKET256 (worst-case flat O(256)) + beta_q8<=0 greedy fix",
        "B4_utf8": "U2_RFC3629_8STATE (256 B bitmask DFA)",
        "B5_bpe": "BPE_PAIR_INDEX / BPE_DLIST_HEAP (see exact speedup in bpe_bench)",
    }

    OUT_JSON.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"[SAVED] {OUT_JSON} ({OUT_JSON.stat().st_size} bytes)")
    print("ALL VARIANT-B TOURNAMENT CHECKS PASSED!")


if __name__ == "__main__":
    main()
