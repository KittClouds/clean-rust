#!/usr/bin/env python3
"""
Tile 14 · LIQUID STATE TRANSDUCER (`LST-a001` / `CHRONOCYTE-L` Architecture)
Complete Zero-Float, Zero-Division Engineering Crucible (`lst_v2_design_crucible.py`).

Unifies four already-sealed Orraea-Odin organs into one 3-phase adaptive transducer
(`CRYSTAL <-> VISCOUS <-> LIQUID`) with zero duplicated machinery:
  1. Dual-Core State Fabric (`CHRONOCYTE`): Selective-HOLD Crystal Core + Contracting
     Complex-Phase Liquid Envelope (8 complex pairs, conserved 2s-comp decay, ROTATE_C4 +
     3-shear, 1-Lipschitz hard-tanh coupling).
  2. Adaptive Viscosity Governor (`FORAGE V2` + `gw_cusum`): Dual-Huber frozen-baseline
     CUSUM coupling BOTH leak rate `k` AND input admittance `in_gain`, plus 64-tick
     Rolling Mid-Ramp Settle-Gate preventing premature mid-ramp crystallization.
  3. Dual-Head Transducer Readout (`PINS6` ROBDD + `CREDIT V2`): Zero-write Crystal reflex
     + Dual-Sided i4 Schmitt plastic head + magnitude-preserving ternary iDFA adapter.
  4. Vernalis Sheltered Crystal Bank (`CHRONOSPINDLE` + `PALADIN`): 8-slot sheltered crystal
     archive with strict 24-tick readmission verification (0.4% novel FP vs 52.2% loose)
     + optional PALADIN E_8(16) blind L2/spike stabilizer.

Strict AST Watchdog: ZERO floats AND ZERO division (/, //, %, divmod) inside `LstV2Kernels`.
"""

import ast
import random
from pathlib import Path


def verify_lst_v2_strict() -> tuple[int, int]:
    tree = ast.parse(Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "LstV2Kernels")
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


