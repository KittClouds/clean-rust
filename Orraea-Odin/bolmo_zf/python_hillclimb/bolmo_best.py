"""
BOLMO-ZF (Tile 11) — Unified Winning Reference (Python, Zero-Float / Zero-Div)
Combines verified winners from:
  - VARIANT-A-MLSTM-LOG.json (`M4B_TIGHT_64B_Q14`: P1 64B + R5 32B + V5/L5 64B = 160B ROM)
  - VARIANT-B-CODEC-AHO.json (`A2_EQUIV_CLASS_DFA`, 1-slot `pending_k` streaming,
    `S2B_MARG_BUCKET256` w/ `beta_q8<=0` fix, `U2_RFC3629_8STATE` 256B, `BPE_DLIST_HEAP`,
    `n=4` stitching proof, `u128` guarded Task Arithmetic)
"""

import ast
import heapq
import json
import math
import random
from collections import deque
from pathlib import Path


def verify_ast_strict() -> tuple[int, int]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "BolmoBestKernels")
    fh = dh = 0
    for node in ast.walk(cls):
        if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
            fh += 1
        elif isinstance(node, ast.Name) and node.id in ("float", "math"):
            fh += 1
        elif isinstance(node, (ast.Div, ast.FloorDiv, ast.Mod)):
            dh += 1
    return fh, dh


