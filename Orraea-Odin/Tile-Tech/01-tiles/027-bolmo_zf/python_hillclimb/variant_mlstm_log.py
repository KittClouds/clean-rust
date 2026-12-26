"""
Tile 11 (BOLMO-ZF) Subagent A: Python Perfection Tournament
Covers:
  1. log2_pos_q12_nodiv tournament (V0..V5 + pow2 error isolation)
  2. rcp_u32 tournament (R1..R5 + exact-input R6/R7 ceiling check)
  3. pow2_neg_q16 + sigmoid_b2_q16 + softcap_15_b2_q12 + log2_sigmoid_b2_q12
  4. mLSTM_ZF tournament (M0..M5 + M_NEG_NOCLAMP + M_NEG_NOFLOOR1 + signed bit-width audit)

Every runtime kernel class is strictly AST-verified:
  zero float literals, zero `float` references, zero `/`, `//`, `%`.
"""

import ast
import json
import math
import random
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent
OUT_JSON = OUT_DIR / "VARIANT-A-MLSTM-LOG.json"

RUNTIME_KERNEL_CLASSES = (
    "BolmoZeroFloatKernels",
    "Log2PosVariants",
    "RcpVariants",
    "Pow2AndActVariants",
    "MLstmVariants",
)


def verify_all_runtime_kernels_strict() -> dict[str, dict[str, int]]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    found = {
        n.name: n for n in tree.body if isinstance(n, ast.ClassDef) and n.name in RUNTIME_KERNEL_CLASSES
    }
    report: dict[str, dict[str, int]] = {}
    for name in RUNTIME_KERNEL_CLASSES:
        if name not in found:
            raise AssertionError(f"Missing runtime kernel class: {name}")
        cls = found[name]
        f_hits = d_hits = m_hits = 0
        for node in ast.walk(cls):
            if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
                f_hits += 1
            elif isinstance(node, ast.Name) and node.id == "float":
                f_hits += 1
            elif isinstance(node, ast.Name) and node.id == "math":
                m_hits += 1
            elif isinstance(node, (ast.Div, ast.FloorDiv, ast.Mod)):
                d_hits += 1
        report[name] = {"zero_float": f_hits, "zero_div": d_hits, "math_refs": m_hits}
    return report