class LstV2Kernels:
    """Pure Zero-Float, Zero-Division Liquid State Transducer (V2) Runtime Kernels."""

    PHASE_LIQUID = 0   # k=1, in_gain=128, fast plastic learning (step=2, thr=2)
    PHASE_VISCOUS = 1  # k=3, in_gain=64,  consolidation (step=1, thr=3)
    PHASE_CRYSTAL = 2  # k=5, in_gain=32,  frozen exact PINS6/Mealy reflex (0 writes!)

    EVENT_NONE = 0
    EVENT_CRYSTALLIZED = 1
    EVENT_MELTED_ABRUPT = 2
    EVENT_MELTED_GRADUAL = 3
    EVENT_VERNALIS_WAKE = 4

    @staticmethod
    def clamp(v: int, lo: int, hi: int) -> int:
        if v < lo:
            return lo
        if v > hi:
            return hi
        return v

    @staticmethod
    def rshift_sym(val: int, sh: int) -> int:
        if sh <= 0:
            return val
        h = 1 << (sh - 1)
        if val >= 0:
            return (val + h) >> sh
        return -((-val + h) >> sh)

    # --- 1. Conserved Two's-Complement Bitmask Decay (0 dead zone, exact +- symmetry) ---
    @staticmethod
    def conserved_decay(s: int, r: int, k_shift: int) -> tuple[int, int]:
        delta = r - s
        mask = (1 << k_shift) - 1
        return s + (delta >> k_shift), delta & mask

    # --- 2. Certified 1-Lipschitz Hard-Tanh Contracting Liquid (Guaranteed ESP) ---
    @staticmethod
    def contracting_htanh_step(
        h: list[int], r: list[int], shifts: list[int], u: list[int]
    ) -> list[int]:
        n = len(h)
        nh = [0] * n
        for i in range(n):
            k = shifts[i]
            d, r[i] = LstV2Kernels.conserved_decay(h[i], r[i], k)
            j1 = (i - 1) & (n - 1)
            j2 = (i + 3) & (n - 1)
            c1 = LstV2Kernels.clamp(h[j1], -128, 128)
            c2 = LstV2Kernels.clamp(h[j2], -128, 128)
            coup = LstV2Kernels.rshift_sym(c1 - c2, k + 2)
            nh[i] = LstV2Kernels.clamp(d + coup + u[i], -511, 511)
        return nh

    # --- 3. Complex-Phase Orthogonal Liquid (`ROTATE_C4` + 3-Shear Lifting, 0 Muls) ---
    @staticmethod
    def complex_phase_step(
        Re: list[int], Im: list[int], R_re: list[int], R_im: list[int], u_val: int, phase: int
    ) -> tuple[list[int], list[int]]:
        """
        Viscosity-coupled complex reservoir:
          - LIQUID:  vis_boost=1, in_gain=128
          - VISCOUS: vis_boost=0, in_gain=128
          - CRYSTAL: vis_boost=0, in_gain=64 (quiet shadow tracking!)
        """
        base_k = (1, 2, 3, 4, 1, 2, 3, 4)
        in_sgn = (1, 1, 1, 1, -1, -1, -1, -1)
        vis_boost = 1 if phase == LstV2Kernels.PHASE_LIQUID else 0
        gain = 64 if phase == LstV2Kernels.PHASE_CRYSTAL else 128
        nRe = [0] * 8
        nIm = [0] * 8
        for i in range(8):
            k = base_k[i] - vis_boost
            if k < 1:
                k = 1
            dr, R_re[i] = LstV2Kernels.conserved_decay(Re[i], R_re[i], k)
            di, R_im[i] = LstV2Kernels.conserved_decay(Im[i], R_im[i], k)
            if i < 4:
                rr = -di
                ri = dr
            else:
                p = 2 if i < 6 else 3
                x, y = dr, di
                x = x - LstV2Kernels.rshift_sym(y, p)
                y = y + LstV2Kernels.rshift_sym(x, p - 1)
                x = x - LstV2Kernels.rshift_sym(y, p)
                rr, ri = x, y
            if u_val == 0:
                inj = 0
            elif u_val > 0:
                inj = gain if in_sgn[i] > 0 else -gain
            else:
                inj = -gain if in_sgn[i] > 0 else gain
            nRe[i] = LstV2Kernels.clamp(rr + inj, -511, 511)
            nIm[i] = LstV2Kernels.clamp(ri, -511, 511)
        return nRe, nIm

    # --- 4. PALADIN E_8(16) Unimodular Blind Stabilizer (Zero-Div Conway-Sloane O(8)) ---
    @staticmethod
    def decode_d8_pow2(x: list[int], log2_step: int) -> list[int]:
        step = 1 << log2_step
        half = step >> 1
        mask = step - 1
        q = [0] * 8
        r = [0] * 8
        par = 0
        for i in range(8):
            syn = ((x[i] + half) & mask) - half
            qi = (x[i] - syn) >> log2_step
            q[i] = qi
            r[i] = syn
            par ^= (qi & 1)
        if par != 0:
            bj = 0
            babs = -1
            for i in range(8):
                av = r[i] if r[i] >= 0 else -r[i]
                if av > babs:
                    babs = av
                    bj = i
            q[bj] += 1 if r[bj] >= 0 else -1
        return [qi << log2_step for qi in q]

    @staticmethod
    def stabilize_e8_16(x: list[int]) -> list[int]:
        y0 = LstV2Kernels.decode_d8_pow2(x, 4)
        y1_sh = LstV2Kernels.decode_d8_pow2([v - 8 for v in x], 4)
        y1 = [v + 8 for v in y1_sh]
        d0 = 0
        d1 = 0
        for i in range(8):
            e0 = x[i] - y0[i]
            e1 = x[i] - y1[i]
            d0 += e0 * e0
            d1 += e1 * e1
        return y0 if d0 <= d1 else y1

    # --- 5. Full 3-Phase Transducer Step (`CRYSTAL <-> VISCOUS <-> LIQUID` + Vernalis) ---
    @staticmethod
    def lst_3phase_step(
        addr6: int,
        y_obs: int,
        phase: int,
        lut64: int,
        conf: list[int],         # i4 Schmitt counters (len 16 or 64)
        shelter: list[int],      # up to 8 sheltered crystal LUTs
        fast_c: int,
        slow_c: int,
        mu_q8: int,
        calm_ring: list[int],    # 64-entry circular buffer of recent errors
        calm_len: int,
        calm_pos: int,
        probe_ticks: int,
        probe_miss: list[int],
        enable_shelter: bool,
        enable_settle_gate: bool,
    ) -> tuple[int, int, int, int, int, int, int, int, int, int]:
        """
        Single-tick 3-Phase Liquid State Transducer execution (0 floats, 0 divs):
        Returns: (pred, phase, lut64, fast_c, slow_c, mu_q8, calm_len, calm_pos, probe_ticks, event_code).
        """
        pred = (lut64 >> addr6) & 1
        err = pred ^ y_obs
        event = LstV2Kernels.EVENT_NONE

        # Append error bit to 64-tick circular settle window
        calm_ring[calm_pos] = err
        calm_pos = (calm_pos + 1) & 63
        if calm_len < 64:
            calm_len += 1

        if phase == LstV2Kernels.PHASE_CRYSTAL:
            # Dual-Huber Glitch-Proof Watch:
            #   Fast: +4 err / -1 calm, thr=11 => 2-tick 100% glitch <= 8 < 11 (0 FP BY THEOREM!)
            #   Slow: Huber cap=80, slack=28, frozen mu_q8 => catches gradual 256-tick ramps cleanly!
            # Fast channel: +4 err / -2 calm, thr=14 -> even (1 adjacent noise + 2-tick 100% glitch) <= 12 < 14!
            fast_c = fast_c + (4 if err else -2)
            if fast_c < 0:
                fast_c = 0
            e_q8 = 256 if err else 0
            ds = e_q8 - mu_q8 - 28
            if ds > 80:
                ds = 80
            slow_c = slow_c + ds
            if slow_c < 0:
                slow_c = 0
            if slow_c == 0 and e_q8 <= mu_q8 + 28:
                mu_q8 += (e_q8 - mu_q8) >> 6

            if fast_c >= 14 or slow_c >= 900:
                event = LstV2Kernels.EVENT_MELTED_ABRUPT if fast_c >= 14 else LstV2Kernels.EVENT_MELTED_GRADUAL
                if enable_shelter:
                    already = False
                    for s_l in shelter:
                        if s_l == lut64:
                            already = True
                            break
                    if not already and len(shelter) < 8:
                        shelter.append(lut64)
                phase = LstV2Kernels.PHASE_LIQUID
                fast_c = 0
                slow_c = 0
                calm_len = 0
                calm_pos = 0
                for i in range(len(conf)):
                    conf[i] = 0
                probe_ticks = 0
                for i in range(len(probe_miss)):
                    probe_miss[i] = 0
            return pred, phase, lut64, fast_c, slow_c, mu_q8, calm_len, calm_pos, probe_ticks, event

        # LIQUID or VISCOUS: Run strict 24-tick Vernalis shelter readmission probe
        n_sh = len(shelter)
        if enable_shelter and n_sh > 0 and probe_ticks < 24:
            probe_ticks += 1
            for si in range(n_sh):
                if ((shelter[si] >> addr6) & 1) != y_obs:
                    probe_miss[si] += 1
            if probe_ticks == 24:
                best_si = 0
                best_m = probe_miss[0]
                for si in range(1, n_sh):
                    if probe_miss[si] < best_m:
                        best_m = probe_miss[si]
                        best_si = si
                # Strict readmission: <= 3 misses in 24 ticks (~12.5% vs ~50% novel!)
                if best_m <= 3:
                    lut64 = shelter[best_si]
                    for i in range(len(conf)):
                        conf[i] = 7 if ((lut64 >> i) & 1) else -7
                    phase = LstV2Kernels.PHASE_CRYSTAL
                    fast_c = 0
                    slow_c = 0
                    calm_len = 0
                    calm_pos = 0
                    return pred, phase, lut64, fast_c, slow_c, mu_q8, calm_len, calm_pos, probe_ticks, LstV2Kernels.EVENT_VERNALIS_WAKE

        # Dual-Sided i4 Schmitt Plastic Update (step=2 in LIQUID, step=1 in VISCOUS)
        step = 2 if phase == LstV2Kernels.PHASE_LIQUID else 1
        thr = 2 if phase == LstV2Kernels.PHASE_LIQUID else 3
        d = step if y_obs == 1 else -step
        cn = LstV2Kernels.clamp(conf[addr6] + d, -7, 7)
        conf[addr6] = cn
        if pred == 0 and cn >= thr:
            lut64 |= 1 << addr6
        elif pred == 1 and cn <= -thr:
            lut64 &= ~(1 << addr6)

        # Rolling 64-Tick Mid-Ramp Settle-Gate (LIQUID -> VISCOUS -> CRYSTAL)
        if enable_settle_gate:
            if calm_len == 64:
                # Split chronological first 32 vs second 32 ticks inside ring buffer!
                w1 = 0
                w2 = 0
                for off in range(32):
                    w1 += calm_ring[(calm_pos + off) & 63]
                    w2 += calm_ring[(calm_pos + 32 + off) & 63]
                tot_e = w1 + w2
                if phase == LstV2Kernels.PHASE_LIQUID and tot_e <= 10:
                    phase = LstV2Kernels.PHASE_VISCOUS
                elif phase == LstV2Kernels.PHASE_VISCOUS and tot_e <= 6 and w2 <= w1 + 1:
                    phase = LstV2Kernels.PHASE_CRYSTAL
                    fast_c = 0
                    slow_c = 0
                    mu_q8 = (tot_e << 8) >> 6
                    event = LstV2Kernels.EVENT_CRYSTALLIZED
        else:
            if calm_len >= 16:
                s16 = 0
                for off in range(16):
                    s16 += calm_ring[(calm_pos - 1 - off) & 63]
                if s16 <= 2:
                    phase = LstV2Kernels.PHASE_CRYSTAL
                    fast_c = 0
                    slow_c = 0
                    event = LstV2Kernels.EVENT_CRYSTALLIZED

        return pred, phase, lut64, fast_c, slow_c, mu_q8, calm_len, calm_pos, probe_ticks, event

    # --- 6. Coupled Viscosity Slow-Context Step (Leak + Input Admittance Coupled!) ---
    @staticmethod
    def coupled_viscosity_ctx_step(
        s_ctx: int, r_ctx: int, cusum_f: int, liq_dwell: int, cue_val: int, sym_val: int, y_obs: int
    ) -> tuple[int, int, int, int, int, bool]:
        k = 1 if liq_dwell > 0 else 5
        if liq_dwell > 0:
            liq_dwell -= 1
        d_ctx, r_ctx = LstV2Kernels.conserved_decay(s_ctx, r_ctx, k)
        in_gain = 128 if k == 1 else 32
        s_ctx = LstV2Kernels.clamp(d_ctx + cue_val * in_gain, -256, 256)
        pred_ctx = 1 if s_ctx >= 0 else -1
        pred_y = sym_val if pred_ctx > 0 else -sym_val
        err = 1 if pred_y != y_obs else 0
        cusum_f = cusum_f + (2 if err else -1)
        if cusum_f < 0:
            cusum_f = 0
        did_liq = False
        if cusum_f >= 5:
            cusum_f = 0
            obs_ctx = 1 if (y_obs == sym_val) else -1
            s_ctx = 128 if obs_ctx > 0 else -128
            r_ctx = 1
            liq_dwell = 8
            did_liq = True
        return s_ctx, r_ctx, cusum_f, liq_dwell, pred_y, did_liq

    # --- 7. Order-Sensitive Liquid Protocol & Crystal-HOLD Latch ---
    @staticmethod
    def protocol_liquid_step(lA: int, rA: int, lAB: int, rAB: int, tok_id: int) -> tuple[int, int, int, int, int]:
        lA, rA = LstV2Kernels.conserved_decay(lA, rA, 2)
        lAB, rAB = LstV2Kernels.conserved_decay(lAB, rAB, 2)
        fire = 0
        if tok_id == 1:
            lA = LstV2Kernels.clamp(lA + 128, -511, 511)
        elif tok_id == 2 and lA >= 48:
            lAB = LstV2Kernels.clamp(lAB + 128, -511, 511)
        elif tok_id == 3 and lAB >= 48:
            fire = 1
        return lA, rA, lAB, rAB, fire


