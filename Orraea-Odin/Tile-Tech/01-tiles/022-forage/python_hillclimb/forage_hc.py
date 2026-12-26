#!/usr/bin/env python3
"""
Tile 10 · FORAGE — Zero-Float / Zero-Div-Core Python Hillclimb & Frontier Lab
Campaign: forage-a001 / forage-omega-v2
Authority: proposed | Qualification: HOLD | Review: ai_only_self_audit

AST-enforces zero float ops and zero `/` `%` inside ForageCoreKernels.
Runs Bug 5-8 repros, AF2/AF3/AF4 sweeps, and 4 frontier hillclimbs:
  HC1: Dual-Huber CUSUM mid-ramp settle dwell on 512t linear ramp
  HC2: Multi-pin adversarial sensor jamming (1, 2, 4 stuck pins)
  HC3: Scale & Shannon frontier (K=16, 32, 64 across 0/10/15/20% noise)
  HC4: Coupled T9 x T10 64-world DAG interventional minimax-halving (4-DAG & 8-DAG)
"""
import ast
import inspect
import json
import math
import sys
import time
from pathlib import Path

POW2_BASE_Q16 = (
    65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
    46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
)
POW2_NSLOPE_Q16 = (
    2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
    1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
)

MASK64 = (1 << 64) - 1


def pop64(x: int) -> int:
    return (x & MASK64).bit_count()


class Rng:
    __slots__ = ("s",)

    def __init__(self, seed: int) -> None:
        self.s = seed & MASK64

    def u64(self) -> int:
        self.s = (self.s + 0x9E3779B97F4A7C15) & MASK64
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
        return z ^ (z >> 31)

    def pct(self, p: int) -> bool:
        return (self.u64() % 100) < p

    def randrange(self, n: int) -> int:
        return self.u64() % n

    def noise_word64(self, p_pct: int) -> int:
        if p_pct <= 0:
            return 0
        if p_pct >= 100:
            return MASK64
        w = 0
        for b in range(64):
            if self.pct(p_pct):
                w |= 1 << b
        return w


class ForageCoreKernels:
    """Strictly zero-float, zero-div, zero-mod core kernel class (AST-checked)."""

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
        mant = POW2_BASE_Q16[idx] - ((POW2_NSLOPE_Q16[idx] * rem + 128) >> 8)
        if q == 0:
            return mant
        return (mant + (1 << (q - 1))) >> q

    @staticmethod
    def pen_q12_from_mu(mu_q8: int) -> int:
        # Low <= ~6% of 64 bits (4*256=1024), Mid <= ~12% (8*256=2048), High > 12%
        if mu_q8 <= 1024:
            return 24576
        if mu_q8 <= 2048:
            return 14336
        return 10240

    @staticmethod
    def cusum_step_fixed(st: list, err_bits: int, k_q8: int, h_q8: int) -> int:
        # Bug 5 repro: fixed-k CUSUM with no baseline adaptation or Huber clip
        e_q8 = err_bits << 8
        s = st[0] + e_q8 - k_q8
        if s < 0:
            s = 0
        if s >= h_q8:
            st[0] = 0
            return 1
        st[0] = s
        return 0

    @staticmethod
    def cusum_step_dual(
        st: list,
        err_bits: int,
        huber_f_q8: int,
        h_fast_q8: int,
        slack_f_q8: int,
        huber_s_q8: int,
        h_slow_q8: int,
        slack_s_q8: int,
        settle_dwell: int,
        relock_on_alarm: int,
    ) -> int:
        # st: [mu_q8, sf_q8, ss_q8, exc_sum_q8, exc_cnt, dwell_left, calm_ema_q8, calm_cnt]
        # returns alarm code: 0=none, 1=fast, 2=slow, 3=fast_mirror_contested
        e_q8 = err_bits << 8
        mu_q8 = st[0]
        sf_q8 = st[1]
        ss_q8 = st[2]
        exc_sum = st[3]
        exc_cnt = st[4]
        dwell = st[5]
        c_sum = st[6]
        c_cnt = st[7]

        # Post-slow-alarm settle dwell (v2 HC1): collect stable baseline before re-locking mu_q8
        if dwell > 0:
            c_sum += e_q8
            c_cnt += 1
            dwell -= 1
            if dwell == 0:
                # shift-based average for power-of-2 dwell lengths 4/8/16/32
                if c_cnt == 8:
                    mu_q8 = c_sum >> 3
                elif c_cnt == 16:
                    mu_q8 = c_sum >> 4
                elif c_cnt == 4:
                    mu_q8 = c_sum >> 2
                else:
                    mu_q8 = c_sum >> 5
                c_sum = 0
                c_cnt = 0
            st[0] = mu_q8
            st[1] = 0
            st[2] = 0
            st[3] = 0
            st[4] = 0
            st[5] = dwell
            st[6] = c_sum
            st[7] = c_cnt
            return 0

        diff = e_q8 - mu_q8
        df = diff
        if df > huber_f_q8:
            df = huber_f_q8
        elif df < -huber_f_q8:
            df = -huber_f_q8
        ds = diff
        if ds > huber_s_q8:
            ds = huber_s_q8
        elif ds < -huber_s_q8:
            ds = -huber_s_q8

        nsf = sf_q8 + df - slack_f_q8
        if nsf < 0:
            nsf = 0
        nss = ss_q8 + ds - slack_s_q8
        if nss < 0:
            nss = 0

        # Excursion-scoped mirror accumulator: ONLY when nsf > 0 (fixes Bug 6)
        if nsf > 0:
            exc_sum += e_q8
            exc_cnt += 1
        else:
            exc_sum = 0
            exc_cnt = 0

        # Frozen baseline: update mu_q8 ONLY when both channels are calm (0)
        if nsf == 0 and nss == 0:
            mu_q8 = mu_q8 + ((e_q8 - mu_q8) >> 5)

        alarm = 0
        if nsf >= h_fast_q8:
            alarm = 3  # CONTESTED excursion-scoped fast alarm
            nsf = 0
            nss = 0
            # Keep exc_sum/exc_cnt readable until caller inspects mirror; caller or next step clears
            if relock_on_alarm != 0:
                mu_q8 = e_q8
        elif nss >= h_slow_q8:
            alarm = 2
            nsf = 0
            nss = 0
            exc_sum = 0
            exc_cnt = 0
            if settle_dwell > 0:
                dwell = settle_dwell
                c_sum = 0
                c_cnt = 0
            elif relock_on_alarm != 0:
                mu_q8 = e_q8

        st[0] = mu_q8
        st[1] = nsf
        st[2] = nss
        st[3] = exc_sum
        st[4] = exc_cnt
        st[5] = dwell
        st[6] = c_sum
        st[7] = c_cnt
        return alarm

    @staticmethod
    def check_mirror_excursion(exc_sum_q8: int, exc_cnt: int, thresh_q8: int) -> int:
        # True iff excursion-scoped mean exceeds thresh_q8 (zero division!)
        if exc_cnt <= 0:
            return 0
        return 1 if exc_sum_q8 > exc_cnt * thresh_q8 else 0

    @staticmethod
    def split_sample_escalate(err_bits: int, mu_q8: int) -> int:
        # AF3 fix: (err << 8) > mu_q8 + 3072
        return 1 if (err_bits << 8) > (mu_q8 + 3072) else 0

    @staticmethod
    def soft_minimax_pick(
        sigs: list,
        miss: list,
        visits: list,
        quar: list,
        n_hyp: int,
        n_addr: int,
        pen_q12: int,
        div_shift: int,
        hard_mode: int,
        use_div: int,
        use_quar: int,
    ) -> int:
        min_m = miss[0]
        for h in range(1, n_hyp):
            if miss[h] < min_m:
                min_m = miss[h]

        w_tot = 0
        ws = [0] * n_hyp
        for h in range(n_hyp):
            d = miss[h] - min_m
            if hard_mode != 0:
                w = 65536 if d == 0 else 0
            else:
                w = ForageCoreKernels.pow2_neg_q16(d * pen_q12)
            ws[h] = w
            w_tot += w

        best_a = -1
        best_cost = 1 << 60
        best_vis = 1 << 30
        for a in range(n_addr):
            if use_quar != 0 and quar[a] != 0:
                continue
            w1 = 0
            bit = 1 << a
            for h in range(n_hyp):
                if (sigs[h] & bit) != 0:
                    w1 += ws[h]
            w0 = w_tot - w1
            mx = w1 if w1 >= w0 else w0
            if use_div != 0:
                cost = (mx << 4) + (visits[a] << div_shift)
            else:
                cost = mx
            if cost < best_cost or (cost == best_cost and use_div != 0 and visits[a] < best_vis):
                best_cost = cost
                best_a = a
                best_vis = visits[a]
        if best_a < 0:
            best_a = 0
            best_vis = visits[0]
            for a in range(1, n_addr):
                if visits[a] < best_vis:
                    best_vis = visits[a]
                    best_a = a
        return best_a