# ===========================================================================
# Runtime Kernel Class 0: Exact Spec Baseline (bolmo_zf_spec.txt lines 2379-2618)
# ===========================================================================
class BolmoZeroFloatKernels:
    MASK64 = 0xFFFF_FFFF_FFFF_FFFF
    LOG2E_Q12 = 5909
    SOFTCAP15_B2_Q12 = 88639
    TWO_OVER_15_Q16 = 8738

    POW2_BASE_Q16 = (
        65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
        46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
    )
    POW2_NSLOPE_Q16 = (
        2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
        1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
    )
    RCP_LUT_Q15 = (
        31775, 29959, 28340, 26887, 25575, 24385, 23302, 22310,
        21400, 20560, 19784, 19065, 18396, 17772, 17190, 16644,
    )
    LOG2_1P_Q12 = (
        4096, 3160, 2396, 1789, 1319, 962, 696, 501,
        358, 256, 182, 129, 92, 65, 46, 33, 23,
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
        mant = BolmoZeroFloatKernels.POW2_BASE_Q16[idx] - (
            (BolmoZeroFloatKernels.POW2_NSLOPE_Q16[idx] * rem + 128) >> 8
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def rcp_u32_q30_nodiv(val: int) -> tuple[int, int]:
        if val <= 0:
            return 32768, 15
        e = val.bit_length() - 1
        if e <= 15:
            u_q15 = val << (15 - e)
        else:
            u_q15 = (val + (1 << (e - 16))) >> (e - 15)
        idx = (u_q15 - 32768) >> 11
        if idx > 15:
            idx = 15
        y = BolmoZeroFloatKernels.RCP_LUT_Q15[idx]
        for _ in range(2):
            uy = (u_q15 * y + 16384) >> 15
            y = (y * (65536 - uy) + 16384) >> 15
        return y, e + 15

    @staticmethod
    def sigmoid_b2_q16(x_b2_q12: int) -> int:
        if x_b2_q12 >= 0:
            denom = 65536 + BolmoZeroFloatKernels.pow2_neg_q16(x_b2_q12)
            y, sh = BolmoZeroFloatKernels.rcp_u32_q30_nodiv(denom)
            s = sh - 16
            return (65536 * y + (1 << (s - 1))) >> s
        return 65536 - BolmoZeroFloatKernels.sigmoid_b2_q16(-x_b2_q12)

    @staticmethod
    def softcap_15_b2_q12(x_b2_q12: int) -> int:
        if x_b2_q12 >= 0:
            two_u = (x_b2_q12 * BolmoZeroFloatKernels.TWO_OVER_15_Q16 + 32768) >> 16
            t_q16 = (BolmoZeroFloatKernels.sigmoid_b2_q16(two_u) << 1) - 65536
            return (BolmoZeroFloatKernels.SOFTCAP15_B2_Q12 * t_q16 + 32768) >> 16
        return -BolmoZeroFloatKernels.softcap_15_b2_q12(-x_b2_q12)

    @staticmethod
    def log2_sigmoid_b2_q12(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        if ax >= (8 << 12):
            sp = 0
        else:
            idx = ax >> 11
            rem = ax & 2047
            b0 = BolmoZeroFloatKernels.LOG2_1P_Q12[idx]
            b1 = BolmoZeroFloatKernels.LOG2_1P_Q12[idx + 1]
            sp = b0 - (((b0 - b1) * rem + 1024) >> 11)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_pos_q12_nodiv(val: int) -> int:
        if val <= 1:
            return 0
        e = val.bit_length() - 1
        if e <= 12:
            u = val << (12 - e)
        else:
            u = (val + (1 << (e - 13))) >> (e - 12)
        f = u - 4096
        lin = 5909 - ((1813 * f + 2048) >> 12)
        frac_q12 = (f * lin + 2048) >> 12
        return (e << 12) + frac_q12

    @staticmethod
    def mlstm_step_zf(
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
        i_b2 = BolmoZeroFloatKernels.softcap_15_b2_q12(i_pre_b2_q12)
        f_b2 = BolmoZeroFloatKernels.log2_sigmoid_b2_q12(
            BolmoZeroFloatKernels.softcap_15_b2_q12(f_pre_b2_q12)
        )
        o_q16 = BolmoZeroFloatKernels.sigmoid_b2_q16(o_pre_b2_q12)

        if is_first:
            m_new = i_b2
            f_til = 0
            i_til = 65536
        else:
            fm = f_b2 + m_b2_q12
            m_new = fm if fm >= i_b2 else i_b2
            f_til = BolmoZeroFloatKernels.pow2_neg_q16(m_new - fm)
            i_til = BolmoZeroFloatKernels.pow2_neg_q16(m_new - i_b2)

        for r in range(D):
            n_q16[r] = (
                BolmoZeroFloatKernels.rshift_sym(f_til * n_q16[r], 16)
                + BolmoZeroFloatKernels.rshift_sym(i_til * k_scaled_q8[r], 8)
            )
            vr = v_q8[r]
            row = C_q16[r]
            for c in range(D):
                row[c] = (
                    BolmoZeroFloatKernels.rshift_sym(f_til * row[c], 16)
                    + BolmoZeroFloatKernels.rshift_sym(i_til * (vr * k_scaled_q8[c]), 16)
                )

        nq_acc = 0
        for c in range(D):
            nq_acc += n_q16[c] * q_q8[c]
        nq_q16 = BolmoZeroFloatKernels.rshift_sym(nq_acc, 8)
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
                floor_q16 = BolmoZeroFloatKernels.pow2_neg_q16(4096 - fr) << (qi + 1)

        denom_q16 = abs_nq if abs_nq >= floor_q16 else floor_q16
        rcp_y, rcp_sh = BolmoZeroFloatKernels.rcp_u32_q30_nodiv(denom_q16)

        h_q12 = [0] * D
        for r in range(D):
            cq_acc = 0
            row = C_q16[r]
            for c in range(D):
                cq_acc += row[c] * q_q8[c]
            cq_q16 = BolmoZeroFloatKernels.rshift_sym(cq_acc, 8)
            prod = cq_q16 * rcp_y
            if rcp_sh >= 16:
                ratio_q16 = BolmoZeroFloatKernels.rshift_sym(prod, rcp_sh - 16)
            else:
                ratio_q16 = prod << (16 - rcp_sh)
            h_q12[r] = BolmoZeroFloatKernels.rshift_sym(o_q16 * ratio_q16, 20)
        return h_q12, m_new

    @staticmethod
    def patch_log2_prob_q12(step_logits_512_q12: list[list[int]], patch_bytes: list[int]) -> int:
        m = len(patch_bytes)
        total_log2_q12 = 0
        for j in range(m):
            logits = step_logits_512_q12[j]
            sym = patch_bytes[j] + (256 if j == m - 1 else 0)
            z_max = logits[0]
            for z in logits[1:]:
                if z > z_max:
                    z_max = z
            z_sum_q16 = 0
            for z in logits:
                z_sum_q16 += BolmoZeroFloatKernels.pow2_neg_q16(z_max - z)
            log2_z_q12 = BolmoZeroFloatKernels.log2_pos_q12_nodiv(z_sum_q16) - (16 << 12)
            total_log2_q12 += (logits[sym] - z_max) - log2_z_q12
        return total_log2_q12


# ===========================================================================
# Runtime Kernel Class 1: log2_pos_q12_nodiv Variants
# ===========================================================================
class Log2PosVariants:
    # 17 x i16 = 34 B
    LUT_16_Q12 = (
        0, 358, 696, 1016, 1319, 1607, 1882, 2145,
        2396, 2637, 2869, 3092, 3307, 3514, 3715, 3908, 4096,
    )
    # 17 x u16 = 34 B (max 16384)
    LUT_16_Q14 = (
        0, 1433, 2784, 4062, 5274, 6428, 7527, 8578,
        9584, 10549, 11476, 12368, 13228, 14057, 14858, 15634, 16384,
    )
    # 33 x i16 = 66 B
    LUT_32_Q12 = (
        0, 182, 358, 530, 696, 858, 1016, 1169,
        1319, 1465, 1607, 1746, 1882, 2015, 2145, 2272,
        2396, 2518, 2637, 2754, 2869, 2982, 3092, 3200,
        3307, 3412, 3514, 3615, 3715, 3812, 3908, 4003, 4096,
    )
    # 16 x u16 + 16 x u16 = 64 B (exact-midpoint-rounded base & slope in Q16)
    BASE_16_Q16 = (
        22, 5751, 11153, 16264, 21112, 25724, 30121, 34323,
        38346, 42205, 45912, 49480, 52918, 56235, 59440, 62540,
    )
    SLOPE_16_Q16 = (
        5732, 5405, 5113, 4850, 4613, 4398, 4203, 4024,
        3860, 3708, 3569, 3439, 3318, 3206, 3101, 3002,
    )
    # Quadratic minimax coefficients in Q16 on x in [0, 1]
    QUAD_C0_Q16 = 324
    QUAD_C1_Q16 = 87489
    QUAD_C2_Q16 = -22600
    # Pinned-at-0 quadratic minimax coefficients in Q16 on x in [0, 1]
    QUAD_PIN0_C1_Q16 = 88934
    QUAD_PIN0_C2_Q16 = -23818

    @staticmethod
    def _norm_q12(val: int) -> tuple[int, int]:
        e = val.bit_length() - 1
        if e <= 12:
            u = val << (12 - e)
        else:
            u = (val + (1 << (e - 13))) >> (e - 12)
        f = u - 4096
        if f >= 4096:
            e += 1
            f = 0
        return e, f

    @staticmethod
    def v0_linear_slope(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        lin = 5909 - ((1813 * f + 2048) >> 12)
        frac_q12 = (f * lin + 2048) >> 12
        return (e << 12) + frac_q12

    @staticmethod
    def v1_pwl_16_q12(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        idx = f >> 8
        rem = f & 255
        b0 = Log2PosVariants.LUT_16_Q12[idx]
        b1 = Log2PosVariants.LUT_16_Q12[idx + 1]
        frac_q12 = b0 + (((b1 - b0) * rem + 128) >> 8)
        return (e << 12) + frac_q12

    @staticmethod
    def v2_pwl_16_q14(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        idx = f >> 8
        rem = f & 255
        b0 = Log2PosVariants.LUT_16_Q14[idx]
        b1 = Log2PosVariants.LUT_16_Q14[idx + 1]
        frac_q14 = b0 + (((b1 - b0) * rem + 128) >> 8)
        return (e << 12) + ((frac_q14 + 2) >> 2)

    @staticmethod
    def v3_pwl_32_q12(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        idx = f >> 7
        rem = f & 127
        b0 = Log2PosVariants.LUT_32_Q12[idx]
        b1 = Log2PosVariants.LUT_32_Q12[idx + 1]
        frac_q12 = b0 + (((b1 - b0) * rem + 64) >> 7)
        return (e << 12) + frac_q12

    @staticmethod
    def v4_quad_minimax(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        inner = Log2PosVariants.QUAD_C1_Q16 + ((f * Log2PosVariants.QUAD_C2_Q16 + 2048) >> 12)
        frac_q16 = Log2PosVariants.QUAD_C0_Q16 + ((f * inner + 2048) >> 12)
        if frac_q16 < 0:
            frac_q16 = 0
        return (e << 12) + ((frac_q16 + 8) >> 4)

    @staticmethod
    def v4b_quad_minimax_pin0(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        inner = Log2PosVariants.QUAD_PIN0_C1_Q16 + ((f * Log2PosVariants.QUAD_PIN0_C2_Q16 + 2048) >> 12)
        frac_q16 = (f * inner + 2048) >> 12
        return (e << 12) + ((frac_q16 + 8) >> 4)

    @staticmethod
    def v5_pwl_16_slope_q16_out_q16(val: int) -> int:
        if val <= 1:
            return 0
        e = val.bit_length() - 1
        if e <= 16:
            u16 = val << (16 - e)
        else:
            u16 = (val + (1 << (e - 17))) >> (e - 16)
        f16 = u16 - 65536
        if f16 >= 65536:
            e += 1
            f16 = 0
        idx = f16 >> 12
        rem = f16 & 4095
        frac_q16 = Log2PosVariants.BASE_16_Q16[idx] + (
            (Log2PosVariants.SLOPE_16_Q16[idx] * rem + 2048) >> 12
        )
        if f16 == 0:
            frac_q16 = 0
        return (e << 16) + frac_q16

    @staticmethod
    def v5_pwl_16_slope_q16(val: int) -> int:
        if val <= 1:
            return 0
        e, f = Log2PosVariants._norm_q12(val)
        idx = f >> 8
        rem = f & 255
        frac_q16 = Log2PosVariants.BASE_16_Q16[idx] + (
            (Log2PosVariants.SLOPE_16_Q16[idx] * rem + 128) >> 8
        )
        return (e << 12) + ((frac_q16 + 8) >> 4)


# ===========================================================================
# Runtime Kernel Class 2: rcp_u32 Variants
# ===========================================================================
class RcpVariants:
    # 16 x u16 = 32 B
    RCP_LUT_16_Q15 = (
        31775, 29959, 28340, 26887, 25575, 24385, 23302, 22310,
        21400, 20560, 19784, 19065, 18396, 17772, 17190, 16644,
    )
    # 32 x u16 = 64 B
    RCP_LUT_32_Q15 = (
        32264, 31301, 30394, 29537, 28728, 27962, 27236, 26546,
        25891, 25267, 24672, 24105, 23564, 23046, 22550, 22075,
        21620, 21183, 20764, 20361, 19973, 19600, 19240, 18893,
        18559, 18236, 17924, 17623, 17332, 17050, 16777, 16513,
    )
    # 16 x u16 = 32 B (max 63550 <= 65535)
    RCP_LUT_16_Q16 = (
        63550, 59919, 56680, 53773, 51150, 48771, 46603, 44620,
        42799, 41121, 39569, 38130, 36792, 35545, 34380, 33288,
    )

    @staticmethod
    def _rcp_q15_core(val: int, n_nr: int, lut32: bool) -> tuple[int, int]:
        if val <= 0:
            return 32768, 15
        e = val.bit_length() - 1
        if e <= 15:
            u_q15 = val << (15 - e)
        else:
            u_q15 = (val + (1 << (e - 16))) >> (e - 15)
        if lut32:
            idx = (u_q15 - 32768) >> 10
            if idx > 31:
                idx = 31
            y = RcpVariants.RCP_LUT_32_Q15[idx]
        else:
            idx = (u_q15 - 32768) >> 11
            if idx > 15:
                idx = 15
            y = RcpVariants.RCP_LUT_16_Q15[idx]
        for _ in range(n_nr):
            uy = (u_q15 * y + 16384) >> 15
            y = (y * (65536 - uy) + 16384) >> 15
        return y, e + 15

    @staticmethod
    def r1_16_1nr(val: int) -> tuple[int, int]:
        return RcpVariants._rcp_q15_core(val, 1, False)

    @staticmethod
    def r2_16_2nr(val: int) -> tuple[int, int]:
        return RcpVariants._rcp_q15_core(val, 2, False)

    @staticmethod
    def r3_16_3nr(val: int) -> tuple[int, int]:
        return RcpVariants._rcp_q15_core(val, 3, False)

    @staticmethod
    def r4_32_2nr(val: int) -> tuple[int, int]:
        return RcpVariants._rcp_q15_core(val, 2, True)

    @staticmethod
    def r5_16_2nr_q16(val: int) -> tuple[int, int]:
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
        y = RcpVariants.RCP_LUT_16_Q16[idx]
        for _ in range(2):
            uy = (u_q16 * y + 32768) >> 16
            y = (y * (131072 - uy) + 32768) >> 16
        return y, e + 16

    @staticmethod
    def r6_16_2nr_q16_exactu(val: int) -> tuple[int, int]:
        if val <= 0:
            return 65536, 16
        e = val.bit_length() - 1
        sh_idx = e - 4
        if sh_idx >= 0:
            idx = (val >> sh_idx) - 16
        else:
            idx = (val << (-sh_idx)) - 16
        if idx < 0:
            idx = 0
        elif idx > 15:
            idx = 15
        y = RcpVariants.RCP_LUT_16_Q16[idx]
        s = e + 16
        two_s_plus_1 = 1 << (s + 1)
        half = 1 << (s - 1)
        for _ in range(2):
            err_num = two_s_plus_1 - (val * y)
            y = (y * err_num + half) >> s
        return y, s

    @staticmethod
    def r7_16_2nr_q20_exactu(val: int) -> tuple[int, int]:
        if val <= 0:
            return 1048576, 20
        e = val.bit_length() - 1
        sh_idx = e - 4
        if sh_idx >= 0:
            idx = (val >> sh_idx) - 16
        else:
            idx = (val << (-sh_idx)) - 16
        if idx < 0:
            idx = 0
        elif idx > 15:
            idx = 15
        y = RcpVariants.RCP_LUT_16_Q16[idx] << 4
        s = e + 20
        two_s_plus_1 = 1 << (s + 1)
        half = 1 << (s - 1)
        for _ in range(2):
            err_num = two_s_plus_1 - (val * y)
            y = (y * err_num + half) >> s
        return y, s


# ===========================================================================
# Runtime Kernel Class 3: pow2_neg_q16 & Activation Variants
# ===========================================================================
class Pow2AndActVariants:
    SOFTCAP15_B2_Q12 = 88639
    TWO_OVER_15_Q16 = 8738

    # P0: Spec baseline 16-seg (note BASE[0] == 65536 overflows u16 by 1)
    P0_BASE_Q16 = (
        65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
        46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
    )
    P0_NSLOPE_Q16 = (
        2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
        1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
    )
    # P1: Exact-midpoint-rounded 16-seg (strictly 16x u16 + 16x u16 = 64 B!)
    P1_BASE_Q16 = (
        65528, 62750, 60090, 57542, 55103, 52766, 50529, 48387,
        46336, 44371, 42490, 40689, 38963, 37312, 35730, 34215,
    )
    P1_NSLOPE_Q16 = (
        2778, 2660, 2548, 2440, 2337, 2237, 2142, 2052,
        1965, 1881, 1802, 1726, 1651, 1583, 1516, 1451,
    )
    # P2: 32-seg endpoint (note BASE[0] == 65536 overflows u16 by 1)
    P2_BASE_Q16 = (
        65536, 64132, 62757, 61413, 60097, 58809, 57549, 56316,
        55109, 53928, 52773, 51642, 50535, 49452, 48393, 47356,
        46341, 45348, 44376, 43425, 42495, 41584, 40693, 39821,
        38968, 38133, 37316, 36516, 35734, 34968, 34219, 33486,
    )
    P2_NSLOPE_Q16 = (
        1404, 1375, 1344, 1316, 1288, 1260, 1233, 1207,
        1181, 1155, 1131, 1107, 1083, 1059, 1037, 1015,
        993, 972, 951, 930, 911, 891, 872, 853,
        835, 817, 800, 782, 766, 749, 733, 718,
    )
    # P3: Exact-midpoint-rounded 32-seg (strictly 32x u16 + 32x u16 = 128 B!)
    P3_BASE_Q16 = (
        65534, 64130, 62756, 61411, 60095, 58807, 57547, 56314,
        55107, 53927, 52771, 51640, 50534, 49451, 48391, 47354,
        46340, 45347, 44375, 43424, 42494, 41583, 40692, 39820,
        38967, 38132, 37315, 36515, 35733, 34967, 34218, 33485,
    )
    P3_NSLOPE_Q16 = (
        1404, 1374, 1346, 1316, 1288, 1260, 1233, 1207,
        1180, 1156, 1131, 1106, 1083, 1060, 1037, 1015,
        994, 972, 951, 930, 911, 891, 872, 853,
        835, 817, 800, 782, 766, 749, 733, 718,
    )

    # LOG2_1P tables
    L0_17_Q12 = (
        4096, 3160, 2396, 1789, 1319, 962, 696, 501,
        358, 256, 182, 129, 92, 65, 46, 33, 23,
    )
    L1_17_Q12_MID = (
        4085, 3150, 2387, 1781, 1312, 957, 692, 498,
        356, 254, 181, 128, 91, 65, 46, 32, 23,
    )
    L2_17_Q14 = (
        16384, 12641, 9584, 7156, 5274, 3848, 2784, 2002,
        1433, 1022, 727, 517, 366, 260, 184, 130, 92,
    )
    L3_33_Q12 = (
        4096, 3606, 3160, 2757, 2396, 2074, 1789, 1538,
        1319, 1128, 962, 819, 696, 591, 501, 424,
        358, 303, 256, 216, 182, 153, 129, 109,
        92, 77, 65, 55, 46, 39, 33, 27, 23,
    )

    @staticmethod
    def pow2_p0(delta_q12: int) -> int:
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 8
        rem = f & 255
        mant = Pow2AndActVariants.P0_BASE_Q16[idx] - (
            (Pow2AndActVariants.P0_NSLOPE_Q16[idx] * rem + 128) >> 8
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def pow2_p1_mid16(delta_q12: int) -> int:
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 8
        rem = f & 255
        mant = Pow2AndActVariants.P1_BASE_Q16[idx] - (
            (Pow2AndActVariants.P1_NSLOPE_Q16[idx] * rem + 128) >> 8
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def pow2_p2_ep32(delta_q12: int) -> int:
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 7
        rem = f & 127
        mant = Pow2AndActVariants.P2_BASE_Q16[idx] - (
            (Pow2AndActVariants.P2_NSLOPE_Q16[idx] * rem + 64) >> 7
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def pow2_p3_mid32(delta_q12: int) -> int:
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 7
        rem = f & 127
        mant = Pow2AndActVariants.P3_BASE_Q16[idx] - (
            (Pow2AndActVariants.P3_NSLOPE_Q16[idx] * rem + 64) >> 7
        )
        return mant if q == 0 else ((mant + (1 << (q - 1))) >> q)

    @staticmethod
    def sigmoid_generic(x_b2_q12: int, pow2_fn, rcp_fn) -> int:
        if x_b2_q12 >= 0:
            denom = 65536 + pow2_fn(x_b2_q12)
            y, sh = rcp_fn(denom)
            s = sh - 16
            return (65536 * y + (1 << (s - 1))) >> s
        return 65536 - Pow2AndActVariants.sigmoid_generic(-x_b2_q12, pow2_fn, rcp_fn)

    @staticmethod
    def softcap_15_generic(x_b2_q12: int, pow2_fn, rcp_fn) -> int:
        if x_b2_q12 >= 0:
            two_u = (x_b2_q12 * Pow2AndActVariants.TWO_OVER_15_Q16 + 32768) >> 16
            t_q16 = (Pow2AndActVariants.sigmoid_generic(two_u, pow2_fn, rcp_fn) << 1) - 65536
            return (Pow2AndActVariants.SOFTCAP15_B2_Q12 * t_q16 + 32768) >> 16
        return -Pow2AndActVariants.softcap_15_generic(-x_b2_q12, pow2_fn, rcp_fn)

    @staticmethod
    def log2_sigmoid_l0(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        if ax >= (8 << 12):
            sp = 0
        else:
            idx = ax >> 11
            rem = ax & 2047
            b0 = Pow2AndActVariants.L0_17_Q12[idx]
            b1 = Pow2AndActVariants.L0_17_Q12[idx + 1]
            sp = b0 - (((b0 - b1) * rem + 1024) >> 11)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_sigmoid_l1_mid(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        if ax >= (8 << 12):
            sp = 0
        else:
            idx = ax >> 11
            rem = ax & 2047
            b0 = Pow2AndActVariants.L1_17_Q12_MID[idx]
            b1 = Pow2AndActVariants.L1_17_Q12_MID[idx + 1]
            sp = b0 - (((b0 - b1) * rem + 1024) >> 11)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_sigmoid_l2_q14(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        if ax >= (8 << 12):
            sp = 0
        else:
            idx = ax >> 11
            rem = ax & 2047
            b0 = Pow2AndActVariants.L2_17_Q14[idx]
            b1 = Pow2AndActVariants.L2_17_Q14[idx + 1]
            sp_q14 = b0 - (((b0 - b1) * rem + 1024) >> 11)
            sp = (sp_q14 + 2) >> 2
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_sigmoid_l3_33(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        if ax >= (8 << 12):
            sp = 0
        else:
            idx = ax >> 10
            rem = ax & 1023
            b0 = Pow2AndActVariants.L3_33_Q12[idx]
            b1 = Pow2AndActVariants.L3_33_Q12[idx + 1]
            sp = b0 - (((b0 - b1) * rem + 512) >> 10)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_sigmoid_l5_composed_p1(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        sp = Log2PosVariants.v5_pwl_16_slope_q16(65536 + Pow2AndActVariants.pow2_p1_mid16(ax)) - (16 << 12)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)

    @staticmethod
    def log2_sigmoid_l5_composed_p3(x_b2_q12: int) -> int:
        ax = x_b2_q12 if x_b2_q12 >= 0 else -x_b2_q12
        sp = Log2PosVariants.v5_pwl_16_slope_q16(65536 + Pow2AndActVariants.pow2_p3_mid32(ax)) - (16 << 12)
        return (-sp) if x_b2_q12 >= 0 else (x_b2_q12 - sp)


# ===========================================================================
# Runtime Kernel Class 4: mLSTM_ZF Tournament Variants
# ===========================================================================
class MLstmVariants:
    @staticmethod
    def _track_range(stats: dict[str, list[int]], key: str, val: int) -> None:
        pair = stats[key]
        if val < pair[0]:
            pair[0] = val
        if val > pair[1]:
            pair[1] = val

    @staticmethod
    def step_param(
        q_q8: list[int],
        k_scaled_q8: list[int],
        v_q8: list[int],
        i_pre_b2_q12: int,
        f_pre_b2_q12: int,
        o_pre_b2_q12: int,
        C_state: list[list[int]],
        n_state: list[int],
        m_b2_q12: int,
        is_first: bool,
        pow2_fn,
        rcp_fn,
        log2_sig_fn,
        state_shift_extra: int,
        out_shift: int,
        mode_noclamp: bool,
        mode_nofloor1: bool,
        mode_chronocyte_shift: bool,
        stats: dict[str, list[int]] | None,
    ) -> tuple[list[int], int]:
        D = len(q_q8)
        rs = BolmoZeroFloatKernels.rshift_sym
        i_b2 = Pow2AndActVariants.softcap_15_generic(i_pre_b2_q12, pow2_fn, rcp_fn)
        f_b2 = log2_sig_fn(Pow2AndActVariants.softcap_15_generic(f_pre_b2_q12, pow2_fn, rcp_fn))
        o_q16 = Pow2AndActVariants.sigmoid_generic(o_pre_b2_q12, pow2_fn, rcp_fn)

        if mode_chronocyte_shift:
            if is_first:
                m_new = i_b2
                f_sh = 64
                i_sh = 0
            else:
                fm = f_b2 + m_b2_q12
                m_new = fm if fm >= i_b2 else i_b2
                f_sh = (m_new - fm + 2048) >> 12
                i_sh = (m_new - i_b2 + 2048) >> 12
                if f_sh > 64:
                    f_sh = 64
                if i_sh > 64:
                    i_sh = 64
            # i_til = 2^(-i_sh) applied directly via shift (0 multiplies!)
            # k_scaled_q8 is Q8 -> state_q=(16+extra) needs net left shift (8 + extra - i_sh)
            # v_q8 * k_scaled_q8 is Q16 -> state_q=(16+extra) needs net left shift (extra - i_sh)
            k_lsh = 8 + state_shift_extra - i_sh
            vk_lsh = state_shift_extra - i_sh
            for r in range(D):
                n_dec = 0 if f_sh >= 64 else rs(n_state[r], f_sh)
                if i_sh >= 64:
                    k_term = 0
                elif k_lsh >= 0:
                    k_term = k_scaled_q8[r] << k_lsh
                else:
                    k_term = rs(k_scaled_q8[r], -k_lsh)
                n_val = n_dec + k_term
                n_state[r] = n_val
                vr = v_q8[r]
                row = C_state[r]
                for c in range(D):
                    c_dec = 0 if f_sh >= 64 else rs(row[c], f_sh)
                    vk = vr * k_scaled_q8[c]
                    if i_sh >= 64:
                        vk_term = 0
                    elif vk_lsh >= 0:
                        vk_term = vk << vk_lsh
                    else:
                        vk_term = rs(vk, -vk_lsh)
                    c_val = c_dec + vk_term
                    row[c] = c_val
                    if stats is not None:
                        MLstmVariants._track_range(stats, "C_state", c_val)
                if stats is not None:
                    MLstmVariants._track_range(stats, "n_state", n_val)
        else:
            if is_first:
                m_new = i_b2
                f_til = 0
                i_til = 65536
            else:
                fm = f_b2 + m_b2_q12
                m_new = fm if fm >= i_b2 else i_b2
                f_til = pow2_fn(m_new - fm)
                i_til = pow2_fn(m_new - i_b2)
            n_in_sh = 8 - state_shift_extra
            c_in_sh = 16 - state_shift_extra
            for r in range(D):
                f_mul_n = f_til * n_state[r]
                i_mul_k = i_til * k_scaled_q8[r]
                n_val = rs(f_mul_n, 16) + rs(i_mul_k, n_in_sh)
                n_state[r] = n_val
                vr = v_q8[r]
                row = C_state[r]
                for c in range(D):
                    f_mul_c = f_til * row[c]
                    i_mul_vk = i_til * (vr * k_scaled_q8[c])
                    c_val = rs(f_mul_c, 16) + rs(i_mul_vk, c_in_sh)
                    row[c] = c_val
                    if stats is not None:
                        MLstmVariants._track_range(stats, "f_til_mul_C", f_mul_c)
                        MLstmVariants._track_range(stats, "i_til_mul_vk", i_mul_vk)
                        MLstmVariants._track_range(stats, "C_state", c_val)
                if stats is not None:
                    MLstmVariants._track_range(stats, "n_state", n_val)

        nq_acc = 0
        for c in range(D):
            nq_acc += n_state[c] * q_q8[c]
        nq_q = rs(nq_acc, 8)
        abs_nq = -nq_q if nq_q < 0 else nq_q

        if m_new >= 0:
            if mode_nofloor1:
                floor_q16 = pow2_fn(m_new)
            else:
                floor_q16 = 65536
        else:
            if mode_noclamp:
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
                    floor_q16 = pow2_fn(4096 - fr) << (qi + 1)

        floor_q = floor_q16 << state_shift_extra
        denom_q = abs_nq if abs_nq >= floor_q else floor_q
        rcp_y, rcp_sh = rcp_fn(denom_q)

        if stats is not None:
            MLstmVariants._track_range(stats, "m_b2_q12", m_new)
            MLstmVariants._track_range(stats, "nq_acc", nq_acc)
            MLstmVariants._track_range(stats, "floor_q", floor_q)
            MLstmVariants._track_range(stats, "denom_q", denom_q)
            MLstmVariants._track_range(stats, "rcp_sh", rcp_sh)

        h_out = [0] * D
        for r in range(D):
            cq_acc = 0
            row = C_state[r]
            for c in range(D):
                cq_acc += row[c] * q_q8[c]
            cq_q = rs(cq_acc, 8)
            prod = cq_q * rcp_y
            if rcp_sh >= 16:
                ratio_q16 = rs(prod, rcp_sh - 16)
            else:
                ratio_q16 = prod << (16 - rcp_sh)
            o_mul_r = o_q16 * ratio_q16
            h_out[r] = rs(o_mul_r, out_shift)
            if stats is not None:
                MLstmVariants._track_range(stats, "cq_acc", cq_acc)
                MLstmVariants._track_range(stats, "prod", prod)
                MLstmVariants._track_range(stats, "o_mul_ratio", o_mul_r)
        return h_out, m_new


# ===========================================================================
# Offline Benchmarks & FP64 Oracles (Outside Runtime Kernel Classes)
# ===========================================================================
def build_aho_suffix_tables_skip_rng(rng: random.Random) -> None:
    # Exact RNG draw sequence from bolmo_zf_spec.txt line 2927 (literal UTF-8 \xc3\xa9 bytes)
    alphabet = b" abcdeflowrH!ed\xc3\xa9"
    for _ in range(50):
        for _ in range(64):
            rng.choice(alphabet)


def generate_spec_stream() -> tuple[dict, list[list[int]], list[int]]:
    rng = random.Random(20261222)
    build_aho_suffix_tables_skip_rng(rng)

    D, T = 16, 512
    Q_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    K_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    V_s = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
    Ip = [rng.randint(-12, 14) for _ in range(T)]
    Fp = [rng.randint(-2, 6) for _ in range(T)]
    Op = [rng.randint(-4, 4) for _ in range(T)]

    # Advance RNG identically through B3 & B4 to capture exact b"hello" patch
    for _tau in (-204, -128, 0, 128, 204):
        for _ in range(2000):
            for _ in range(16):
                rng.randint(-128, 128)
            for _ in range(16):
                rng.randint(-128, 128)

    masks = [[0, 0, 0, 0] for _ in range(8)]
    def allow(st: int, lo: int, hi: int) -> None:
        for b in range(lo, hi + 1):
            masks[st][b >> 6] |= 1 << (b & 63)
    allow(0, 0x00, 0x7F); allow(0, 0xC2, 0xF4)
    allow(1, 0x80, 0xBF); allow(2, 0x80, 0xBF)
    allow(3, 0xA0, 0xBF); allow(4, 0x80, 0x9F)
    allow(5, 0x80, 0xBF); allow(6, 0x90, 0xBF)
    allow(7, 0x80, 0x8F)

    def utf8_next(st: int, b: int) -> int:
        if st == 0:
            if b <= 0x7F: return 0
            if b <= 0xDF: return 1
            if b == 0xE0: return 3
            if b == 0xED: return 4
            if b <= 0xEF: return 2
            if b == 0xF0: return 6
            if b == 0xF4: return 7
            return 5
        if st in (1,): return 0
        if st in (2, 3, 4): return 1
        return 2

    for _ in range(2000):
        u_st = 0
        for step in range(48):
            if step >= 44 and u_st == 0:
                break
            allowed = [b for b in range(256) if (masks[u_st][b >> 6] >> (b & 63)) & 1]
            b = rng.choice(allowed)
            u_st = utf8_next(u_st, b)
        while u_st != 0:
            allowed = [b for b in range(256) if (masks[u_st][b >> 6] >> (b & 63)) & 1]
            b = rng.choice(allowed)
            u_st = utf8_next(u_st, b)

    patch = list(b"hello")
    step_l = [[rng.randint(-6 * 4096, 2 * 4096) for _ in range(512)] for _ in range(len(patch))]
    spec_mlstm = {"name": "spec_20261222", "D": D, "T": T, "Q": Q_s, "K": K_s, "V": V_s, "Ip": Ip, "Fp": Fp, "Op": Op}
    return spec_mlstm, step_l, patch


def patch_log2_fp64(step_logits_512_q12: list[list[int]], patch_bytes: list[int]) -> float:
    return sum(
        (step_logits_512_q12[j][bv + (256 if j == len(patch_bytes) - 1 else 0)] / 4096.0)
        - (
            max(z / 4096.0 for z in step_logits_512_q12[j])
            + math.log2(
                sum(
                    2.0 ** (z / 4096.0 - max(w / 4096.0 for w in step_logits_512_q12[j]))
                    for z in step_logits_512_q12[j]
                )
            )
        )
        for j, bv in enumerate(patch_bytes)
    )


def patch_log2_combo(
    step_logits_512_q12: list[list[int]], patch_bytes: list[int], pow2_fn, log2_fn
) -> float:
    m = len(patch_bytes)
    total = 0.0
    for j in range(m):
        logits = step_logits_512_q12[j]
        sym = patch_bytes[j] + (256 if j == m - 1 else 0)
        z_max = max(logits)
        if pow2_fn is None:
            z_sum_f = sum(2.0 ** (-(z_max - z) / 4096.0) for z in logits)
            z_sum_q16 = int(round(z_sum_f * 65536.0))
        else:
            z_sum_q16 = sum(pow2_fn(z_max - z) for z in logits)
            z_sum_f = z_sum_q16 / 65536.0
        if log2_fn is None:
            log2_z = math.log2(z_sum_f)
        else:
            log2_z = (log2_fn(z_sum_q16) - (16 << 12)) / 4096.0
        total += (logits[sym] - z_max) / 4096.0 - log2_z
    return total


def run_log2_tournament(spec_step_l: list[list[int]], spec_patch: list[int]) -> dict:
    L = Log2PosVariants
    P = Pow2AndActVariants
    variants = [
        ("V0_LINEAR_SLOPE", L.v0_linear_slope, 0, 2, "0 B (2 consts)"),
        ("V1_PWL_16_Q12", L.v1_pwl_16_q12, 34, 1, "17x i16"),
        ("V2_PWL_16_Q14", L.v2_pwl_16_q14, 34, 1, "17x u16"),
        ("V3_PWL_32_Q12", L.v3_pwl_32_q12, 66, 1, "33x i16"),
        ("V4_QUAD_MINIMAX", L.v4_quad_minimax, 0, 2, "0 B (3 consts)"),
        ("V4B_QUAD_MINIMAX_PIN0", L.v4b_quad_minimax_pin0, 0, 2, "0 B (2 consts)"),
        ("V5_PWL_16_SLOPE_Q16", L.v5_pwl_16_slope_q16, 64, 1, "16x u16 + 16x u16"),
    ]

    # 100 random 5-byte patches
    rng_p = random.Random(20261299)
    patches_100 = []
    for _ in range(100):
        pb = [rng_p.randrange(256) for _ in range(5)]
        sl = [[rng_p.randint(-6 * 4096, 2 * 4096) for _ in range(512)] for _ in range(5)]
        patches_100.append((sl, pb))

    spec_ref = patch_log2_fp64(spec_step_l, spec_patch)
    refs_100 = [patch_log2_fp64(sl, pb) for sl, pb in patches_100]

    # Check rounding-carry edge cases (e > 12 where val rounds up to 2^(e+1))
    carry_edges = [(1 << k) - 1 for k in range(13, 28)]
    carry_max_err = {}
    for name, fn, _, _, _ in variants:
        ce = max(abs((fn(v) / 4096.0) - math.log2(v)) for v in carry_edges)
        carry_max_err[name] = ce

    results = []
    for name, fn, rom_b, muls, rom_desc in variants:
        # Sweep all 4096 mantissa points f in 0..4095
        errs_bits = []
        errs_q12 = []
        for f in range(4096):
            val = 4096 + f
            got_q12 = fn(val) - (12 << 12)
            ref = math.log2(1.0 + f / 4096.0)
            errs_bits.append(abs(got_q12 / 4096.0 - ref))
            errs_q12.append(abs(got_q12 - round(ref * 4096.0)))
        mean_b = sum(errs_bits) / len(errs_bits)
        max_b = max(errs_bits)
        max_q12_lsb = max(errs_q12)
        f_zero_exact = (fn(4096) == (12 << 12))

        # Patch error with TRUE FP64 pow2 vs P0_BASE vs P1_MID16 vs P3_MID32
        def patch_stats(p_fn):
            spec_e = abs(patch_log2_combo(spec_step_l, spec_patch, p_fn, fn) - spec_ref)
            es = [abs(patch_log2_combo(sl, pb, p_fn, fn) - r) for (sl, pb), r in zip(patches_100, refs_100)]
            return {"spec_hello_err_b": spec_e, "p100_mean_err_b": sum(es) / len(es), "p100_max_err_b": max(es)}

        results.append({
            "name": name,
            "rom_bytes": rom_b,
            "rom_layout": rom_desc,
            "muls_per_call": muls,
            "f0_exact": f_zero_exact,
            "mantissa_mean_err_bits": mean_b,
            "mantissa_max_err_bits": max_b,
            "mantissa_max_q12_int_diff": max_q12_lsb,
            "carry_edge_max_err_bits": carry_max_err[name],
            "patch_with_fp64_pow2": patch_stats(None),
            "patch_with_p0_pow2": patch_stats(P.pow2_p0),
            "patch_with_p1_mid16_pow2": patch_stats(P.pow2_p1_mid16),
            "patch_with_p3_mid32_pow2": patch_stats(P.pow2_p3_mid32),
        })

    # Isolate pure pow2 contribution (true FP64 log2 on sum)
    pow2_iso = {}
    for pname, pfn in [
        ("FP64_POW2_Q16_ROUND", None),
        ("P0_16_BASE", P.pow2_p0),
        ("P1_16_MIDPOINT", P.pow2_p1_mid16),
        ("P2_32_ENDPOINT", P.pow2_p2_ep32),
        ("P3_32_MIDPOINT", P.pow2_p3_mid32),
    ]:
        spec_e = abs(patch_log2_combo(spec_step_l, spec_patch, pfn, None) - spec_ref)
        es = [abs(patch_log2_combo(sl, pb, pfn, None) - r) for (sl, pb), r in zip(patches_100, refs_100)]
        pow2_iso[pname] = {
            "spec_hello_err_b": spec_e,
            "p100_mean_err_b": sum(es) / len(es),
            "p100_max_err_b": max(es),
        }

    # Check exact baseline reproduction
    b5_got = BolmoZeroFloatKernels.patch_log2_prob_q12(spec_step_l, spec_patch) / 4096.0
    b5_err = abs(b5_got - spec_ref)
    return {
        "spec_hello_baseline_err_b": b5_err,
        "variants": results,
        "pow2_isolation_with_fp64_log2": pow2_iso,
        "winning_constants": {
            "V5_BASE_16_Q16": list(L.BASE_16_Q16),
            "V5_SLOPE_16_Q16": list(L.SLOPE_16_Q16),
            "V1_LUT_16_Q12": list(L.LUT_16_Q12),
            "V2_LUT_16_Q14": list(L.LUT_16_Q14),
            "V3_LUT_32_Q12": list(L.LUT_32_Q12),
            "V4_QUAD_MINIMAX_Q16": [L.QUAD_C0_Q16, L.QUAD_C1_Q16, L.QUAD_C2_Q16],
        },
    }


def run_rcp_tournament() -> dict:
    rng_r = random.Random(20261301)
    vals_set: set[int] = set()
    # Mandatory boundary & power-of-2 stress values
    for v in range(1, 129):
        vals_set.add(v)
    for k in range(1, 30):
        p = 1 << k
        for dv in (-2, -1, 0, 1, 2):
            x = p + dv
            if 1 <= x <= 1_000_000_000:
                vals_set.add(x)
    for v in (1_000_000_000, 999_999_999, 999_999_998, 123_456_789, 314_159_265, 65535, 65536, 65537):
        vals_set.add(v)
    # 10,000 log-uniform + remaining uniform to reach exactly 20,000 values
    while len(vals_set) < 10_000:
        exp_f = rng_r.uniform(0.0, 9.0)
        x = int(round(10.0 ** exp_f))
        if 1 <= x <= 1_000_000_000:
            vals_set.add(x)
    while len(vals_set) < 20_000:
        vals_set.add(rng_r.randint(1, 1_000_000_000))
    vals = sorted(vals_set)
    assert len(vals) == 20_000

    R = RcpVariants
    variants = [
        ("R1_16_1NR", R.r1_16_1nr, 32, 2, 15, "16x u16, u_q15, 1 NR"),
        ("R2_16_2NR", R.r2_16_2nr, 32, 4, 15, "16x u16, u_q15, 2 NR (spec)"),
        ("R3_16_3NR", R.r3_16_3nr, 32, 6, 15, "16x u16, u_q15, 3 NR"),
        ("R4_32_2NR", R.r4_32_2nr, 64, 4, 15, "32x u16, u_q15, 2 NR"),
        ("R5_16_2NR_Q16", R.r5_16_2nr_q16, 32, 4, 16, "16x u16, u_q16, 2 NR"),
        ("R6_16_2NR_Q16_EXACTU", R.r6_16_2nr_q16_exactu, 32, 4, 16, "16x u16, exact val, y_q16, 2 NR"),
        ("R7_16_2NR_Q20_EXACTU", R.r7_16_2nr_q20_exactu, 32, 4, 20, "16x u16, exact val, y_q20, 2 NR"),
    ]

    results = []
    for name, fn, rom_b, muls, frac_bits, desc in variants:
        max_rel = 0.0
        max_rel_val = 0
        max_ulp_out = 0.0
        max_ulp_out_val = 0
        max_ulp_q15 = 0.0
        max_y = 0
        max_sh = 0
        max_val_y_bits = 0
        for v in vals:
            y, sh = fn(v)
            # Exact rational comparison using integer scaling to avoid float loss at large v:
            # rel_err = |y * v - 2^sh| / 2^sh
            exact_p = 1 << sh
            diff_int = abs(y * v - exact_p)
            rel = diff_int / float(exact_p)
            if rel > max_rel:
                max_rel = rel
                max_rel_val = v
            # ULP in output scale: |y - 2^sh / v| = |y * v - 2^sh| / v
            ulp_out = diff_int / float(v)
            if ulp_out > max_ulp_out:
                max_ulp_out = ulp_out
                max_ulp_out_val = v
            ulp_q15 = ulp_out * (2.0 ** (15 - frac_bits))
            if ulp_q15 > max_ulp_q15:
                max_ulp_q15 = ulp_q15
            if y > max_y:
                max_y = y
            if sh > max_sh:
                max_sh = sh
            vy_b = (v * y).bit_length()
            if vy_b > max_val_y_bits:
                max_val_y_bits = vy_b

        results.append({
            "name": name,
            "rom_bytes": rom_b,
            "muls_per_call": muls,
            "frac_bits": frac_bits,
            "desc": desc,
            "max_rel_err": max_rel,
            "max_rel_err_at_val": max_rel_val,
            "max_ulp_out": max_ulp_out,
            "max_ulp_out_at_val": max_ulp_out_val,
            "max_ulp_q15_equiv": max_ulp_q15,
            "max_y": max_y,
            "max_sh": max_sh,
            "max_val_times_y_bits": max_val_y_bits,
        })

    return {
        "n_values": len(vals),
        "range": [vals[0], vals[-1]],
        "variants": results,
        "winning_constants": {
            "RCP_LUT_16_Q15": list(R.RCP_LUT_16_Q15),
            "RCP_LUT_16_Q16": list(R.RCP_LUT_16_Q16),
            "RCP_LUT_32_Q15": list(R.RCP_LUT_32_Q15),
        },
    }


def run_pow2_and_act_tournament() -> dict:
    P = Pow2AndActVariants
    R = RcpVariants
    pow2_variants = [
        ("P0_16_BASE", P.pow2_p0, 64, False, P.P0_BASE_Q16[0]),
        ("P1_16_MIDPOINT", P.pow2_p1_mid16, 64, True, P.P1_BASE_Q16[0]),
        ("P2_32_ENDPOINT", P.pow2_p2_ep32, 128, False, P.P2_BASE_Q16[0]),
        ("P3_32_MIDPOINT", P.pow2_p3_mid32, 128, True, P.P3_BASE_Q16[0]),
    ]

    pow2_results = []
    for name, fn, rom_b, fits_u16, b0 in pow2_variants:
        max_lsb = 0.0
        max_lsb_d = 0
        sum_lsb = 0.0
        max_q0_rel = 0.0
        non_mono = 0
        prev = fn(0)
        n_pts = 17 * 4096 + 1
        for d in range(n_pts):
            got = fn(d)
            if got > prev:
                non_mono += 1
            prev = got
            ref = 65536.0 * (2.0 ** (-d / 4096.0))
            err = abs(got - ref)
            sum_lsb += err
            if err > max_lsb:
                max_lsb = err
                max_lsb_d = d
            if d < 4096:
                rel = err / ref
                if rel > max_q0_rel:
                    max_q0_rel = rel
        pow2_results.append({
            "name": name,
            "rom_bytes_u16": rom_b,
            "base0": b0,
            "fits_u16_all": fits_u16,
            "max_abs_q16_lsb": max_lsb,
            "max_abs_at_delta_q12": max_lsb_d,
            "mean_abs_q16_lsb": sum_lsb / n_pts,
            "max_q0_rel_err": max_q0_rel,
            "non_monotonic_steps": non_mono,
            "tail_q17_zero": (fn(17 << 12) == 0),
        })

    # Verify sigmoid_b2_q16
    xs_sig = sorted(set(list(range(-18 * 4096, 18 * 4096 + 1, 8)) + list(range(-4096, 4097, 1))))
    sig_combos = [
        ("P0_R2_BASE", P.pow2_p0, R.r2_16_2nr),
        ("P1_R2", P.pow2_p1_mid16, R.r2_16_2nr),
        ("P1_R5", P.pow2_p1_mid16, R.r5_16_2nr_q16),
        ("P1_R6", P.pow2_p1_mid16, R.r6_16_2nr_q16_exactu),
        ("P3_R5", P.pow2_p3_mid32, R.r5_16_2nr_q16),
        ("P3_R7", P.pow2_p3_mid32, R.r7_16_2nr_q20_exactu),
    ]
    sig_results = []
    for name, pfn, rfn in sig_combos:
        max_e = 0.0
        max_x = 0
        sum_e = 0.0
        for x in xs_sig:
            got = P.sigmoid_generic(x, pfn, rfn) / 65536.0
            xb = x / 4096.0
            if xb >= 0:
                ref = 1.0 / (1.0 + 2.0 ** (-xb))
            else:
                ev = 2.0 ** xb
                ref = ev / (1.0 + ev)
            e = abs(got - ref)
            sum_e += e
            if e > max_e:
                max_e = e
                max_x = x
        sig_results.append({
            "name": name,
            "max_abs_err": max_e,
            "max_q16_lsb": max_e * 65536.0,
            "max_at_x_b2_q12": max_x,
            "mean_abs_err": sum_e / len(xs_sig),
        })

    # Verify softcap_15_b2_q12 across x_nat in [-33.8, +33.8]
    xs_sc = sorted(set(
        list(range(-200000, 200001, 32))
        + [k * 5909 for k in range(-30, 31)]
        + list(range(-256, 257, 1))
    ))
    log2e = math.log2(math.e)
    sc_results = []
    for name, pfn, rfn in sig_combos:
        max_b = 0.0
        max_nat = 0.0
        max_x = 0
        sum_b = 0.0
        for x in xs_sc:
            got_b = P.softcap_15_generic(x, pfn, rfn) / 4096.0
            x_nat = (x / 4096.0) / log2e
            ref_nat = 15.0 * math.tanh(x_nat / 15.0)
            ref_b = ref_nat * log2e
            eb = abs(got_b - ref_b)
            sum_b += eb
            if eb > max_b:
                max_b = eb
                max_nat = eb / log2e
                max_x = x
        sc_results.append({
            "name": name,
            "max_abs_err_bits": max_b,
            "max_abs_err_nats": max_nat,
            "max_q12_lsb": max_b * 4096.0,
            "max_at_x_b2_q12": max_x,
            "mean_abs_err_bits": sum_b / len(xs_sc),
        })

    # Verify log2_sigmoid_b2_q12 across [-16, +16] bits
    xs_ls = sorted(set(
        list(range(-16 * 4096, 16 * 4096 + 1, 8))
        + [8 * 4096 - 1, 8 * 4096, 8 * 4096 + 1, -8 * 4096 - 1, -8 * 4096, -8 * 4096 + 1]
    ))
    ls_variants = [
        ("L0_17_Q12_BASE", P.log2_sigmoid_l0, 34, 1),
        ("L1_17_Q12_MID", P.log2_sigmoid_l1_mid, 34, 1),
        ("L2_17_Q14", P.log2_sigmoid_l2_q14, 34, 1),
        ("L3_33_Q12", P.log2_sigmoid_l3_33, 66, 1),
        ("L5_COMPOSED_P1_V5", P.log2_sigmoid_l5_composed_p1, 0, 2),
        ("L5_COMPOSED_P3_V5", P.log2_sigmoid_l5_composed_p3, 0, 2),
    ]
    ls_results = []
    for name, fn, extra_rom_b, muls in ls_variants:
        max_b = 0.0
        max_x = 0
        sum_b = 0.0
        for x in xs_ls:
            got_b = fn(x) / 4096.0
            xb = x / 4096.0
            if xb >= 0:
                ref_b = -math.log2(1.0 + 2.0 ** (-xb))
            else:
                ref_b = xb - math.log2(1.0 + 2.0 ** xb)
            eb = abs(got_b - ref_b)
            sum_b += eb
            if eb > max_b:
                max_b = eb
                max_x = x
        ls_results.append({
            "name": name,
            "extra_rom_bytes": extra_rom_b,
            "muls_per_call": muls,
            "max_abs_err_bits": max_b,
            "max_abs_err_nats": max_b / log2e,
            "max_q12_lsb": max_b * 4096.0,
            "max_at_x_b2_q12": max_x,
            "mean_abs_err_bits": sum_b / len(xs_ls),
        })

    return {
        "pow2_neg_q16": pow2_results,
        "sigmoid_b2_q16": sig_results,
        "softcap_15_b2_q12": sc_results,
        "log2_sigmoid_b2_q12": ls_results,
        "winning_constants": {
            "P1_BASE_Q16": list(P.P1_BASE_Q16),
            "P1_NSLOPE_Q16": list(P.P1_NSLOPE_Q16),
            "P3_BASE_Q16": list(P.P3_BASE_Q16),
            "P3_NSLOPE_Q16": list(P.P3_NSLOPE_Q16),
            "L1_17_Q12_MID": list(P.L1_17_Q12_MID),
            "L3_33_Q12": list(P.L3_33_Q12),
        },
    }


def make_mlstm_suites(spec_mlstm: dict) -> list[dict]:
    suites = [spec_mlstm]

    # (b) 8-seed stress suite T=512, D=16
    for s in range(20261223, 20261231):
        rng = random.Random(s)
        D, T = 16, 512
        suites.append({
            "name": f"stress_{s}",
            "group": "stress_8seed",
            "D": D, "T": T,
            "Q": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "K": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "V": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "Ip": [rng.randint(-12, 14) for _ in range(T)],
            "Fp": [rng.randint(-2, 6) for _ in range(T)],
            "Op": [rng.randint(-4, 4) for _ in range(T)],
        })

    # (c) Extreme negative init burst (i_pre in [-15, -8] for 64 steps)
    for s in range(3001, 3005):
        rng = random.Random(s)
        D, T = 16, 512
        Ip = [rng.randint(-15, -8) for _ in range(64)] + [rng.randint(-12, 14) for _ in range(T - 64)]
        suites.append({
            "name": f"neg_init_{s}",
            "group": "neg_init_burst",
            "D": D, "T": T,
            "Q": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "K": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "V": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "Ip": Ip,
            "Fp": [rng.randint(-2, 6) for _ in range(T)],
            "Op": [rng.randint(-4, 4) for _ in range(T)],
        })

    # (d) Near-zero n^T q crossing stress
    for s in range(4001, 4005):
        rng = random.Random(s)
        D, T = 16, 512
        K = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
        V = [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)]
        Ip = [rng.randint(6, 14) for _ in range(T)]
        Fp = [rng.randint(2, 6) for _ in range(T)]
        Op = [rng.randint(-2, 4) for _ in range(T)]
        # Build Q deliberately nearly orthogonal / zero-crossing against FP64 running n
        Q = []
        n_est = [0.0] * D
        m_est = 0.0
        for t in range(T):
            it = 15.0 * math.tanh(Ip[t] / 15.0)
            ft = math.log(1.0 / (1.0 + math.exp(-15.0 * math.tanh(Fp[t] / 15.0))))
            mn = max(ft + m_est, it) if t > 0 else it
            ftil = math.exp(ft + m_est - mn) if t > 0 else 0.0
            itil = math.exp(it - mn)
            for r in range(D):
                n_est[r] = ftil * n_est[r] + itil * (BolmoZeroFloatKernels.rshift_sym(K[t][r], 2) / 256.0)
            m_est = mn
            q_raw = [rng.randint(-192, 192) for _ in range(D)]
            # Project out component along n_est so n^T q hovers right around 0!
            nn = sum(x * x for x in n_est)
            if nn > 1e-12:
                dot = sum(q_raw[i] * n_est[i] for i in range(D))
                q_proj = [q_raw[i] - (dot / nn) * n_est[i] for i in range(D)]
                q_int = [max(-192, min(192, int(round(x)))) for x in q_proj]
            else:
                q_int = q_raw
            Q.append(q_int)
        suites.append({
            "name": f"near_zero_nq_{s}",
            "group": "near_zero_nq",
            "D": D, "T": T,
            "Q": Q, "K": K, "V": V, "Ip": Ip, "Fp": Fp, "Op": Op,
        })

    # (e) D=32, T=256
    for s in range(5001, 5003):
        rng = random.Random(s)
        D, T = 32, 256
        suites.append({
            "name": f"d32_t256_{s}",
            "group": "d32_t256",
            "D": D, "T": T,
            "Q": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "K": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "V": [[rng.randint(-192, 192) for _ in range(D)] for _ in range(T)],
            "Ip": [rng.randint(-12, 14) for _ in range(T)],
            "Fp": [rng.randint(-2, 6) for _ in range(T)],
            "Op": [rng.randint(-4, 4) for _ in range(T)],
        })

    spec_mlstm["group"] = "spec_20261222"
    return suites


def compute_fp64_reference(suite: dict, use_quantized_k: bool = False) -> tuple[list[list[float]], list[float], list[float]]:
    D, T = suite["D"], suite["T"]
    Q, K, V, Ip, Fp, Op = suite["Q"], suite["K"], suite["V"], suite["Ip"], suite["Fp"], suite["Op"]
    rs = BolmoZeroFloatKernels.rshift_sym
    C_fp = [[0.0] * D for _ in range(D)]
    n_fp = [0.0] * D
    m_fp = 0.0
    h_list = []
    nq_list = []
    m_list = []
    for t in range(T):
        qf = [x / 256.0 for x in Q[t]]
        if use_quantized_k:
            kf = [rs(x, 2) / 256.0 for x in K[t]]
        else:
            # Match spec FP64 reference exactly: kf = x / 1024.0
            kf = [x / 1024.0 for x in K[t]]
        vf = [x / 256.0 for x in V[t]]
        it = 15.0 * math.tanh(Ip[t] / 15.0)
        ft = math.log(1.0 / (1.0 + math.exp(-15.0 * math.tanh(Fp[t] / 15.0))))
        ot = 1.0 / (1.0 + math.exp(-Op[t]))
        mn = max(ft + m_fp, it) if t > 0 else it
        ftil = math.exp(ft + m_fp - mn) if t > 0 else 0.0
        itil = math.exp(it - mn)
        for r in range(D):
            n_fp[r] = ftil * n_fp[r] + itil * kf[r]
            for c in range(D):
                C_fp[r][c] = ftil * C_fp[r][c] + itil * vf[r] * kf[c]
        m_fp = mn
        nq = sum(n_fp[c] * qf[c] for c in range(D))
        den = max(abs(nq), math.exp(-m_fp), 1.0)
        hf = [ot * (sum(C_fp[r][c] * qf[c] for c in range(D)) / den) for r in range(D)]
        h_list.append(hf)
        nq_list.append(abs(nq))
        m_list.append(m_fp)
    return h_list, nq_list, m_list


def signed_bits_needed(lo: int, hi: int) -> int:
    mag = max(abs(lo), abs(hi))
    if mag == 0:
        return 1
    # Two's complement signed bits: -2^(b-1) .. 2^(b-1)-1
    if lo < 0 and (-lo == (1 << ((-lo).bit_length() - 1))) and hi < (-lo):
        return (-lo).bit_length()
    return mag.bit_length() + 1


def run_mlstm_tournament(spec_mlstm: dict) -> dict:
    suites = make_mlstm_suites(spec_mlstm)
    refs = {s["name"]: compute_fp64_reference(s, use_quantized_k=False) for s in suites}
    refs_qk = {s["name"]: compute_fp64_reference(s, use_quantized_k=True) for s in suites}

    P = Pow2AndActVariants
    R = RcpVariants
    rs = BolmoZeroFloatKernels.rshift_sym
    LOG2E = BolmoZeroFloatKernels.LOG2E_Q12

    # First verify exact spec baseline reproduction via BolmoZeroFloatKernels.mlstm_step_zf
    D0, T0 = spec_mlstm["D"], spec_mlstm["T"]
    C_b = [[0] * D0 for _ in range(D0)]
    n_b = [0] * D0
    m_b = 0
    cos_b = []
    maxe_b = 0.0
    h_ref0 = refs[spec_mlstm["name"]][0]
    for t in range(T0):
        hz_q12, m_b = BolmoZeroFloatKernels.mlstm_step_zf(
            spec_mlstm["Q"][t],
            [rs(x, 2) for x in spec_mlstm["K"][t]],
            spec_mlstm["V"][t],
            spec_mlstm["Ip"][t] * LOG2E,
            spec_mlstm["Fp"][t] * LOG2E,
            spec_mlstm["Op"][t] * LOG2E,
            C_b, n_b, m_b, t == 0,
        )
        hz = [x / 4096.0 for x in hz_q12]
        hf = h_ref0[t]
        na = math.sqrt(sum(x * x for x in hf))
        nb = math.sqrt(sum(x * x for x in hz))
        if na > 1e-2 and nb > 1e-2:
            cos_b.append(sum(x * y for x, y in zip(hf, hz)) / (na * nb))
        maxe_b = max(maxe_b, max(abs(a - b) for a, b in zip(hf, hz)))
    spec_baseline_check = {
        "mean_cos": sum(cos_b) / len(cos_b),
        "min_cos": min(cos_b),
        "max_err": maxe_b,
    }

    configs = [
        ("M0_Q12_2NR_BASE", P.pow2_p0, R.r2_16_2nr, P.log2_sigmoid_l0, 0, 20, 4096.0, False, False, False, "Spec baseline (P0+R2+L0, Q16 state, Q12 out)"),
        ("M1_Q12_1NR", P.pow2_p0, R.r1_16_1nr, P.log2_sigmoid_l0, 0, 20, 4096.0, False, False, False, "P0+R1(1NR)+L0, Q16 state, Q12 out"),
        ("M2_Q14_2NR", P.pow2_p0, R.r2_16_2nr, P.log2_sigmoid_l0, 0, 18, 16384.0, False, False, False, "P0+R2+L0, Q16 state, Q14 out"),
        ("M3_STATE_Q18_R12", P.pow2_p0, R.r2_16_2nr, P.log2_sigmoid_l0, 2, 20, 4096.0, False, False, False, "P0+R2+L0, Q18 state, Q12 out"),
        ("M4_TIGHT_64B_Q12", P.pow2_p1_mid16, R.r5_16_2nr_q16, P.log2_sigmoid_l5_composed_p1, 0, 20, 4096.0, False, False, False, "P1(64B)+R5(32B)+L5(0B extra/V5 64B), Q16 state, Q12 out"),
        ("M4B_TIGHT_64B_Q14", P.pow2_p1_mid16, R.r5_16_2nr_q16, P.log2_sigmoid_l5_composed_p1, 0, 18, 16384.0, False, False, False, "P1(64B)+R5(32B)+L5(V5), Q16 state, Q14 out"),
        ("M4C_TIGHT_128B_Q14", P.pow2_p3_mid32, R.r7_16_2nr_q20_exactu, P.log2_sigmoid_l5_composed_p3, 0, 18, 16384.0, False, False, False, "P3(128B)+R7(32B,Q20)+L5(V5), Q16 state, Q14 out"),
        ("M4D_TIGHT_128B_Q18S_Q14", P.pow2_p3_mid32, R.r7_16_2nr_q20_exactu, P.log2_sigmoid_l5_composed_p3, 2, 18, 16384.0, False, False, False, "P3(128B)+R7(32B,Q20)+L5(V5), Q18 state, Q14 out"),
        ("M5_CHRONOCYTE_SHIFT", P.pow2_p1_mid16, R.r5_16_2nr_q16, P.log2_sigmoid_l5_composed_p1, 0, 20, 4096.0, False, False, True, "Mul-free shift-only decay gate (nearest 2^-s)"),
        ("M_NEG_NOCLAMP", P.pow2_p0, R.r2_16_2nr, P.log2_sigmoid_l0, 0, 20, 4096.0, True, False, False, "Ablation: clamp m<0 floor to 1.0"),
        ("M_NEG_NOFLOOR1", P.pow2_p0, R.r2_16_2nr, P.log2_sigmoid_l0, 0, 20, 4096.0, False, True, False, "Ablation: no 1.0 floor for m>=0"),
    ]

    variant_results = []
    bitwidth_audit = {}

    for (
        name, pfn, rfn, lfn, st_ex, out_sh, out_scale,
        noclamp, nofloor1, chrono, desc
    ) in configs:
        track_stats = name in ("M0_Q12_2NR_BASE", "M3_STATE_Q18_R12", "M4_TIGHT_64B_Q12", "M4C_TIGHT_128B_Q14", "M4D_TIGHT_128B_Q18S_Q14")
        stats = None
        if track_stats:
            BIG = 1 << 200
            stats = {
                k: [BIG, -BIG]
                for k in (
                    "n_state", "C_state", "nq_acc", "cq_acc", "floor_q",
                    "denom_q", "prod", "f_til_mul_C", "i_til_mul_vk",
                    "o_mul_ratio", "m_b2_q12", "rcp_sh",
                )
            }

        per_group: dict[str, dict] = {}
        global_max_err = 0.0
        global_min_cos = 1.0
        global_cos_sum = 0.0
        global_cos_cnt = 0
        global_max_blowup_ratio = 0.0
        global_blowup_at = ""
        global_max_seq_ratio = 0.0
        global_min_nq_seen = 1e9

        for suite in suites:
            g = suite["group"]
            if g not in per_group:
                per_group[g] = {
                    "cos_sum": 0.0, "cos_cnt": 0, "min_cos": 1.0,
                    "max_err": 0.0, "max_blowup_ratio": 0.0, "max_seq_ratio": 0.0,
                    "max_abs_hf": 0.0, "max_abs_hz": 0.0,
                    "qk_cos_sum": 0.0, "qk_cos_cnt": 0, "qk_min_cos": 1.0,
                    "qk_max_err": 0.0,
                }
            pg = per_group[g]
            D, T = suite["D"], suite["T"]
            C_st = [[0] * D for _ in range(D)]
            n_st = [0] * D
            m_st = 0
            h_ref, nq_ref, _ = refs[suite["name"]]
            h_ref_qk, _, _ = refs_qk[suite["name"]]
            if g == "near_zero_nq":
                global_min_nq_seen = min(global_min_nq_seen, min(nq_ref))

            seq_max_hf = 0.0
            seq_max_hz = 0.0
            for t in range(T):
                k_sc = [rs(x, 2) for x in suite["K"][t]]
                hz_q, m_st = MLstmVariants.step_param(
                    suite["Q"][t], k_sc, suite["V"][t],
                    suite["Ip"][t] * LOG2E,
                    suite["Fp"][t] * LOG2E,
                    suite["Op"][t] * LOG2E,
                    C_st, n_st, m_st, t == 0,
                    pfn, rfn, lfn, st_ex, out_sh,
                    noclamp, nofloor1, chrono, stats,
                )
                hz = [x / out_scale for x in hz_q]
                hf = h_ref[t]
                hf_qk = h_ref_qk[t]
                mh = max(abs(x) for x in hf)
                mz = max(abs(x) for x in hz)
                if mh > seq_max_hf:
                    seq_max_hf = mh
                if mz > seq_max_hz:
                    seq_max_hz = mz
                na = math.sqrt(sum(x * x for x in hf))
                nb = math.sqrt(sum(x * x for x in hz))
                if na > 1e-2 and nb > 1e-2:
                    cval = sum(x * y for x, y in zip(hf, hz)) / (na * nb)
                    pg["cos_sum"] += cval
                    pg["cos_cnt"] += 1
                    pg["min_cos"] = min(pg["min_cos"], cval)
                    global_cos_sum += cval
                    global_cos_cnt += 1
                    global_min_cos = min(global_min_cos, cval)
                na_qk = math.sqrt(sum(x * x for x in hf_qk))
                if na_qk > 1e-2 and nb > 1e-2:
                    cval_qk = sum(x * y for x, y in zip(hf_qk, hz)) / (na_qk * nb)
                    pg["qk_cos_sum"] += cval_qk
                    pg["qk_cos_cnt"] += 1
                    pg["qk_min_cos"] = min(pg["qk_min_cos"], cval_qk)
                step_err_qk = max(abs(a - b) for a, b in zip(hf_qk, hz))
                pg["qk_max_err"] = max(pg["qk_max_err"], step_err_qk)
                step_err = max(abs(a - b) for a, b in zip(hf, hz))
                pg["max_err"] = max(pg["max_err"], step_err)
                global_max_err = max(global_max_err, step_err)
                if na > 1e-6:
                    rat = nb / na
                    pg["max_blowup_ratio"] = max(pg["max_blowup_ratio"], rat)
                    if rat > global_max_blowup_ratio:
                        global_max_blowup_ratio = rat
                        global_blowup_at = f"{suite['name']}:t={t}"

            pg["max_abs_hf"] = max(pg["max_abs_hf"], seq_max_hf)
            pg["max_abs_hz"] = max(pg["max_abs_hz"], seq_max_hz)
            if seq_max_hf > 0.0:
                sr = seq_max_hz / seq_max_hf
                pg["max_seq_ratio"] = max(pg["max_seq_ratio"], sr)
                global_max_seq_ratio = max(global_max_seq_ratio, sr)

        groups_out = {}
        for g, pg in per_group.items():
            groups_out[g] = {
                "mean_cos": (pg["cos_sum"] / pg["cos_cnt"]) if pg["cos_cnt"] else None,
                "min_cos": pg["min_cos"] if pg["cos_cnt"] else None,
                "max_err": pg["max_err"],
                "qk_mean_cos": (pg["qk_cos_sum"] / pg["qk_cos_cnt"]) if pg["qk_cos_cnt"] else None,
                "qk_min_cos": pg["qk_min_cos"] if pg["qk_cos_cnt"] else None,
                "qk_max_err": pg["qk_max_err"],
                "max_step_norm_ratio": pg["max_blowup_ratio"],
                "max_seq_peak_ratio": pg["max_seq_ratio"],
            }

        variant_results.append({
            "name": name,
            "desc": desc,
            "state_q": 16 + st_ex,
            "out_q": 32 - out_sh,
            "all_mean_cos": (global_cos_sum / global_cos_cnt) if global_cos_cnt else None,
            "all_min_cos": global_min_cos,
            "all_max_err": global_max_err,
            "max_step_norm_ratio": global_max_blowup_ratio,
            "max_step_norm_ratio_at": global_blowup_at,
            "max_seq_peak_ratio": global_max_seq_ratio,
            "groups": groups_out,
        })

        if stats is not None:
            bw = {}
            for k, (lo, hi) in stats.items():
                if lo > hi:
                    continue
                bw[k] = {
                    "min": lo,
                    "max": hi,
                    "signed_bits": signed_bits_needed(lo, hi),
                    "unsigned_bits": max(abs(lo), abs(hi)).bit_length(),
                }
            bitwidth_audit[name] = bw

    # Note: compare exact k_scaled rounding mismatch (spec FP64 uses x/1024.0 while ZF uses rshift_sym(x,2)/256.0)
    k_round_max_diff = max(abs((x / 1024.0) - (rs(x, 2) / 256.0)) for x in range(-192, 193))

    return {
        "spec_baseline_check": spec_baseline_check,
        "spec_k_rounding_note_max_diff": k_round_max_diff,
        "near_zero_nq_min_abs_nq_fp64": min(min(refs[s["name"]][1]) for s in suites if s["group"] == "near_zero_nq"),
        "variants": variant_results,
        "bitwidth_audit": bitwidth_audit,
    }


def main() -> None:
    ast_report = verify_all_runtime_kernels_strict()
    print("[HYGIENE] AST strict check:")
    for cname, rep in ast_report.items():
        print(f"  {cname}: zero_float={rep['zero_float']} | zero_div={rep['zero_div']} | math_refs={rep['math_refs']}")
        assert rep["zero_float"] == 0 and rep["zero_div"] == 0 and rep["math_refs"] == 0

    spec_mlstm, spec_step_l, spec_patch = generate_spec_stream()

    log2_res = run_log2_tournament(spec_step_l, spec_patch)
    rcp_res = run_rcp_tournament()
    pow2_act_res = run_pow2_and_act_tournament()
    mlstm_res = run_mlstm_tournament(spec_mlstm)

    print(f"\n[1] log2_pos_q12_nodiv (spec hello baseline err={log2_res['spec_hello_baseline_err_b']:.4f} b):")
    for v in log2_res["variants"]:
        pf = v["patch_with_fp64_pow2"]
        p0 = v["patch_with_p0_pow2"]
        p1 = v["patch_with_p1_mid16_pow2"]
        p3 = v["patch_with_p3_mid32_pow2"]
        print(
            f"  {v['name']:22s} | ROM={v['rom_bytes']:2d}B | muls={v['muls_per_call']} | f0={int(v['f0_exact'])} "
            f"| mant mean={v['mantissa_mean_err_bits']:.6f} max={v['mantissa_max_err_bits']:.6f} b ({v['mantissa_max_q12_int_diff']} LSB) "
            f"| carry={v['carry_edge_max_err_bits']:.5f}b "
            f"| hello(fp64/P0/P1/P3)={pf['spec_hello_err_b']:.4f}/{p0['spec_hello_err_b']:.4f}/{p1['spec_hello_err_b']:.4f}/{p3['spec_hello_err_b']:.4f} "
            f"| p100_max(fp64/P0/P1/P3)={pf['p100_max_err_b']:.4f}/{p0['p100_max_err_b']:.4f}/{p1['p100_max_err_b']:.4f}/{p3['p100_max_err_b']:.4f}"
        )
    print("  [pow2 isolation w/ FP64 log2]:")
    for k, d in log2_res["pow2_isolation_with_fp64_log2"].items():
        print(f"    {k:20s}: hello={d['spec_hello_err_b']:.5f} b | p100 mean={d['p100_mean_err_b']:.5f} max={d['p100_max_err_b']:.5f} b")

    print(f"\n[2] rcp_u32 (n={rcp_res['n_values']} in [{rcp_res['range'][0]}, {rcp_res['range'][1]}]):")
    for v in rcp_res["variants"]:
        print(
            f"  {v['name']:22s} | ROM={v['rom_bytes']:2d}B | muls={v['muls_per_call']} "
            f"| max_rel={v['max_rel_err']:.3e} (@{v['max_rel_err_at_val']}) "
            f"| max_ulp_out={v['max_ulp_out']:.3f} | ulp_q15_eq={v['max_ulp_q15_equiv']:.3f} "
            f"| v*y_bits={v['max_val_times_y_bits']}"
        )

    print("\n[3a] pow2_neg_q16 (all delta_q12 in 0..69632):")
    for v in pow2_act_res["pow2_neg_q16"]:
        print(
            f"  {v['name']:18s} | ROM={v['rom_bytes_u16']:3d}B | fits_u16={str(v['fits_u16_all']):5s} (b0={v['base0']}) "
            f"| mean={v['mean_abs_q16_lsb']:.3f} max={v['max_abs_q16_lsb']:.3f} LSB (@{v['max_abs_at_delta_q12']}) "
            f"| q0_rel={v['max_q0_rel_err']:.3e} | non_mono={v['non_monotonic_steps']}"
        )
    print("[3b] sigmoid_b2_q16:")
    for v in pow2_act_res["sigmoid_b2_q16"]:
        print(f"  {v['name']:12s} | mean={v['mean_abs_err']:.6f} | max={v['max_abs_err']:.6f} ({v['max_q16_lsb']:.2f} Q16 LSB @{v['max_at_x_b2_q12']})")
    print("[3c] softcap_15_b2_q12:")
    for v in pow2_act_res["softcap_15_b2_q12"]:
        print(f"  {v['name']:12s} | mean={v['mean_abs_err_bits']:.6f} b | max={v['max_abs_err_bits']:.6f} b / {v['max_abs_err_nats']:.6f} nat ({v['max_q12_lsb']:.2f} Q12 LSB @{v['max_at_x_b2_q12']})")
    print("[3d] log2_sigmoid_b2_q12:")
    for v in pow2_act_res["log2_sigmoid_b2_q12"]:
        print(f"  {v['name']:20s} | extraROM={v['extra_rom_bytes']:2d}B | muls={v['muls_per_call']} | mean={v['mean_abs_err_bits']:.6f} b | max={v['max_abs_err_bits']:.6f} b ({v['max_q12_lsb']:.2f} Q12 LSB @{v['max_at_x_b2_q12']})")

    sb = mlstm_res["spec_baseline_check"]
    print(f"\n[4a] mLSTM_ZF vs SPEC FP64 (x/1024.0) (spec check: mean_cos={sb['mean_cos']:.6f} | min_cos={sb['min_cos']:.6f} | max|err|={sb['max_err']:.6f}):")
    print(f"     (near_zero_nq min |n^T q| fp64 = {mlstm_res['near_zero_nq_min_abs_nq_fp64']:.3e} | k_round_max_diff={mlstm_res['spec_k_rounding_note_max_diff']:.6f})")
    def _fmt(val, prec):
        return "None" if val is None else f"{val:.{prec}f}"
    for v in mlstm_res["variants"]:
        gs = v["groups"]
        sp = gs["spec_20261222"]
        s8 = gs["stress_8seed"]
        ni = gs["neg_init_burst"]
        nz = gs["near_zero_nq"]
        d3 = gs["d32_t256"]
        print(
            f"  {v['name']:24s} | spec={_fmt(sp['mean_cos'],6)}/{sp['max_err']:.5f} "
            f"| s8={_fmt(s8['min_cos'],5)}/{s8['max_err']:.5f} "
            f"| neg={_fmt(ni['min_cos'],5)}/{ni['max_err']:.5f} "
            f"| nz={_fmt(nz['min_cos'],5)}/{nz['max_err']:.5f} "
            f"| d32={_fmt(d3['min_cos'],5)}/{d3['max_err']:.5f} "
            f"| blowup={v['max_step_norm_ratio']:.2f}x@{v['max_step_norm_ratio_at']} (seq={v['max_seq_peak_ratio']:.2f}x)"
        )

    print("\n[4b] mLSTM_ZF vs KERNEL-ONLY FP64 (same k_scaled_q8/256.0 input — isolates arithmetic error!):")
    for v in mlstm_res["variants"]:
        gs = v["groups"]
        sp = gs["spec_20261222"]
        s8 = gs["stress_8seed"]
        ni = gs["neg_init_burst"]
        nz = gs["near_zero_nq"]
        d3 = gs["d32_t256"]
        print(
            f"  {v['name']:24s} | spec={_fmt(sp['qk_mean_cos'],6)}/{sp['qk_max_err']:.6f} "
            f"| s8={_fmt(s8['qk_min_cos'],5)}/{s8['qk_max_err']:.6f} "
            f"| neg={_fmt(ni['qk_min_cos'],5)}/{ni['qk_max_err']:.6f} "
            f"| nz={_fmt(nz['qk_min_cos'],5)}/{nz['qk_max_err']:.6f} "
            f"| d32={_fmt(d3['qk_min_cos'],5)}/{d3['qk_max_err']:.6f}"
        )

    print("\n[5] Worst-Case Signed Bit-Widths:")
    for vname in ("M0_Q12_2NR_BASE", "M3_STATE_Q18_R12", "M4C_TIGHT_128B_Q14", "M4D_TIGHT_128B_Q18S_Q14"):
        print(f"  {vname}:")
        for k, d in mlstm_res["bitwidth_audit"][vname].items():
            print(f"    {k:14s}: signed={d['signed_bits']:2d}b | min={d['min']} | max={d['max']}")

    out_payload = {
        "ast_hygiene": ast_report,
        "t1_log2_pos_q12_nodiv": log2_res,
        "t2_rcp_u32": rcp_res,
        "t3_pow2_and_activations": pow2_act_res,
        "t4_mlstm_zf": mlstm_res,
    }
    OUT_JSON.write_text(json.dumps(out_payload, indent=2), encoding="utf-8")
    print(f"\nSaved {OUT_JSON}")


if __name__ == "__main__":
    main()