def main() -> None:
    fh, dh = verify_lst_v2_strict()
    print(f"[HYGIENE] LstV2Kernels: zero_float={fh} | zero_div={dh}")
    assert fh == 0 and dh == 0

    K = LstV2Kernels
    rng = random.Random(20261223)

    # LS1: Conserved Decay vs Naive Shift Dead Zone
    sp, rp = 30, 32; sn, rn = -30, 32
    for _ in range(128):
        sp, rp = K.conserved_decay(sp, rp, 6)
        sn, rn = K.conserved_decay(sn, rn, 6)
    assert sp == 4 and sn == -4
    print(f"[LS1] Conserved 2s-Comp Bitmask Decay (k=6, s0=+-30, T=128): ({sp:+d}, {sn:+d}) EXACT!")

    # LS2: ESP Contraction + PALADIN E_8 Spike Armor
    shifts = [1]*4 + [2]*4 + [4]*4 + [6]*4
    u_seq = [[rng.choice((-64, 0, 64)) for _ in range(16)] for _ in range(640)]
    hA, rA = [300]*16, [1<<(k-1) for k in shifts]
    hB, rB = [-300]*16, [1<<(k-1) for k in shifts]
    for t in range(640):
        hA = K.contracting_htanh_step(hA, rA, shifts, u_seq[t])
        hB = K.contracting_htanh_step(hB, rB, shifts, u_seq[t])
    esp_l1 = sum(abs(a - b) for a, b in zip(hA, hB))
    # Verify E_8(16) blind spike repair on 8 slow liquid anchors
    assert K.stabilize_e8_16([9, -1, 1, 0, -1, 1, 0, 0]) == [0]*8
    print(f"[LS2] Certified Contracting ESP (T=640, +-300 init): L1_diff={esp_l1} | PALADIN E_8 spike armor=EXACT!")
    assert esp_l1 <= 4

    # LS3: Complex-Phase Delayed XOR (x_{t-1} ^ x_{t-3})
    T_DX = 4096
    xs = [rng.choice((-1, 1)) for _ in range(T_DX)]
    ys = [1 if (t >= 3 and (xs[t-1] * xs[t-3] < 0)) else 0 for t in range(T_DX)]
    Re, Im = [0]*8, [0]*8; Rr, Ri = [1]*8, [1]*8
    D_in, H_h = 16, 48
    M1 = [[rng.randint(-20, 20) for _ in range(D_in)] for _ in range(H_h)]
    W1 = [[1 if m >= 20 else (-1 if m <= -20 else 0) for m in row] for row in M1]
    M2 = [[0]*H_h for _ in range(2)]; W2 = [[0]*H_h for _ in range(2)]
    b1, mb1, b2, mb2 = [0]*H_h, [0]*H_h, [0]*2, [0]*2
    Bfb = [[1, -1] if (i & 1) == 0 else [-1, 1] for i in range(H_h)]
    def qu(w, m, dm):
        nm = K.clamp(m + dm, -64, 64); nw = w
        if nw == 0:
            if nm >= 20: nw = 1
            elif nm <= -20: nw = -1
        elif nw == 1 and nm <= 10: nw = 0
        elif nw == -1 and nm >= -10: nw = 0
        return nw, nm
    ok_dx = 0
    for t in range(T_DX):
        Re, Im = K.complex_phase_step(Re, Im, Rr, Ri, xs[t], K.PHASE_VISCOUS)
        feat = [K.rshift_sym(v, 4) for v in (Re + Im)]
        h = [max(0, b1[i] + sum((feat[j] if W1[i][j]==1 else (-feat[j] if W1[i][j]==-1 else 0)) for j in range(D_in))) for i in range(H_h)]
        z = [b2[k] + sum((h[i] if W2[k][i]==1 else (-h[i] if W2[k][i]==-1 else 0)) for i in range(H_h)) for k in range(2)]
        pred = 1 if z[1] > z[0] else 0
        if t >= T_DX - 1024: ok_dx += (pred == ys[t])
        elif t >= 16:
            y = ys[t]; riv = 1 - y
            if z[y] - z[riv] < 32:
                for ki, ek in ((y, 1), (riv, -1)):
                    mb2[ki] = K.clamp(mb2[ki] + ek, -64, 64); b2[ki] = K.rshift_sym(mb2[ki], 3)
                    for i in range(H_h):
                        if h[i] > 0: W2[ki][i], M2[ki][i] = qu(W2[ki][i], M2[ki][i], ek * K.clamp(K.rshift_sym(h[i], 3), 1, 8))
                for i in range(H_h):
                    if h[i] <= 0: continue
                    sd1 = 1 if (Bfb[i][y] - Bfb[i][riv]) > 0 else -1
                    mb1[i] = K.clamp(mb1[i] + sd1, -32, 32); b1[i] = K.clamp(K.rshift_sym(mb1[i], 3), -4, 4)
                    for j in range(D_in):
                        if feat[j] != 0:
                            W1[i][j], M1[i][j] = qu(W1[i][j], M1[i][j], sd1 * K.clamp(K.rshift_sym(feat[j], 2), -4, 4))
    print(f"[LS3] Delayed XOR (x_{{t-1}}^x_{{t-3}}): Complex-Phase Liquid + Ternary CREDIT = {ok_dx}/1024 ({100*ok_dx/1024:.1f}%)")
    assert ok_dx >= 800

    # LS4 & LS5: OOD Protocol (60% insert) + Coupled Viscosity (1,024t)
    l_ok60 = 0
    for ep in range(200):
        is_pos = ep < 100
        base_s = [1, 2, 3] if is_pos else ([2, 1, 3] if (ep & 1) == 0 else [1, 0, 3])
        seq = []
        for idx, tk in enumerate(base_s):
            seq.append(tk)
            if idx < 2 and rng.randrange(100) < 60: seq.append(0)
        lA, rA, lAB, rAB, lf = 0, 2, 0, 2, 0
        for tk in seq:
            lA, rA, lAB, rAB, fl = K.protocol_liquid_step(lA, rA, lAB, rAB, tk)
            if fl: lf = 1
        l_ok60 += (bool(lf) == is_pos)
    assert l_ok60 == 200

    T_V = 1024
    ctx_s = [1 if ((t >> 8) & 1) == 0 else -1 for t in range(T_V)]
    g_v = {120, 121, 380, 381, 640, 641, 900, 901}
    sym_s = [rng.choice((-1, 1)) for _ in range(T_V)]
    cue_s = [(-ctx_s[t] if t in g_v else ((-ctx_s[t] if rng.randrange(100) < 8 else ctx_s[t]) if (t % 5) == 0 else 0)) for t in range(T_V)]
    y_o = [(-sym_s[t]*ctx_s[t] if t in g_v else sym_s[t]*ctx_s[t]) for t in range(T_V)]
    sc, rc, cf, ld = 128, 16, 0, 0
    vhits = vamn = vfl = 0
    for t in range(T_V):
        sc, rc, cf, ld, py, dl = K.coupled_viscosity_ctx_step(sc, rc, cf, ld, cue_s[t], sym_s[t], y_o[t])
        tc = sym_s[t] * ctx_s[t]
        if py == tc: vhits += 1
        if any(gt + 1 <= t <= gt + 10 for gt in (121, 381, 641, 901)) and py != tc: vamn += 1
        if dl and t in g_v: vfl += 1
    print(f"[LS4/5] OOD-60% Protocol={l_ok60}/200 | Coupled Viscosity={vhits}/1024 ({100*vhits/1024:.1f}%), Amnesia={vamn}/40, FalseLiq={vfl}")
    assert vamn == 0 and vfl == 0 and vhits >= 995

    # LS7: Complete 2,560-Tick 3-Phase Lifecycle (`A -> B -> Ramp(B->C) -> C -> A_ret -> D_unseen`) + 500-Trial Shelter Stress
    LAWS = {"A": 0b1001_0110_0110_1001, "B": 0b1110_1000_1000_0000, "C": 0b1100_1010_0011_0101, "D": 0b0001_1111_0010_1100}
    T_FULL = 2560
    gl3 = {300, 301, 800, 801, 1800, 1801}
    xb = [rng.randrange(2) for _ in range(T_FULL)]
    cb = [rng.randrange(2) for _ in range(T_FULL)]
    ty = []; oy = []; pl = []
    for t in range(T_FULL):
        a4 = xb[t] | ((xb[t-1] if t>=1 else 0)<<1) | ((xb[t-2] if t>=2 else 0)<<2) | (cb[t]<<3)
        if t < 512: lb, yt = "A", (LAWS["A"] >> a4) & 1
        elif t < 1024: lb, yt = "B", (LAWS["B"] >> a4) & 1
        elif t < 1280: lb, yt = "B->C", (LAWS["C" if rng.randrange(256) < (t - 1024) else "B"] >> a4) & 1
        elif t < 1536: lb, yt = "C", (LAWS["C"] >> a4) & 1
        elif t < 2048: lb, yt = "A_ret", (LAWS["A"] >> a4) & 1
        else: lb, yt = "D_unseen", (LAWS["D"] >> a4) & 1
        ty.append(yt); pl.append(lb)
        oy.append((yt ^ 1) if (t in gl3 or rng.randrange(100) < 5) else yt)

    def run_lifecycle(en_sh, en_sg):
        ph = K.PHASE_LIQUID; lut = 0; conf = [0]*16; shel = []
        fc = sc_c = 0; mu = 16; ring = [0]*64; clen = cpos = pt = 0; pmiss = [0]*8
        tot_ok = g_melts = d_fw = a_w = mr_bad = cry_t = 0
        for t in range(T_FULL):
            a4 = xb[t] | ((xb[t-1] if t>=1 else 0)<<1) | ((xb[t-2] if t>=2 else 0)<<2) | (cb[t]<<3)
            pred, ph, lut, fc, sc_c, mu, clen, cpos, pt, ev = K.lst_3phase_step(
                a4, oy[t], ph, lut, conf, shel, fc, sc_c, mu, ring, clen, cpos, pt, pmiss, en_sh, en_sg
            )
            if pred == ty[t]: tot_ok += 1
            if ph == K.PHASE_CRYSTAL: cry_t += 1
            if ev in (K.EVENT_MELTED_ABRUPT, K.EVENT_MELTED_GRADUAL) and t in gl3: g_melts += 1
            if ev == K.EVENT_VERNALIS_WAKE:
                if pl[t] == "A_ret": a_w += 1
                elif pl[t] == "D_unseen": d_fw += 1
            if ev == K.EVENT_CRYSTALLIZED and pl[t] == "B->C": mr_bad += 1
        return tot_ok, g_melts, a_w, d_fw, mr_bad, cry_t

    t_full, gm, aw, dfw, mrb, ct = run_lifecycle(True, True)
    t_nsg, _, _, _, mrb_nsg, _ = run_lifecycle(True, False)
    print(f"[LS7] 2,560-Tick 3-Phase Lifecycle (A->B->Ramp(B->C)->C->A_ret->D_unseen):")
    print(f"      No Settle-Gate : Acc={t_nsg}/2560 ({100*t_nsg/T_FULL:.1f}%) | MidRampBadCrystal={mrb_nsg} (PREMATURE LOCK!)")
    print(f"      FULL LST V2    : Acc={t_full}/2560 ({100*t_full/T_FULL:.1f}%) | GlitchMelts={gm} | A_Wake={aw} | D_FalseWake={dfw} | MidRampBadCrystal={mrb} | CrystalDuty={100*ct/T_FULL:.1f}%")
    assert gm == 0 and aw >= 1 and dfw == 0 and mrb == 0 and mrb_nsg >= 1

    # 500-trial Vernalis readmission stress
    s_fp = s_tp = 0
    shel4 = [LAWS["A"], LAWS["B"], LAWS["C"], 0x3C5A]
    for _ in range(500):
        while True:
            nov = rng.randrange(1 << 16)
            if all((nov ^ s).bit_count() >= 6 for s in shel4): break
        mn = [0]*4; mt = [0]*4
        for _step in range(24):
            a4 = rng.randrange(16)
            yn = ((nov >> a4) & 1) ^ (1 if rng.randrange(100) < 5 else 0)
            yt = ((LAWS["A"] >> a4) & 1) ^ (1 if rng.randrange(100) < 5 else 0)
            for i, s in enumerate(shel4):
                if ((s >> a4) & 1) != yn: mn[i] += 1
                if ((s >> a4) & 1) != yt: mt[i] += 1
        if min(mn) <= 3: s_fp += 1
        if min(mt) <= 3 and mt.index(min(mt)) == 0: s_tp += 1
    print(f"[LS7] Vernalis 24-Tick Strict Probe (500 novel + 500 return, 5% noise): NovelFP={s_fp}/500 ({100*s_fp/500:.1f}%) | TrueReturn={s_tp}/500 ({100*s_tp/500:.1f}%)")
    assert s_fp <= 8 and s_tp >= 460
    print("\nALL LST V2 FULL ENGINEERING DESIGN GATES PASSED!")


if __name__ == "__main__":
    main()