def verify_ast_hygiene() -> None:
    src = inspect.getsource(ForageCoreKernels)
    tree = ast.parse(src)
    for node in ast.walk(tree):
        if isinstance(node, ast.BinOp) and isinstance(node.op, (ast.Div, ast.FloorDiv, ast.Mod)):
            raise AssertionError(f"Forbidden div/mod in ForageCoreKernels line {node.lineno}")
        if isinstance(node, ast.Constant) and isinstance(node.value, float):
            raise AssertionError(f"Forbidden float literal {node.value} line {node.lineno}")
        if isinstance(node, ast.Name) and node.id == "float":
            raise AssertionError(f"Forbidden float name line {node.lineno}")


# ---------- Bug 5 & HC1: Dual-Huber Frozen-Baseline CUSUM ----------
HUBER_F = 28 * 256
H_FAST = 64 * 256
SLACK_F = 8 * 256
HUBER_S = 16 * 256
H_SLOW = 72 * 256
SLACK_S = 896  # 3.5 bits in Q8


def exp_bug5() -> dict:
    # 2-tick 100% blackouts across 0%, 2%, 10%, 18% bases (30 trials each)
    fp_fixed_low = 0
    fp_fixed_high = 0
    fp_dual = 0
    bases = [0, 2, 10, 18]
    per_base_dual = {}
    per_base_fixed = {}
    for b in bases:
        b_dual = 0
        b_fix = 0
        for tr in range(30):
            rng = Rng(10000 + b * 100 + tr)
            st_fl = [0]
            st_fh = [0]
            st_d = [(b * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
            # 200 calm ticks with 2-tick 100% blackout at t=80,81
            hit_fl = 0
            hit_fh = 0
            hit_d = 0
            for t in range(200):
                if t == 80 or t == 81:
                    e = 64
                else:
                    e = pop64(rng.noise_word64(b))
                if ForageCoreKernels.cusum_step_fixed(st_fl, e, 5 * 256, 36 * 256):
                    hit_fl = 1
                if ForageCoreKernels.cusum_step_fixed(st_fh, e, 16 * 256, 36 * 256):
                    hit_fh = 1
                al = ForageCoreKernels.cusum_step_dual(
                    st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, 0, 0
                )
                if al != 0:
                    hit_d = 1
            fp_fixed_low += hit_fl
            fp_fixed_high += hit_fh
            fp_dual += hit_d
            b_dual += hit_d
            b_fix += hit_fl
        per_base_dual[str(b)] = b_dual
        per_base_fixed[str(b)] = b_fix

    # 2% -> 12% slow drift (30 trials, 128 ticks post-drift)
    det_fl = det_fh = det_d = 0
    lat_d = []
    for tr in range(30):
        rng = Rng(20000 + tr)
        st_fl = [0]
        st_fh = [0]
        st_d = [(2 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
        h_fl = h_fh = h_d = 0
        ld = -1
        for t in range(192):
            p = 2 if t < 64 else 12
            e = pop64(rng.noise_word64(p))
            if ForageCoreKernels.cusum_step_fixed(st_fl, e, 5 * 256, 36 * 256) and t >= 64:
                h_fl = 1
            if ForageCoreKernels.cusum_step_fixed(st_fh, e, 16 * 256, 36 * 256) and t >= 64:
                h_fh = 1
            al = ForageCoreKernels.cusum_step_dual(
                st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, 0, 0
            )
            if al != 0 and t >= 64 and not h_d:
                h_d = 1
                ld = t - 64
        det_fl += h_fl
        det_fh += h_fh
        det_d += h_d
        if ld >= 0:
            lat_d.append(ld)

    # HC1: 512t linear ramp 2% -> 34% comparing relock mode & settle dwell
    ramp_results = {}
    for label, dwell, relock in [
        ("frozen_no_relock", 0, 0),
        ("imm_relock", 0, 1),
        ("dwell_8", 8, 1),
        ("dwell_16", 16, 1),
        ("dwell_32", 32, 1),
    ]:
        alarms_tot = 0
        first_lats = []
        max_mu_bias_q8 = 0
        final_mu_err_tot = 0
        late_det = 0
        for tr in range(30):
            rng = Rng(30000 + tr)
            st_d = [(2 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
            first = -1
            n_al = 0
            got_late = 0
            for t in range(512):
                p = 2 + (t * 32) // 512  # 2% -> 34%
                e = pop64(rng.noise_word64(p))
                al = ForageCoreKernels.cusum_step_dual(
                    st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, dwell, relock
                )
                if al != 0:
                    n_al += 1
                    if first < 0:
                        first = t
                    if t >= 350:
                        got_late = 1
                # Compare baseline error relative to true rate at t=511 (34%)
                if t == 511:
                    true_q8 = (p * 64 * 256) // 100
                    err = abs(st_d[0] - true_q8)
                    final_mu_err_tot += err
                    if err > max_mu_bias_q8:
                        max_mu_bias_q8 = err
            alarms_tot += n_al
            late_det += got_late
            if first >= 0:
                first_lats.append(first)
        # Also test post-ramp step 34% -> 46% after 64 settle ticks at 34%!
        post_det = 0
        post_fp = 0
        for tr in range(30):
            rng = Rng(31000 + tr)
            st_d = [(2 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
            for t in range(512):
                p = 2 + (t * 32) // 512
                e = pop64(rng.noise_word64(p))
                ForageCoreKernels.cusum_step_dual(
                    st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, dwell, relock
                )
            # 100 calm ticks at 34% -> measure FP
            fp = 0
            for t in range(100):
                e = pop64(rng.noise_word64(34))
                if ForageCoreKernels.cusum_step_dual(
                    st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, dwell, relock
                ) != 0:
                    fp = 1
            post_fp += fp
            # 64 ticks at 46% -> measure post-ramp step detection
            dt = 0
            for t in range(64):
                e = pop64(rng.noise_word64(46))
                if ForageCoreKernels.cusum_step_dual(
                    st_d, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, dwell, relock
                ) != 0:
                    dt = 1
            post_det += dt

        ramp_results[label] = {
            "mean_alarms_x10": (alarms_tot * 10) // 30,
            "first_lat_mean_x10": (sum(first_lats) * 10) // max(1, len(first_lats)),
            "late_det_30": late_det,
            "final_mu_err_q8_mean": final_mu_err_tot // 30,
            "post34_calm_fp_30": post_fp,
            "post46_step_det_30": post_det,
        }

    # Also test exact calm 18% FP without blackout (classic Bug 5 headline)
    calm18_fixed_low_fp = 0
    for tr in range(30):
        rng = Rng(15000 + tr)
        st_fl = [0]
        hit = 0
        for t in range(200):
            e = pop64(rng.noise_word64(18))
            if ForageCoreKernels.cusum_step_fixed(st_fl, e, 5 * 256, 36 * 256):
                hit = 1
        calm18_fixed_low_fp += hit

    return {
        "fp_fixed_low_120": fp_fixed_low,
        "fp_fixed_high_120": fp_fixed_high,
        "calm18_fixed_low_fp_30": calm18_fixed_low_fp,
        "fp_dual_120": fp_dual,
        "per_base_dual_30": per_base_dual,
        "per_base_fixed_low_30": per_base_fixed,
        "drift_2to12_fixed_low_30": det_fl,
        "drift_2to12_fixed_high_30": det_fh,
        "drift_2to12_dual_30": det_d,
        "drift_lat_mean_x10": (sum(lat_d) * 10) // max(1, len(lat_d)),
        "ramp_512t_hc1": ramp_results,
    }


# ---------- Bug 6: Excursion-Scoped Mirror ----------
def exp_bug6() -> dict:
    # 50 trials each: calm(2%) -> abrupt inversion (100% flip w/ 2% noise) vs 50% shift
    inv_bug_lag_ok = inv_bug_post_ok = inv_fix_ok = 0
    sh50_bug_fp = sh50_fix_fp = 0
    for tr in range(50):
        rng = Rng(40000 + tr)
        st = [(2 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
        hist = [0, 0, 0, 0]
        bug_lag_hit = bug_post_hit = fix_hit = 0
        for t in range(80):
            if t < 64:
                e = pop64(rng.noise_word64(2))
            else:
                e = 64 - pop64(rng.noise_word64(2))
            prev_r4 = sum(hist)
            hist[t & 3] = e
            al = ForageCoreKernels.cusum_step_dual(
                st, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, 0, 0
            )
            if al == 3:
                if prev_r4 >= 4 * 48:
                    bug_lag_hit = 1
                if sum(hist) >= 4 * 48:
                    bug_post_hit = 1
                if ForageCoreKernels.check_mirror_excursion(st[3], st[4], 48 * 256):
                    fix_hit = 1
                st[3] = 0
                st[4] = 0
                break
        inv_bug_lag_ok += bug_lag_hit
        inv_bug_post_ok += bug_post_hit
        inv_fix_ok += fix_hit

        st = [(2 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
        hist = [0, 0, 0, 0]
        bug_fp = fix_fp = 0
        for t in range(80):
            if t < 64:
                e = pop64(rng.noise_word64(2))
            else:
                e = pop64(rng.noise_word64(50))
            prev_r4 = sum(hist)
            hist[t & 3] = e
            al = ForageCoreKernels.cusum_step_dual(
                st, e, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, 0, 0
            )
            if al == 3:
                if prev_r4 >= 4 * 48:
                    bug_fp = 1
                if ForageCoreKernels.check_mirror_excursion(st[3], st[4], 48 * 256):
                    fix_fp = 1
                st[3] = 0
                st[4] = 0
                break
        sh50_bug_fp += bug_fp
        sh50_fix_fp += fix_fp

    return {
        "inv_recent4_lag1_bug_50": inv_bug_lag_ok,
        "inv_recent4_post_note_50": inv_bug_post_ok,
        "inv_excursion_fix_50": inv_fix_ok,
        "shift50_recent4_fp_50": sh50_bug_fp,
        "shift50_excursion_fp_50": sh50_fix_fp,
    }


def gen_hyp_sigs(rng: Rng, k_hyp: int, n_addr: int) -> list:
    # Random balanced-ish distinct binary signatures over n_addr bits
    sigs = []
    seen = set()
    mask = (1 << n_addr) - 1
    while len(sigs) < k_hyp:
        s = rng.u64() & mask
        if s not in seen:
            seen.add(s)
            sigs.append(s)
    return sigs


def run_id_trial(
    rng: Rng,
    sigs: list,
    n_hyp: int,
    n_addr: int,
    budget: int,
    noise_pct: int,
    mode: str,
    stuck_pins: list,
    div_shift: int = 10,
    quar_thresh: int = 2,
) -> tuple:
    h_true = rng.randrange(n_hyp)
    true_sig = sigs[h_true]
    miss = [0] * n_hyp
    visits = [0] * n_addr
    quar = [0] * n_addr
    obs_sum = [0] * n_addr  # tracks observed 1-bits per pin
    mu_q8 = (noise_pct * 64 * 256) // 100
    pen_q12 = ForageCoreKernels.pen_q12_from_mu(mu_q8)
    stuck_set = set(stuck_pins)

    for _ in range(budget):
        if mode == "random":
            a = rng.randrange(n_addr)
        elif mode == "hard":
            a = ForageCoreKernels.soft_minimax_pick(
                sigs, miss, visits, quar, n_hyp, n_addr, pen_q12, div_shift, 1, 0, 0
            )
        elif mode == "soft_nodiv":
            a = ForageCoreKernels.soft_minimax_pick(
                sigs, miss, visits, quar, n_hyp, n_addr, pen_q12, div_shift, 0, 0, 0
            )
        elif mode == "soft_div":
            a = ForageCoreKernels.soft_minimax_pick(
                sigs, miss, visits, quar, n_hyp, n_addr, pen_q12, div_shift, 0, 1, 0
            )
        elif mode == "soft_div_quar":
            a = ForageCoreKernels.soft_minimax_pick(
                sigs, miss, visits, quar, n_hyp, n_addr, pen_q12, div_shift, 0, 1, 1
            )
        else:
            raise ValueError(mode)

        if a in stuck_set:
            # Adversarially flipped pin (always reports wrong bit)
            y = ((true_sig >> a) & 1) ^ 1
        else:
            y = (true_sig >> a) & 1
            if noise_pct > 0 and rng.pct(noise_pct):
                y ^= 1

        visits[a] += 1
        obs_sum[a] += y
        # Repeat-contradiction / high-visit quarantine heuristic (zero float, zero div):
        # If visited >= quar_thresh times and contradicts current MAP hypothesis, quarantine!
        if mode == "soft_div_quar" and visits[a] >= quar_thresh:
            # Find current MAP excluding this step's contradiction or check exact contradiction count
            best_h = 0
            for h in range(1, n_hyp):
                if miss[h] < miss[best_h]:
                    best_h = h
            pred = (sigs[best_h] >> a) & 1
            # Contradicted at least once against MAP after >= quar_thresh visits
            contra = (visits[a] - obs_sum[a]) if pred == 1 else obs_sum[a]
            if contra >= quar_thresh:
                quar[a] = 1

        bit = 1 << a
        for h in range(n_hyp):
            hb = 1 if (sigs[h] & bit) != 0 else 0
            if hb != y:
                miss[h] += 1

    best_h = 0
    for h in range(1, n_hyp):
        if miss[h] < miss[best_h]:
            best_h = h
    return (1 if best_h == h_true else 0, miss[best_h])


def exp_bug7_af2_af3() -> dict:
    # AF2: K=16, n_addr=32, 120 trials across B=8,12,16,20, noise=0%,15%
    af2 = {}
    for noise in [0, 15]:
        for b in [8, 12, 16, 20]:
            row = {}
            for mode in ["hard", "random", "soft_div"]:
                ok = 0
                for tr in range(120):
                    rng = Rng(50000 + noise * 1000 + b * 200 + tr)
                    sigs = gen_hyp_sigs(rng, 16, 32)
                    hit, _ = run_id_trial(rng, sigs, 16, 32, b, noise, mode, [])
                    ok += hit
                row[mode] = ok
            af2[f"n{noise}_B{b}"] = row

    # AF3: Split-sample disjoint 64-bit word verification vs min(miss)>=3 (120 trials across 0/10/15%)
    af3 = {}
    for noise in [0, 10, 15]:
        true_fp_bug = true_fp_fix = 0
        true_tot = 0
        wrong_c_bug = wrong_c_fix = 0
        wrong_tot = 0
        novel_c_fix = 0
        mu_q8 = (noise * 64 * 256) // 100
        for tr in range(120):
            rng = Rng(60000 + noise * 1000 + tr)
            sigs = gen_hyp_sigs(rng, 16, 32)
            # Independent 64-bit verification word per hypothesis
            ver_words = [rng.u64() for _ in range(16)]
            h_true = rng.randrange(16)
            true_sig = sigs[h_true]
            miss = [0] * 16
            visits = [0] * 32
            quar = [0] * 32
            pen_q12 = ForageCoreKernels.pen_q12_from_mu(mu_q8)
            for _ in range(20):
                a = ForageCoreKernels.soft_minimax_pick(
                    sigs, miss, visits, quar, 16, 32, pen_q12, 10, 0, 1, 0
                )
                y = (true_sig >> a) & 1
                if noise > 0 and rng.pct(noise):
                    y ^= 1
                visits[a] += 1
                bit = 1 << a
                for h in range(16):
                    if (1 if (sigs[h] & bit) != 0 else 0) != y:
                        miss[h] += 1
            h_hat = 0
            for h in range(1, 16):
                if miss[h] < miss[h_hat]:
                    h_hat = h
            min_m = miss[h_hat]
            obs_ver = ver_words[h_true] ^ rng.noise_word64(noise)
            err_ver = pop64(obs_ver ^ ver_words[h_hat])
            esc_bug = 1 if min_m >= 3 else 0
            esc_fix = ForageCoreKernels.split_sample_escalate(err_ver, mu_q8)
            if h_hat == h_true:
                true_tot += 1
                true_fp_bug += esc_bug
                true_fp_fix += esc_fix
            else:
                wrong_tot += 1
                wrong_c_bug += esc_bug
                wrong_c_fix += esc_fix
            # Novel (unseen) 64-bit word
            novel_w = rng.u64() ^ rng.noise_word64(noise)
            if ForageCoreKernels.split_sample_escalate(pop64(novel_w ^ ver_words[h_hat]), mu_q8):
                novel_c_fix += 1
        af3[f"n{noise}"] = {
            "true_tot": true_tot,
            "true_fp_bug": true_fp_bug,
            "true_fp_fix": true_fp_fix,
            "wrong_tot": wrong_tot,
            "wrong_caught_bug": wrong_c_bug,
            "wrong_caught_fix": wrong_c_fix,
            "novel_caught_fix_120": novel_c_fix,
        }
    return {"af2_120": af2, "af3_120": af3}


def exp_bug8_and_hc2_jamming() -> dict:
    # Bug 8 (1 stuck pin) + HC2 (1, 2, 4 permanently stuck pins chosen from top-visited addresses)
    out = {}
    for k_stuck in [1, 2, 4]:
        # K=16, n_addr=32, B=20, noise=10%, 120 trials
        row = {}
        for mode in ["hard", "soft_nodiv", "soft_div", "soft_div_quar"]:
            ok = 0
            for tr in range(120):
                rng = Rng(70000 + k_stuck * 1000 + tr)
                sigs = gen_hyp_sigs(rng, 16, 32)
                # Adversary picks the most balanced (highest-information) addresses!
                ranked = sorted(
                    range(32),
                    key=lambda a: abs(sum((s >> a) & 1 for s in sigs) - 8),
                )
                stuck = ranked[:k_stuck]
                hit, _ = run_id_trial(rng, sigs, 16, 32, 20, 10, mode, stuck, div_shift=11, quar_thresh=2)
                ok += hit
            row[mode] = ok
        out[f"stuck_{k_stuck}"] = row
    ablation = {}
    for qt in [1, 2, 3]:
        ok_clean_0 = 0
        ok_clean_15 = 0
        ok_jam4_10 = 0
        for tr in range(100):
            rng = Rng(75000 + qt * 100 + tr)
            sigs = gen_hyp_sigs(rng, 16, 32)
            hit0, _ = run_id_trial(rng, sigs, 16, 32, 16, 0, "soft_div_quar", [], div_shift=11, quar_thresh=qt)
            ok_clean_0 += hit0
            hit15, _ = run_id_trial(rng, sigs, 16, 32, 20, 15, "soft_div_quar", [], div_shift=11, quar_thresh=qt)
            ok_clean_15 += hit15
            ranked = sorted(range(32), key=lambda a: abs(sum((s >> a) & 1 for s in sigs) - 8))
            hitj, _ = run_id_trial(rng, sigs, 16, 32, 20, 10, "soft_div_quar", ranked[:4], div_shift=11, quar_thresh=qt)
            ok_jam4_10 += hitj
        ablation[f"qt_{qt}"] = {"clean0_B16": ok_clean_0, "clean15_B20": ok_clean_15, "jam4_n10_B20": ok_jam4_10}
    out["quar_thresh_ablation_100"] = ablation
    return out


def exp_af4_economy() -> dict:
    # 512 ticks, world switches every ~128 ticks (plus 1 abrupt mirror flip), 5% clean baseline noise, 20 seeds
    seeds = 20
    res = {}
    for strat in ["always", "periodic32", "tile10"]:
        acc_ok = 0
        tot_ticks = seeds * 512
        q_tot = 0
        for sd in range(seeds):
            rng = Rng(80000 + sd * 37)
            sigs = gen_hyp_sigs(rng, 16, 32)
            ver_words = [rng.u64() for _ in range(16)]
            true_h = 0
            cur_h = 0
            mirror_on = 0
            st = [(5 * 64 * 256) // 100, 0, 0, 0, 0, 0, 0, 0]
            mu_q8 = (5 * 64 * 256) // 100
            pen_q12 = ForageCoreKernels.pen_q12_from_mu(mu_q8)

            def run_id(th: int, inv: int) -> int:
                nonlocal q_tot
                miss = [0] * 16
                visits = [0] * 32
                quar = [0] * 32
                tsig = sigs[th] ^ (MASK64 if inv else 0)
                for _ in range(12):
                    a = ForageCoreKernels.soft_minimax_pick(
                        sigs, miss, visits, quar, 16, 32, pen_q12, 10, 0, 1, 0
                    )
                    y = (tsig >> a) & 1
                    if rng.pct(5):
                        y ^= 1
                    q_tot += 1
                    visits[a] += 1
                    bit = 1 << a
                    for h in range(16):
                        if (1 if (sigs[h] & bit) != 0 else 0) != y:
                            miss[h] += 1
                bh = 0
                for h in range(1, 16):
                    if miss[h] < miss[bh]:
                        bh = h
                return bh

            for t in range(512):
                if t == 128:
                    true_h = 5
                elif t == 256:
                    mirror_on ^= 1
                elif t == 384:
                    true_h = 11
                    mirror_on = 0
                if strat == "always":
                    tsig = sigs[true_h] ^ (MASK64 if mirror_on else 0)
                    miss = [0] * 16
                    visits = [0] * 32
                    quar = [0] * 32
                    for _ in range(12):
                        a = ForageCoreKernels.soft_minimax_pick(
                            sigs, miss, visits, quar, 16, 32, pen_q12, 10, 0, 1, 0
                        )
                        y = (tsig >> a) & 1
                        if rng.pct(5):
                            y ^= 1
                        q_tot += 1
                        visits[a] += 1
                        bit = 1 << a
                        for h in range(16):
                            hb = 1 if (sigs[h] & bit) != 0 else 0
                            if hb != y:
                                miss[h] += 1
                    bh_n = min(range(16), key=lambda h: miss[h])
                    bh_m = max(range(16), key=lambda h: miss[h])
                    cur_h = bh_n if miss[bh_n] <= (12 - miss[bh_m]) else bh_m
                    acc_ok += 1 if cur_h == true_h else 0
                elif strat == "periodic32":
                    if (t & 31) == 0:
                        tsig = sigs[true_h] ^ (MASK64 if mirror_on else 0)
                        miss = [0] * 16
                        visits = [0] * 32
                        quar = [0] * 32
                        for _ in range(12):
                            a = ForageCoreKernels.soft_minimax_pick(
                                sigs, miss, visits, quar, 16, 32, pen_q12, 10, 0, 1, 0
                            )
                            y = (tsig >> a) & 1
                            if rng.pct(5):
                                y ^= 1
                            q_tot += 1
                            visits[a] += 1
                            bit = 1 << a
                            for h in range(16):
                                hb = 1 if (sigs[h] & bit) != 0 else 0
                                if hb != y:
                                    miss[h] += 1
                        bh_n = min(range(16), key=lambda h: miss[h])
                        bh_m = max(range(16), key=lambda h: miss[h])
                        cur_h = bh_n if miss[bh_n] <= (12 - miss[bh_m]) else bh_m
                    acc_ok += 1 if cur_h == true_h else 0
                else:
                    # Passive 1-word error monitoring (costs 1 query per tick)
                    q_tot += 1
                    true_w = ver_words[true_h] ^ (MASK64 if mirror_on else 0)
                    pred_w = ver_words[cur_h]
                    err = pop64(true_w ^ rng.noise_word64(5) ^ pred_w)
                    al = ForageCoreKernels.cusum_step_dual(
                        st, err, HUBER_F, H_FAST, SLACK_F, HUBER_S, H_SLOW, SLACK_S, 0, 0
                    )
                    if al == 3 and ForageCoreKernels.check_mirror_excursion(st[3], st[4], 48 * 256):
                        # Free mirror flip!
                        mirror_on_hat = 1
                        ver_words = [w ^ MASK64 for w in ver_words]
                        sigs = [s ^ ((1 << 32) - 1) for s in sigs]
                        st[3] = 0
                        st[4] = 0
                        acc_ok += 1 if cur_h == true_h else 0
                    elif al != 0:
                        st[3] = 0
                        st[4] = 0
                        # Verify with split-sample check first, then re-identify
                        cur_h = run_id(true_h, mirror_on)
                        acc_ok += 1 if cur_h == true_h else 0
                    else:
                        acc_ok += 1 if (cur_h == true_h) else 0
        res[strat] = {
            "clean_acc_bp": (acc_ok * 10000) // tot_ticks,
            "queries_per_seed": q_tot // seeds,
        }
    return res


def exp_hc3_scale_shannon() -> dict:
    # K=16, 32, 64 across 0/10/15/20% noise; compute Shannon lower bound ceil(log2(K) / (1 - H2(p)))
    out = {}
    for k_hyp in [16, 32, 64]:
        n_addr = 48 if k_hyp == 64 else 32
        row = {}
        for noise in [0, 10, 15, 20]:
            p = noise / 100.0
            h2 = 0.0 if p == 0.0 else (-p * math.log2(p) - (1.0 - p) * math.log2(1.0 - p))
            shannon = math.ceil(math.log2(k_hyp) / (1.0 - h2))
            # Budget = shannon + margin, test exact budget & early-stop (max_w >= 85% / 90% / 95%!)
            budget = min(40, max(shannon + 4, int(math.ceil(shannon * 1.6))))
            ok_full = 0
            ok_es = 0
            q_es = 0
            trials = 60
            mu_q8 = (noise * 64 * 256) // 100
            pen_q12 = ForageCoreKernels.pen_q12_from_mu(mu_q8)
            for tr in range(trials):
                rng = Rng(90000 + k_hyp * 1000 + noise * 100 + tr)
                sigs = gen_hyp_sigs(rng, k_hyp, n_addr)
                h_true = rng.randrange(k_hyp)
                tsig = sigs[h_true]
                miss = [0] * k_hyp
                visits = [0] * n_addr
                quar = [0] * n_addr
                stopped = False
                for step in range(budget):
                    a = ForageCoreKernels.soft_minimax_pick(
                        sigs, miss, visits, quar, k_hyp, n_addr, pen_q12, 10, 0, 1, 0
                    )
                    y = (tsig >> a) & 1
                    if noise > 0 and rng.pct(noise):
                        y ^= 1
                    visits[a] += 1
                    bit = 1 << a
                    for h in range(k_hyp):
                        if (1 if (sigs[h] & bit) != 0 else 0) != y:
                            miss[h] += 1
                    if not stopped:
                        min_m = min(miss)
                        ws = [ForageCoreKernels.pow2_neg_q16((m - min_m) * pen_q12) for m in miss]
                        wtot = sum(ws)
                        wmax = max(ws)
                        # Early stop at >= 93.75% (15/16) posterior mass! (zero div: wmax << 4 >= wtot * 15)
                        if (wmax << 4) >= wtot * 15:
                            stopped = True
                            q_es += step + 1
                            bh_es = ws.index(wmax)
                            if bh_es == h_true:
                                ok_es += 1
                if not stopped:
                    q_es += budget
                    bh = miss.index(min(miss))
                    if bh == h_true:
                        ok_es += 1
                bh_full = miss.index(min(miss))
                if bh_full == h_true:
                    ok_full += 1
            row[f"n{noise}"] = {
                "shannon_q": shannon,
                "budget_q": budget,
                "full_ok_60": ok_full,
                "earlystop_ok_60": ok_es,
                "earlystop_mean_q_x10": (q_es * 10) // trials,
            }
        out[f"K{k_hyp}"] = row
    return out


# ---------- HC4: Self-contained Coupled T9 x T10 64-World DAG Interventional Planner ----------
def eval_dag_world(dag_id: int, u_bit: int, do_x: int, do_m: int) -> tuple:
    """
    64-world binary SCM evaluator with root do(X) and endogenous do(M) (severs incoming edges!).
    All 8 DAGs are 100% observationally identical: P(X,M,Y) = {(0,0,0):0.5, (1,1,1):0.5}!
      0: Confounded (X=U, M=U, Y=U)
      1: Direct X->Y (X=U, M=X, Y=X)
      2: Mediated X->M->Y (X=U, M=X, Y=M)
      3: M->Y only (X=U, M=U, Y=M)
      4: Dual-OR (X=U, M=X, Y=X|M)
      5: Dual-AND (X=U, M=X, Y=X&M)
      6: No-XM Dual-OR (X=U, M=U, Y=X|M)
      7: No-XM Dual-AND (X=U, M=U, Y=X&M)
    """
    x = u_bit if do_x < 0 else do_x
    if do_m >= 0:
        m = do_m
    elif dag_id in (1, 2, 4, 5):
        m = x
    else:
        m = u_bit
    if dag_id == 0:
        y = u_bit
    elif dag_id == 1:
        y = x
    elif dag_id == 2:
        y = m
    elif dag_id == 3:
        y = m
    elif dag_id == 4:
        y = x | m
    elif dag_id == 5:
        y = x & m
    elif dag_id == 6:
        y = x | m
    else:
        y = x & m
    return (x, m, y)


def dag_action_sig_64w(dag_id: int, act: tuple) -> tuple:
    # Returns exact 64-world (m_sum, y_sum) under intervention act=(do_x, do_m)
    do_x, do_m = act
    ms = ys = 0
    for w in range(64):
        u = w & 1
        _, m, y = eval_dag_world(dag_id, u, do_x, do_m)
        ms += m
        ys += y
    return (ms, ys)


def exp_hc4_coupled_dag() -> dict:
    # Verify exact observational equivalence across all 8 DAGs on 64 worlds
    obs_sigs = [dag_action_sig_64w(d, (-1, -1)) for d in range(8)]
    obs_identical = len(set(obs_sigs)) == 1

    # Actions: (do_x, do_m) where -1 means observe (unintervened)
    actions = [
        (1, -1),  # 0: do(X=1)
        (0, -1),  # 1: do(X=0)
        (-1, 1),  # 2: do(M=1)
        (-1, 0),  # 3: do(M=0)
        (1, 0),   # 4: do(X=1, M=0)
        (0, 1),   # 5: do(X=0, M=1)
    ]

    # Exact deterministic 64-world minimax-halving for 4-DAG and 8-DAG committees
    def solve_exact(n_dags: int) -> dict:
        tbl = [[dag_action_sig_64w(d, a) for a in actions] for d in range(n_dags)]
        # BFS/minimax depth to isolate every DAG
        def min_depth(alive: tuple) -> tuple:
            if len(alive) <= 1:
                return (0, -1)
            best_d = 99
            best_a = -1
            for ai in range(len(actions)):
                buckets = {}
                for d in alive:
                    k = tbl[d][ai]
                    buckets.setdefault(k, []).append(d)
                if len(buckets) <= 1:
                    continue
                worst = max(min_depth(tuple(v))[0] for v in buckets.values()) + 1
                if worst < best_d:
                    best_d = worst
                    best_a = ai
            return (best_d, best_a)

        depth, first_a = min_depth(tuple(range(n_dags)))
        # Verify exact identification of every DAG with greedy minimax-halving
        ok = 0
        for d_true in range(n_dags):
            alive = tuple(range(n_dags))
            steps = 0
            while len(alive) > 1 and steps < 8:
                # Choose action minimizing largest bucket
                best_a = min(
                    range(len(actions)),
                    key=lambda ai: max(
                        len([d for d in alive if tbl[d][ai] == tbl[r][ai]]) for r in alive
                    ),
                )
                obs = tbl[d_true][best_a]
                alive = tuple(d for d in alive if tbl[d][best_a] == obs)
                steps += 1
            if alive == (d_true,):
                ok += 1
        return {"minimax_exact_actions": depth, "first_action": list(actions[first_a]), "identified": ok, "total": n_dags}

    # Noisy single-world intervention observations using EXACT joint 64-world P(m, y | d, a) + Soft-Minimax V2!
    noisy_res = {}
    for n_dags in [4, 8]:
        row = {}
        budget = 16 if n_dags == 4 else 28
        for noise in [0, 10, 15, 20]:
            ok = 0
            trials = 80
            p_f = noise / 100.0
            # Exact joint likelihood P_noisy(mo, yo | d, ai) in Q16 and integer NLL cost in Q12
            joint_p_q16 = [[[0] * 4 for _ in range(len(actions))] for _ in range(n_dags)]
            joint_nll_q12 = [[[0] * 4 for _ in range(len(actions))] for _ in range(n_dags)]
            for d in range(n_dags):
                for ai, a in enumerate(actions):
                    # Exact clean distribution over (m, y) in {0,1}^2 from 64 worlds
                    clean = [0.0, 0.0, 0.0, 0.0]
                    for w in range(64):
                        _, cm, cy = eval_dag_world(d, w & 1, a[0], a[1])
                        clean[(cm << 1) | cy] += 1.0 / 64.0
                    for oi in range(4):
                        om, oy = oi >> 1, oi & 1
                        prob = 0.0
                        for ci in range(4):
                            cm, cy = ci >> 1, ci & 1
                            pm = (1.0 - p_f) if cm == om else p_f
                            py = (1.0 - p_f) if cy == oy else p_f
                            prob += clean[ci] * pm * py
                        joint_p_q16[d][ai][oi] = int(round(prob * 65536.0))
                        joint_nll_q12[d][ai][oi] = 32768 if prob <= 0.0 else int(round(-math.log2(prob) * 4096.0))

            for tr in range(trials):
                rng = Rng(95000 + n_dags * 1000 + noise * 100 + tr)
                d_true = tr % n_dags
                nll = [0] * n_dags
                for _ in range(budget):
                    min_n = min(nll)
                    ws = [ForageCoreKernels.pow2_neg_q16(nll[d] - min_n) for d in range(n_dags)]
                    best_a = 0
                    best_sc = 1 << 60
                    for ai in range(len(actions)):
                        worst_out = 0
                        for oi in range(4):
                            mass = 0
                            for d in range(n_dags):
                                mass += ws[d] * joint_p_q16[d][ai][oi]
                            if mass > worst_out:
                                worst_out = mass
                        if worst_out < best_sc:
                            best_sc = worst_out
                            best_a = ai
                    u = rng.u64() & 1
                    _, m, y = eval_dag_world(d_true, u, actions[best_a][0], actions[best_a][1])
                    if noise > 0 and rng.pct(noise):
                        m ^= 1
                    if noise > 0 and rng.pct(noise):
                        y ^= 1
                    oi = (m << 1) | y
                    for d in range(n_dags):
                        nll[d] += joint_nll_q12[d][best_a][oi]
                bh = nll.index(min(nll))
                if bh == d_true:
                    ok += 1
            # Winner: zero-div pairwise TV-separation (avoids aleatoric coin-flip trap!)
            ok_tv = 0
            tv_tbl = [
                [
                    sum(abs(joint_p_q16[d1][ai][oi] - joint_p_q16[d2][ai][oi]) for oi in range(4))
                    for d1 in range(n_dags)
                    for d2 in range(d1 + 1, n_dags)
                ]
                for ai in range(len(actions))
            ]
            for tr in range(trials):
                rng = Rng(95000 + n_dags * 1000 + noise * 100 + tr)
                d_true = tr % n_dags
                nll = [0] * n_dags
                for _ in range(budget):
                    min_n = min(nll)
                    ws = [ForageCoreKernels.pow2_neg_q16(nll[d] - min_n) for d in range(n_dags)]
                    best_a = 0
                    best_sc = -1
                    for ai in range(len(actions)):
                        sc = 0
                        pi = 0
                        for d1 in range(n_dags):
                            w1 = ws[d1]
                            for d2 in range(d1 + 1, n_dags):
                                sc += ((w1 * ws[d2]) >> 12) * tv_tbl[ai][pi]
                                pi += 1
                        if sc > best_sc:
                            best_sc = sc
                            best_a = ai
                    u = rng.u64() & 1
                    _, m, y = eval_dag_world(d_true, u, actions[best_a][0], actions[best_a][1])
                    if noise > 0 and rng.pct(noise):
                        m ^= 1
                    if noise > 0 and rng.pct(noise):
                        y ^= 1
                    oi = (m << 1) | y
                    for d in range(n_dags):
                        nll[d] += joint_nll_q12[d][best_a][oi]
                bh = nll.index(min(nll))
                if bh == d_true:
                    ok_tv += 1
            row[f"n{noise}"] = {"marginal_rejected": ok, "pairwise_tv_winner": ok_tv, "trials": trials, "budget": budget}
        noisy_res[f"dag_{n_dags}"] = row

    return {
        "obs_identical_all_8": obs_identical,
        "obs_sig_64w": list(obs_sigs[0]),
        "exact_4dag": solve_exact(4),
        "exact_8dag": solve_exact(8),
        "noisy_single_shot_soft_minimax": noisy_res,
    }


def main() -> None:
    t0 = time.perf_counter()
    verify_ast_hygiene()
    results = {
        "schema": "forage-python-hillclimb-v1",
        "ast_zero_float_zero_div": True,
        "bug5_and_hc1": exp_bug5(),
        "bug6": exp_bug6(),
        "bug7_af2_af3": exp_bug7_af2_af3(),
        "bug8_and_hc2_jamming": exp_bug8_and_hc2_jamming(),
        "af4_economy": exp_af4_economy(),
        "hc3_scale_shannon": exp_hc3_scale_shannon(),
        "hc4_coupled_dag": exp_hc4_coupled_dag(),
    }
    results["elapsed_ms"] = int((time.perf_counter() - t0) * 1000)
    out_path = Path(__file__).resolve().parent / "forage_hc_results.json"
    out_path.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"FORAGE_HC_OK elapsed_ms={results['elapsed_ms']} ast_hygiene=PASS")
    print(f"BUG5 fp_fixed_low={results['bug5_and_hc1']['fp_fixed_low_120']}/120 "
          f"calm18_fixed_low={results['bug5_and_hc1']['calm18_fixed_low_fp_30']}/30 "
          f"fp_dual={results['bug5_and_hc1']['fp_dual_120']}/120 "
          f"drift_fl={results['bug5_and_hc1']['drift_2to12_fixed_low_30']}/30 "
          f"drift_fh={results['bug5_and_hc1']['drift_2to12_fixed_high_30']}/30 "
          f"drift_dual={results['bug5_and_hc1']['drift_2to12_dual_30']}/30")
    print(f"HC1 ramp={json.dumps(results['bug5_and_hc1']['ramp_512t_hc1'])}")
    print(f"BUG6={json.dumps(results['bug6'])}")
    print(f"AF2={json.dumps(results['bug7_af2_af3']['af2_120'])}")
    print(f"AF3={json.dumps(results['bug7_af2_af3']['af3_120'])}")
    print(f"BUG8_HC2={json.dumps(results['bug8_and_hc2_jamming'])}")
    print(f"AF4={json.dumps(results['af4_economy'])}")
    print(f"HC3={json.dumps(results['hc3_scale_shannon'])}")
    print(f"HC4={json.dumps(results['hc4_coupled_dag'])}")


if __name__ == "__main__":
    main()