class BolmoBestKernels:
    """Pure zero-float, zero-division winning Tile 11 runtime kernels."""

    MASK64 = 0xFFFF_FFFF_FFFF_FFFF
    LOG2E_Q12 = 5909
    SOFTCAP15_B2_Q12 = 88639
    TWO_OVER_15_Q16 = 8738

    # P1: Exact-midpoint-rounded 16-seg pow2_neg_q16 (strictly u16, 64 B!)
    P1_BASE_Q16 = (
        65528, 62750, 60090, 57542, 55103, 52766, 50529, 48387,
        46336, 44371, 42490, 40689, 38963, 37312, 35730, 34215,
    )
    P1_NSLOPE_Q16 = (
        2778, 2660, 2548, 2440, 2337, 2237, 2142, 2052,
        1965, 1881, 1802, 1726, 1651, 1583, 1516, 1451,
    )
    # R5: 16-entry Q16 reciprocal LUT (strictly u16, 32 B!)
    RCP_LUT_16_Q16 = (
        63550, 59919, 56680, 53773, 51150, 48771, 46603, 44620,
        42799, 41121, 39569, 38130, 36792, 35545, 34380, 33288,
    )
    # V5: 16-entry base+slope log2(1+f) in Q16 (strictly u16, 64 B! Replaces LOG2_1P_Q12 too!)
    LOG2_BASE_16_Q16 = (
        22, 5751, 11153, 16264, 21112, 25724, 30121, 34323,
        38346, 42205, 45912, 49480, 52918, 56235, 59440, 62540,
    )
    LOG2_SLOPE_16_Q16 = (
        5732, 5405, 5113, 4850, 4613, 4398, 4203, 4024,
        3860, 3708, 3569, 3439, 3318, 3206, 3101, 3002,
    )

    @staticmethod
    def rshift_sym(val: int, sh: int) -> int:
        if sh <= 0:
            return val
        h = 1 << (sh - 1)
        if val >= 0:
            return (val + h) >> sh
        return -((-val + h) >> sh)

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
        mant = BolmoBestKernels.P1_BASE_Q16[idx] - (
            (BolmoBestKernels.P1_NSLOPE_Q16[idx] * rem + 128) >> 8
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def rcp_u64_q16(val: int) -> tuple[int, int]:
        if val <= 0:
            return 65536, 16
        e = val.bit_length() - 1
        if e <= 16:
            u_q16 = val << (16 - e)
        else:
            u_q16 = (val + (1 << (e - 17))) >> (e - 16)
        idx = (u_q16 - 65536) >> 12
        if idx > 15:
            idx = 15
        y = BolmoBestKernels.RCP_LUT_16_Q16[idx]
        for _ in range(2):
            uy = (u_q16 * y + 32768) >> 16
            y = (y * (131072 - uy) + 32768) >> 16
        return y, e + 16

    @staticmethod
    def log2_pos_q12(val: int) -> int:
        if val <= 1:
            return 0
        e = val.bit_length() - 1
        if e <= 12:
            u = val << (12 - e)
        else:
            u = (val + (1 << (e - 13))) >> (e - 12)
        f = u - 4096
        if f >= 4096:
            e += 1
            f = 0
        if f == 0:
            return e << 12
        idx = f >> 8
        rem = f & 255
        frac_q16 = BolmoBestKernels.LOG2_BASE_16_Q16[idx] + (
            (BolmoBestKernels.LOG2_SLOPE_16_Q16[idx] * rem + 128) >> 8
        )
        return (e << 12) + ((frac_q16 + 8) >> 4)

    @staticmethod
    def sigmoid_b2_q16(x_b2_q12: int) -> int:
        if x_b2_q12 >= 0:
            denom = 65536 + BolmoBestKernels.pow2_neg_q16(x_b2_q12)
            y, sh = BolmoBestKernels.rcp_u64_q16(denom)
            s = sh - 16
            return (65536 * y + (1 << (s - 1))) >> s
        return 65536 - BolmoBestKernels.sigmoid_b2_q16(-x_b2_q12)

    @staticmethod
    def softcap_15_b2_q12(x_b2_q12: int) -> int:
        if x_b2_q12 >= 0:
            two_u = (x_b2_q12 * BolmoBestKernels.TWO_OVER_15_Q16 + 32768) >> 16
            t_q16 = (BolmoBestKernels.sigmoid_b2_q16(two_u) << 1) - 65536
            return (BolmoBestKernels.SOFTCAP15_B2_Q12 * t_q16 + 32768) >> 16
        return -BolmoBestKernels.softcap_15_b2_q12(-x_b2_q12)

    @staticmethod
    def log2_sigmoid_b2_q12(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        sp = BolmoBestKernels.log2_pos_q12(65536 + BolmoBestKernels.pow2_neg_q16(ax)) - (16 << 12)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def splitmix64_next(state: int) -> tuple[int, int]:
        m = BolmoBestKernels.MASK64
        s = (state + 0x9E3779B97F4A7C15) & m
        z = s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & m
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & m
        z = (z ^ (z >> 31)) & m
        return z, s

    @staticmethod
    def u64_mod_nodiv_2p64(bound: int) -> int:
        if bound <= 1:
            return 0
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
        m64 = BolmoBestKernels.MASK64
        r, state = BolmoBestKernels.splitmix64_next(state)
        prod = r * bound
        lo = prod & m64
        if lo < bound:
            thresh = BolmoBestKernels.u64_mod_nodiv_2p64(bound)
            while lo < thresh:
                r, state = BolmoBestKernels.splitmix64_next(state)
                prod = r * bound
                lo = prod & m64
        return prod >> 64, state

    @staticmethod
    def aho_equiv_step(
        state: int, byte_val: int, byte_cls: list[int], trans: list[int], k_cls: int, best_tok: list[int]
    ) -> tuple[int, int]:
        cls = byte_cls[byte_val]
        st = trans[state * k_cls + cls]
        return st, best_tok[st]

    @staticmethod
    def mlstm_step_q14(
        q_q8: list[int],
        k_scaled_q8: list[int],
        v_q8: list[int],
        i_pre_b2_q12: int,
        f_pre_b2_q12: int,
        o_pre_b2_q12: int,
        C_q16: list[list[int]],
        n_q16: list[int],
        m_b2_q12: int,
        is_first: bool,
    ) -> tuple[list[int], int]:
        D = len(q_q8)
        i_b2 = BolmoBestKernels.softcap_15_b2_q12(i_pre_b2_q12)
        f_b2 = BolmoBestKernels.log2_sigmoid_b2_q12(BolmoBestKernels.softcap_15_b2_q12(f_pre_b2_q12))
        o_q16 = BolmoBestKernels.sigmoid_b2_q16(o_pre_b2_q12)

        if is_first:
            m_new = i_b2
            f_til = 0
            i_til = 65536
        else:
            fm = f_b2 + m_b2_q12
            m_new = fm if fm >= i_b2 else i_b2
            f_til = BolmoBestKernels.pow2_neg_q16(m_new - fm)
            i_til = BolmoBestKernels.pow2_neg_q16(m_new - i_b2)

        for r in range(D):
            n_q16[r] = (
                BolmoBestKernels.rshift_sym(f_til * n_q16[r], 16)
                + BolmoBestKernels.rshift_sym(i_til * k_scaled_q8[r], 8)
            )
            vr = v_q8[r]
            row = C_q16[r]
            for c in range(D):
                row[c] = (
                    BolmoBestKernels.rshift_sym(f_til * row[c], 16)
                    + BolmoBestKernels.rshift_sym(i_til * (vr * k_scaled_q8[c]), 16)
                )

        nq_acc = 0
        for c in range(D):
            nq_acc += n_q16[c] * q_q8[c]
        nq_q16 = BolmoBestKernels.rshift_sym(nq_acc, 8)
        abs_nq = -nq_q16 if nq_q16 < 0 else nq_q16

        if m_new >= 0:
            floor_q16 = 65536
        else:
            neg_m = -m_new
            qi = neg_m >> 12
            fr = neg_m & 4095
            if qi >= 24:
                floor_q16 = 1 << 40
            elif fr == 0:
                floor_q16 = 65536 << qi
            else:
                floor_q16 = BolmoBestKernels.pow2_neg_q16(4096 - fr) << (qi + 1)

        denom_q16 = abs_nq if abs_nq >= floor_q16 else floor_q16
        rcp_y, rcp_sh = BolmoBestKernels.rcp_u64_q16(denom_q16)

        h_q14 = [0] * D
        for r in range(D):
            cq_acc = 0
            row = C_q16[r]
            for c in range(D):
                cq_acc += row[c] * q_q8[c]
            cq_q16 = BolmoBestKernels.rshift_sym(cq_acc, 8)
            prod = cq_q16 * rcp_y
            if rcp_sh >= 16:
                ratio_q16 = BolmoBestKernels.rshift_sym(prod, rcp_sh - 16)
            else:
                ratio_q16 = prod << (16 - rcp_sh)
            h_q14[r] = BolmoBestKernels.rshift_sym(o_q16 * ratio_q16, 18)
        return h_q14, m_new

    @staticmethod
    def boundary_fires_exact_nodiv(u: list[int], v: list[int], tau_q8: int) -> bool:
        d = nu = nv = 0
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
        if d >= 0:
            return False
        return ((d * d) << 16) > ((tau_q8 * tau_q8) * nu * nv)

    @staticmethod
    def boundary_stream_chunk(
        q_chunk: list[list[int]],
        k_chunk: list[list[int]],
        tau_q8: int,
        max_patch_len: int,
        pending_k: list[int],
        has_pending: bool,
        cur_len: int,
        is_final: bool,
    ) -> tuple[list[int], list[int], bool, int]:
        out: list[int] = []
        for t in range(len(k_chunk)):
            if has_pending:
                cur_len += 1
                fire = (cur_len >= max_patch_len) or BolmoBestKernels.boundary_fires_exact_nodiv(
                    q_chunk[t], pending_k, tau_q8
                )
                out.append(1 if fire else 0)
                if fire:
                    cur_len = 0
            pending_k = k_chunk[t]
            has_pending = True
        if is_final and has_pending:
            cur_len += 1
            out.append(1 if cur_len >= max_patch_len else 0)
            if cur_len >= max_patch_len:
                cur_len = 0
            has_pending = False
        return out, pending_k, has_pending, cur_len

    @staticmethod
    def utf8_next_state(st: int, b: int) -> int:
        if st == 0:
            if b <= 0x7F: return 0
            if b <= 0xDF: return 1
            if b == 0xE0: return 3
            if b == 0xED: return 4
            if b <= 0xEF: return 2
            if b == 0xF0: return 6
            if b == 0xF4: return 7
            return 5
        if st == 1:
            return 0
        if st == 2 or st == 3 or st == 4:
            return 1
        return 2

    @staticmethod
    def sample_fused_512_bucket256(
        logits_512_q12: list[int],
        utf8_allow_4xu64: list[int],
        top_p_q16: int,
        min_p_q16: int,
        beta_q8: int,
        rng_state: int,
    ) -> tuple[int, int, int]:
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
                    z_max = z0; z_max_b = b; z_max_c = 0
            if z1 >= z_max:
                if z1 > z_max or (b > z_max_b) or (b == z_max_b and z1 > z0):
                    z_max = z1; z_max_b = b; z_max_c = 1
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
            s0 = (z_max - logits_512_q12[b]) * beta_q8
            d0 = max_delta if s0 >= max_scaled else ((s0 + 128) >> 8)
            w0 = BolmoBestKernels.pow2_neg_q16(d0)
            s1 = (z_max - logits_512_q12[b + 256]) * beta_q8
            d1 = max_delta if s1 >= max_scaled else ((s1 + 128) >> 8)
            w1 = BolmoBestKernels.pow2_neg_q16(d1)
            w0_arr[b] = w0; w1_arr[b] = w1
            wb = w0 + w1
            if wb > 0:
                wb_arr[b] = wb
                active_cnt += 1
                if wb >= max_wb:
                    max_wb = wb; best_b = b
        if active_cnt == 1 or top_p_q16 <= 0 or min_p_q16 >= 65536:
            return best_b, (1 if w1_arr[best_b] > w0_arr[best_b] else 0), rng_state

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
        cut_mass = ((running * top_p_q16 + 32768) >> 16) if top_p_q16 < 65536 else running
        acc = 0
        kept: list[tuple[int, int]] = []
        for bk in range(top_bkt, -1, -1):
            bs = bucket_sum[bk]
            if bs == 0:
                continue
            if acc + bs < cut_mass:
                for b in bucket_items[bk]:
                    kept.append((wb_arr[b], b))
                acc += bs
            else:
                bkt_cands = [(wb_arr[b], b) for b in bucket_items[bk]]
                bkt_cands.sort(reverse=True)
                for wb, b in bkt_cands:
                    kept.append((wb, b))
                    acc += wb
                    if acc >= cut_mass:
                        break
                break
        kept.sort(reverse=True)
        prefix: list[int] = []
        bytes_kept: list[int] = []
        tot = 0
        for wb, b in kept:
            tot += wb
            prefix.append(tot)
            bytes_kept.append(b)
        u, rng_state = BolmoBestKernels.sample_uniform_lemire_nodiv(rng_state, prefix[len(prefix) - 1])
        lo, hi = 0, len(prefix) - 1
        while lo < hi:
            mid = (lo + hi) >> 1
            if prefix[mid] <= u:
                lo = mid + 1
            else:
                hi = mid
        b_star = bytes_kept[lo]
        ub, rng_state = BolmoBestKernels.sample_uniform_lemire_nodiv(rng_state, w0_arr[b_star] + w1_arr[b_star])
        return b_star, (1 if ub < w1_arr[b_star] else 0), rng_state

    @staticmethod
    def patch_log2_prob_q12(step_logits_512_q12: list[list[int]], patch_bytes: list[int]) -> int:
        m = len(patch_bytes)
        total = 0
        for j in range(m):
            logits = step_logits_512_q12[j]
            sym = patch_bytes[j] + (256 if j == m - 1 else 0)
            z_max = logits[0]
            for z in logits[1:]:
                if z > z_max:
                    z_max = z
            z_sum_q16 = 0
            for z in logits:
                z_sum_q16 += BolmoBestKernels.pow2_neg_q16(z_max - z)
            total += (logits[sym] - z_max) - (BolmoBestKernels.log2_pos_q12(z_sum_q16) - (16 << 12))
        return total

    @staticmethod
    def bpe_dlist_heap(
        subword_ids: list[int], subword_lens: list[int], target_bpp_q4: int
    ) -> tuple[list[int], int]:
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
                        del counts[old_l]; del pair_pos[old_l]
                    else:
                        counts[old_l] = nc; dirty.append(old_l)
                nc_m = counts[best_pair] - 1
                if nc_m == 0:
                    del counts[best_pair]
                else:
                    counts[best_pair] = nc_m
                if nv != -1:
                    old_r = (pb, sym[nv])
                    nc = counts[old_r] - 1
                    if nc == 0:
                        del counts[old_r]; del pair_pos[old_r]
                    else:
                        counts[old_r] = nc; dirty.append(old_r)
                sym[u] = new_s
                blen[u] += blen[v]
                alive[v] = False
                nxt[u] = nv
                if nv != -1:
                    prv[nv] = u
                num_patches -= 1
                if pu != -1:
                    np_l = (sym[pu], new_s)
                    counts[np_l] = counts.get(np_l, 0) + 1
                    lst = pair_pos.get(np_l)
                    if lst is None: pair_pos[np_l] = [pu]
                    else: lst.append(pu)
                    dirty.append(np_l)
                if nv != -1:
                    np_r = (new_s, sym[nv])
                    counts[np_r] = counts.get(np_r, 0) + 1
                    lst = pair_pos.get(np_r)
                    if lst is None: pair_pos[np_r] = [u]
                    else: lst.append(u)
                    dirty.append(np_r)
            pair_pos.pop(best_pair, None)
            seen: set[tuple[int, int]] = set()
            for dp in dirty:
                if dp in seen: continue
                seen.add(dp)
                cc = counts.get(dp, 0)
                if cc > 0:
                    pl = pair_pos[dp]
                    da, db = dp
                    while pl:
                        u = pl[-1]
                        if alive[u] and sym[u] == da:
                            v = nxt[u]
                            if v != -1 and alive[v] and sym[v] == db:
                                break
                        pl.pop()
                    heapq.heappush(heap, (-cc, pl[-1], dp))
        bounds = []
        pos = -1
        cur = 0
        while cur != -1:
            pos += blen[cur]
            bounds.append(pos)
            cur = nxt[cur]
        return bounds, num_patches

    @staticmethod
    def task_arithmetic_merge_guarded(
        w_bolmo: list[int], w_pt: list[int], w_it: list[int],
        embed_cos_num: int, embed_cos_den_sq: int, min_cos_q8: int,
    ) -> tuple[bool, list[int]]:
        if embed_cos_num <= 0 or ((embed_cos_num * embed_cos_num) << 16) < (min_cos_q8 * min_cos_q8 * embed_cos_den_sq):
            return False, w_bolmo[:]
        return True, [b + (it - pt) for b, pt, it in zip(w_bolmo, w_pt, w_it)]


def build_aho_equiv_dfa(subwords: list[bytes]) -> tuple[list[int], list[int], int, list[int], int]:
    nxt: list[dict[int, int]] = [{}]
    fail = [0]; best_tok = [-1]; best_len = [0]
    for tid, sw in enumerate(subwords):
        st = 0
        for b in sw:
            nx = nxt[st].get(b)
            if nx is None:
                nx = len(nxt); nxt[st][b] = nx
                nxt.append({}); fail.append(0); best_tok.append(-1); best_len.append(0)
            st = nx
        if len(sw) > best_len[st]:
            best_tok[st] = tid; best_len[st] = len(sw)
    q = deque()
    for _, nx in nxt[0].items():
        fail[nx] = 0; q.append(nx)
    while q:
        u = q.popleft()
        for b, v in nxt[u].items():
            f = fail[u]
            while f != 0 and b not in nxt[f]:
                f = fail[f]
            fail[v] = nxt[f].get(b, 0)
            if best_len[fail[v]] > best_len[v]:
                best_tok[v] = best_tok[fail[v]]; best_len[v] = best_len[fail[v]]
            q.append(v)
    n_st = len(nxt)
    flat = [0] * (n_st * 256)
    for u in range(n_st):
        for b in range(256):
            f = u
            while f != 0 and b not in nxt[f]:
                f = fail[f]
            flat[u * 256 + b] = nxt[f].get(b, 0)
    col_map: dict[tuple[int, ...], int] = {}
    byte_cls = [0] * 256
    cols: list[tuple[int, ...]] = []
    for b in range(256):
        sig = tuple(flat[u * 256 + b] for u in range(n_st))
        c = col_map.get(sig)
        if c is None:
            c = len(cols); col_map[sig] = c; cols.append(sig)
        byte_cls[b] = c
    k_cls = len(cols)
    trans = [0] * (n_st * k_cls)
    for c in range(k_cls):
        col = cols[c]
        for u in range(n_st):
            trans[u * k_cls + c] = col[u]
    return byte_cls, trans, k_cls, best_tok, n_st


def build_rfc3629_utf8_masks() -> list[list[int]]:
    masks = [[0, 0, 0, 0] for _ in range(8)]
    def allow(st: int, lo: int, hi: int) -> None:
        for b in range(lo, hi + 1):
            masks[st][b >> 6] |= 1 << (b & 63)
    allow(0, 0x00, 0x7F); allow(0, 0xC2, 0xF4)
    allow(1, 0x80, 0xBF); allow(2, 0x80, 0xBF)
    allow(3, 0xA0, 0xBF); allow(4, 0x80, 0x9F)
    allow(5, 0x80, 0xBF); allow(6, 0x90, 0xBF)
    allow(7, 0x80, 0x8F)
    return masks


def main() -> None:
    fh, dh = verify_ast_strict()
    assert fh == 0 and dh == 0
    B = BolmoBestKernels
    rng = random.Random(20261222)

    # B1: A2_EQUIV_CLASS_DFA w/ real UTF-8!
    vocab = [
        b" ", b"the", b" the", b"flower", b"bed", b"flowerbed", b"flowers", b"low", b"er",
        b"Hello", b" Hello", b"World", b"Wor", b"!", b"ing", b"ed", b"un", b"lock",
        "é".encode("utf-8"), "café".encode("utf-8"), "東京".encode("utf-8"), "🦊".encode("utf-8"),
        b"def ", b"return ",
    ]
    byte_cls, trans, k_cls, best_tok, n_st = build_aho_equiv_dfa(vocab)
    corpus = [
        " Hello World! Hello Wor! the flowerbed and the flowers in café 東京 🦊!".encode("utf-8"),
        b"def unlock(flowerbed): return unlocked flowers!",
    ] + [bytes(rng.choice(b" abcdeflowrH!ed\xc3\xa9") for _ in range(64)) for _ in range(50)]
    ac_mm = tot_b = 0
    for s in corpus:
        st = 0
        for i, bv in enumerate(s):
            st, got_id = B.aho_equiv_step(st, bv, byte_cls, trans, k_cls, best_tok)
            pref = s[:i + 1]
            bid, bl = -1, 0
            for tid, sw in enumerate(vocab):
                if pref.endswith(sw) and len(sw) > bl:
                    bl, bid = len(sw), tid
            if got_id != bid:
                ac_mm += 1
            tot_b += 1
    assert ac_mm == 0

    # B2: M4B_TIGHT_64B_Q14 vs Kernel-Only FP64 (T=512, D=16)
    D, T = 16, 512
    Q_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    K_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    V_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    Ip = [rng.randint(-12, 14) for _ in range(T)]
    Fp = [rng.randint(-2, 6) for _ in range(T)]
    Op = [rng.randint(-4, 4) for _ in range(T)]
    C_fp = [[0.0]*D for _ in range(D)]; n_fp = [0.0]*D; m_fp = 0.0
    C_zf = [[0]*D for _ in range(D)]; n_zf = [0]*D; m_zf = 0
    cos_list = []; max_e = 0.0
    for t in range(T):
        ks = [B.rshift_sym(x, 2) for x in K_s[t]]
        qf = [x/256.0 for x in Q_s[t]]; kf = [x/256.0 for x in ks]; vf = [x/256.0 for x in V_s[t]]
        it = 15.0 * math.tanh(Ip[t]/15.0)
        ft = math.log(1.0 / (1.0 + math.exp(-15.0 * math.tanh(Fp[t]/15.0))))
        ot = 1.0 / (1.0 + math.exp(-Op[t]))
        mn = max(ft + m_fp, it) if t > 0 else it
        ftil = math.exp(ft + m_fp - mn) if t > 0 else 0.0; itil = math.exp(it - mn)
        for r in range(D):
            n_fp[r] = ftil * n_fp[r] + itil * kf[r]
            for c in range(D): C_fp[r][c] = ftil * C_fp[r][c] + itil * vf[r] * kf[c]
        m_fp = mn
        den = max(abs(sum(n_fp[c]*qf[c] for c in range(D))), math.exp(-m_fp), 1.0)
        hf = [ot * (sum(C_fp[r][c]*qf[c] for c in range(D)) / den) for r in range(D)]
        hz_q14, m_zf = B.mlstm_step_q14(
            Q_s[t], ks, V_s[t], Ip[t]*B.LOG2E_Q12, Fp[t]*B.LOG2E_Q12, Op[t]*B.LOG2E_Q12,
            C_zf, n_zf, m_zf, t == 0,
        )
        hz = [x / 16384.0 for x in hz_q14]
        na = math.sqrt(sum(x*x for x in hf)); nb = math.sqrt(sum(x*x for x in hz))
        if na > 1e-2 and nb > 1e-2:
            cos_list.append(sum(x*y for x, y in zip(hf, hz)) / (na * nb))
        max_e = max(max_e, max(abs(a - b) for a, b in zip(hf, hz)))

    # B3: Zero-sqrt boundary + 1-slot streaming handoff
    b3_mm = 0
    for tau_q8 in (-204, -128, 0, 128, 204):
        tau_f = tau_q8 / 256.0
        for _ in range(2000):
            u = [rng.randint(-128, 128) for _ in range(16)]
            v = [rng.randint(-128, 128) for _ in range(16)]
            got = B.boundary_fires_exact_nodiv(u, v, tau_q8)
            nu = sum(a*a for a in u); nv = sum(b*b for b in v)
            ref = True if (nu == 0 or nv == 0) else ((sum(a*b for a, b in zip(u, v)) / math.sqrt(nu * nv)) < tau_f)
            if got != ref:
                b3_mm += 1
    assert b3_mm == 0
    ks30 = [[100, 0] for _ in range(30)]; qs30 = [[100, 0] for _ in range(30)]
    qs30[10] = [-100, 0]; qs30[22] = [-100, 0]
    full30, _, _, _ = B.boundary_stream_chunk(qs30, ks30, 0, 8, [], False, 0, True)
    c0, pk, hp, cl = B.boundary_stream_chunk(qs30[:10], ks30[:10], 0, 8, [], False, 0, False)
    c1, pk, hp, cl = B.boundary_stream_chunk(qs30[10:20], ks30[10:20], 0, 8, pk, hp, cl, False)
    c2, _, _, _ = B.boundary_stream_chunk(qs30[20:], ks30[20:], 0, 8, pk, hp, cl, True)
    assert c0 + c1 + c2 == full30

    # B4: Split-mass + beta=0 fix + RFC-3629
    l512 = [-(20 << 12)] * 512
    probs_true = {ord('s'): 0.30, ord('s')+256: 0.30, ord('t'): 0.05, ord('t')+256: 0.35}
    for sym, p in probs_true.items():
        l512[sym] = int(round(math.log2(p) * 4096.0))
    bg, _, _ = B.sample_fused_512_bucket256(l512, [B.MASK64]*4, 0, 0, 256, 1)
    bz, cz, _ = B.sample_fused_512_bucket256(l512, [B.MASK64]*4, 65536, 0, 0, 1)
    assert chr(bg) == 's' and chr(bz) == 't' and cz == 1
    st = 0x123456789ABCDEF0; cnt_j = {sym: 0 for sym in probs_true}
    for _ in range(10000):
        bv, cv, st = B.sample_fused_512_bucket256(l512, [B.MASK64]*4, 65536, 0, 256, st)
        cnt_j[bv + (256 if cv else 0)] += 1
    tv_bp = 5000.0 * sum(abs(cnt_j[sym]/10000.0 - p) for sym, p in probs_true.items())
    masks = build_rfc3629_utf8_masks()
    utf8_errs = 0
    for _ in range(2000):
        u_st = 0; buf = bytearray()
        for step in range(48):
            if step >= 44 and u_st == 0: break
            allowed = [b for b in range(256) if (masks[u_st][b >> 6] >> (b & 63)) & 1]
            b = rng.choice(allowed); buf.append(b); u_st = B.utf8_next_state(u_st, b)
        while u_st != 0:
            allowed = [b for b in range(256) if (masks[u_st][b >> 6] >> (b & 63)) & 1]
            b = rng.choice(allowed); buf.append(b); u_st = B.utf8_next_state(u_st, b)
        try: buf.decode("utf-8", errors="strict")
        except UnicodeDecodeError: utf8_errs += 1
    assert utf8_errs == 0

    # B5: Patch log2 + BPE_DLIST_HEAP + Task Arithmetic
    patch = list(b"hello")
    step_l = [[rng.randint(-6*4096, 2*4096) for _ in range(512)] for _ in range(len(patch))]
    got_l2 = B.patch_log2_prob_q12(step_l, patch) / 4096.0
    ref_l2 = sum(
        (step_l[j][bv + (256 if j == len(patch)-1 else 0)] / 4096.0)
        - (max(z/4096.0 for z in step_l[j]) + math.log2(sum(2.0**(z/4096.0 - max(w/4096.0 for w in step_l[j])) for z in step_l[j])))
        for j, bv in enumerate(patch)
    )
    toks = [rng.randrange(12) for _ in range(256)]; lens = [3 + (t & 3) for t in toks]
    _, np_66 = B.bpe_dlist_heap(toks, lens, int(round(6.6 * 16)))
    _, np_10 = B.bpe_dlist_heap(toks, lens, int(round(10.0 * 16)))
    ok_r, wm = B.task_arithmetic_merge_guarded([11, -19], [10, -20], [14, -18], 990, 1000000, 230)
    ok_n, wk = B.task_arithmetic_merge_guarded([11, -19], [10, -20], [14, -18], 600, 1000000, 230)
    assert ok_r and wm == [15, -17] and (not ok_n) and wk == [11, -19]

    summary = {
        "ast_hygiene": {"zero_float": fh, "zero_div": dh},
        "rom_bytes": {"pow2_p1": 64, "rcp_r5": 32, "log2_v5": 64, "utf8_rfc3629": 256, "scalar_total": 416, "aho_vocab24_equiv": 256 + n_st * k_cls * 2 + n_st * 2},
        "b1_aho": {"states": n_st, "k_cls": k_cls, "mismatches": ac_mm, "bytes_tested": tot_b},
        "b2_mlstm_q14_kernel_fp64": {"mean_cos": round(sum(cos_list)/len(cos_list), 6), "min_cos": round(min(cos_list), 6), "max_abs_err": round(max_e, 6)},
        "b3_boundary": {"mm_10k": b3_mm, "stream_3chunk_exact": True},
        "b4_codec": {"split_mass_greedy": chr(bg), "beta0_greedy": chr(bz), "joint_tv_bp": round(tv_bp, 1), "utf8_errs_2000": utf8_errs},
        "b5_byteify": {
            "patch_log2_err_bits": round(abs(got_l2 - ref_l2), 6),
            "bpe_66_bpp": round(sum(lens)/np_66, 2),
            "bpe_100_bpp": round(sum(lens)/np_10, 2),
            "task_arith_resettable": ok_r,
            "task_arith_drifted": ok_n,
        },
        "aho_fixture_vocab24": {
            "byte_cls": byte_cls,
            "k_cls": k_cls,
            "n_st": n_st,
            "best_tok": best_tok,
            "trans": trans,
        },
    }
    out = Path(__file__).with_name("BOLMO-BEST-PYTHON.json")
    out.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"[HYGIENE] BolmoBestKernels: zero_float={fh} | zero_div={dh}")
    print(f"[B1] A2_EQUIV_CLASS_DFA (real UTF-8, states={n_st}, K={k_cls}): mm={ac_mm}/{tot_b}")
    print(f"[B2] M4B_TIGHT_64B_Q14 vs Kernel-FP64: mean_cos={summary['b2_mlstm_q14_kernel_fp64']['mean_cos']:.6f} | min_cos={summary['b2_mlstm_q14_kernel_fp64']['min_cos']:.6f} | max|err|={summary['b2_mlstm_q14_kernel_fp64']['max_abs_err']:.6f}")
    print(f"[B3] 0-sqrt mm={b3_mm}/10000 | 3-chunk pending_k exact=True")
    print(f"[B4] S2B marg='{chr(bg)}' beta0='{chr(bz)}' | TV={tv_bp:.1f} bp | UTF-8 errs={utf8_errs}/2000")
    print(f"[B5] Patch log2 err={summary['b5_byteify']['patch_log2_err_bits']:.6f} b | BPE {summary['b5_byteify']['bpe_66_bpp']} / {summary['b5_byteify']['bpe_100_bpp']} B/patch | TaskArith {ok_r}/{ok_n}")
    print("BOLMO_BEST_OK")


if __name__ == "__main__":
    main()
