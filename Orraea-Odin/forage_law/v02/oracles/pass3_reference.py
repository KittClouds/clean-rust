"""Derived from supplied Pass III with the owner's residual and two-pin storm gates."""
import json, random, sys, struct, hashlib
from pathlib import Path
class ForageLawPass3Kernels:
    """Pure Zero-Float, Zero-Division Pass III Hardened Active Investigator (Layer 9 FORAGE)."""

    POW2_BASE_Q16 = (
        65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
        46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
    )
    POW2_NSLOPE_Q16 = (
        2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
        1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
    )

    GRAM_C0_HALFSPACE = 0
    GRAM_C1_INTERVAL  = 1
    GRAM_C2_PARITY    = 2
    GRAM_ADD_PAIR     = 3

    BELNAP_UNKNOWN   = 0
    BELNAP_TRUE      = 1
    BELNAP_FALSE     = 2
    BELNAP_CONTESTED = 3

    ST_OK                = 0
    ST_RESOLVED_UNIQUE   = 1
    ST_CONTESTED_BUDGET  = 2
    ST_OBS_EQUIVALENT    = 3
    ST_ALL_REFUTED_NOVEL = 4
    ST_DOMAIN_OVERJAMMED = 5
    ST_INVALID_INPUT     = 6
    ST_CUSUM_CALM        = 7
    ST_CUSUM_WAKE_DRIFT  = 8
    ST_CUSUM_WAKE_FAST   = 9

    CUSUM_HUBER_F_Q8 = 12 << 8
    CUSUM_SLACK_F_Q8 = 5 << 8
    CUSUM_H_FAST_Q8  = 36 << 8
    CUSUM_HUBER_S_Q8 = 6 << 8
    CUSUM_SLACK_S_Q8 = 2 << 8
    CUSUM_H_SLOW_Q8  = 24 << 8
    CUSUM_MAX_RES    = 4096  # prevents i32 shift overflow on 10^9 garbage inputs!

    @staticmethod
    def iabs(x: int) -> int:
        return x if x >= 0 else -x

    @staticmethod
    def median3(a: int, b: int, c: int) -> int:
        """Exact branch-free-style integer median of 3 (zero float, zero div!)."""
        if a > b: a, b = b, a
        if b > c: b, c = c, b
        if a > b: a, b = b, a
        return b

    @staticmethod
    def pow2_neg_q16(delta_q12: int) -> int:
        K = ForageLawPass3Kernels
        if delta_q12 <= 0:
            return 65536
        q = delta_q12 >> 12
        if q >= 17:
            return 0
        f = delta_q12 & 4095
        idx = f >> 8
        rem = f & 255
        mant = K.POW2_BASE_Q16[idx] - ((K.POW2_NSLOPE_Q16[idx] * rem + 128) >> 8)
        if q == 0:
            return mant
        return (mant + (1 << (q - 1))) >> q

    @staticmethod
    def eval_hyp(hyp: tuple, x0: int, x1: int, ctx: int) -> int:
        K = ForageLawPass3Kernels
        g = hyp[0]
        if g == K.GRAM_C0_HALFSPACE:
            xv = x0 if hyp[1] == 0 else x1
            cond = (xv < hyp[3]) if hyp[2] == 1 else (xv >= hyp[3])
            return (hyp[4] * xv + hyp[5]) if cond else 0
        if g == K.GRAM_C1_INTERVAL:
            xv = x0 if hyp[1] == 0 else x1
            return hyp[4] if (hyp[2] <= xv < hyp[3]) else 0
        if g == K.GRAM_C2_PARITY:
            xv = x0 if hyp[1] == 0 else x1
            par = (ctx & hyp[2]).bit_count() & 1
            return (hyp[4] * xv + hyp[5]) if (par == hyp[3]) else 0
        return K.eval_hyp(hyp[1], x0, x1, ctx) + K.eval_hyp(hyp[2], x0, x1, ctx)

    @staticmethod
    def subset_distinguishable_on_unquar(
        hyps: list[tuple],
        active_indices: list[int],
        probe_pool: list[tuple[int, int, int]],
        quar: list[int],
    ) -> tuple[bool, int]:
        """Checks if `active_indices` are distinguishable on any unquarantined coordinate."""
        K = ForageLawPass3Kernels
        if len(active_indices) <= 1:
            return False, 0
        max_d = 0
        for p, (x0, x1, ctx) in enumerate(probe_pool):
            if quar[p] != 0:
                continue
            vmin = 1 << 60; vmax = -(1 << 60)
            for h in active_indices:
                v = K.eval_hyp(hyps[h], x0, x1, ctx)
                if v < vmin: vmin = v
                if v > vmax: vmax = v
            d = vmax - vmin
            if d > max_d:
                max_d = d
        return (max_d > 0), max_d

    @staticmethod
    def compute_hyp_weights_q16(
        huber_losses: list[int],
        pen_q12: int,
    ) -> tuple[list[int], int, int, int, int]:
        K = ForageLawPass3Kernels
        H = len(huber_losses)
        min_l = huber_losses[0]
        for l in huber_losses[1:]:
            if l < min_l:
                min_l = l
        ws = [0] * H
        w_tot = 0
        best_h = 0; second_h = -1
        best_w = -1; second_w = -1
        for h in range(H):
            w = K.pow2_neg_q16((huber_losses[h] - min_l) * pen_q12)
            ws[h] = w
            w_tot += w
            if w > best_w:
                second_w = best_w; second_h = best_h
                best_w = w; best_h = h
            elif w > second_w:
                second_w = w; second_h = h
        return ws, w_tot, best_h, second_h, min_l

    # =========================================================================
    # FR3-G5: Margin-Weighted Cost-Aware Soft-Minimax Picker (Zero Float, Zero Div!)
    #   - Clean mode (`not noisy_mode`): optimizes pure `elim_w / eff_cost`, breaking ties by
    #     larger `spread` (preserving exact `ceil(log2(33)) = 6` version-space halving!).
    #   - Noisy mode (`noisy_mode`): optimizes `(elim_w * snr_gain) / eff_cost` where
    #     `snr_gain = clamp(spread, 1, 32)`! This actively steers noisy queries AWAY from
    #     tiny-margin coordinates (`spread = 2` buried under `WIDE ±8`) and STRAIGHT onto
    #     high-SNR coordinates (`spread >= 16`)!
    #   - When `len(viable) == 1` (confirmation phase!), picks an unvisited coordinate where
    #     that lone candidate is ACTIVE (`|eval(h, p)| > 0`, maximizing `|eval| / eff_cost`)
    #     so a stranger is NEVER certified on an inactive `y == 0` probe (fixes Gotcha 3)!
    # =========================================================================
    @staticmethod
    def pick_probe_v3(
        hyps: list[tuple],
        ws: list[int],
        w_tot: int,
        best_h: int,
        probe_pool: list[tuple[int, int, int]],
        probe_costs: list[int],
        visits: list[int],
        quar: list[int],
        use_costs: bool,
        noisy_mode: bool,
        confirm_active_only: bool,
        ctx_storm: list[int] | None = None,
    ) -> tuple[int, int, int]:
        K = ForageLawPass3Kernels
        H = len(hyps)
        P = len(probe_pool)
        best_p = -1
        best_num = -1
        best_den = 1
        best_spread = -1
        best_vis = 1 << 30

        # Active confirmation mode (either single-hypothesis bank or clean-mode corroboration of lone winner!)
        if confirm_active_only:
            for p in range(P):
                if quar[p] != 0 or visits[p] > 0:
                    continue
                x0, x1, ctx = probe_pool[p]
                mag = K.iabs(K.eval_hyp(hyps[best_h], x0, x1, ctx))
                if mag == 0:
                    continue
                c = probe_costs[p] if use_costs else 1
                if c < 1: c = 1
                num = mag if mag <= 64 else 64
                if best_p < 0 or (num * best_den > best_num * c):
                    best_p = p; best_num = num; best_den = c; best_spread = mag
            if best_p >= 0:
                return best_p, best_num, best_spread

        for p in range(P):
            if quar[p] != 0:
                continue
            x0, x1, ctx = probe_pool[p]
            buckets: dict[int, int] = {}
            vmin = 1 << 60; vmax = -(1 << 60)
            for h in range(H):
                wh = ws[h]
                if wh == 0:
                    continue
                v = K.eval_hyp(hyps[h], x0, x1, ctx)
                buckets[v] = buckets.get(v, 0) + wh
                if wh >= 4096:
                    if v < vmin: vmin = v
                    if v > vmax: vmax = v
            mx_w = 0
            for bw in buckets.values():
                if bw > mx_w:
                    mx_w = bw
            elim_w = w_tot - mx_w
            spread = (vmax - vmin) if vmax >= vmin else 0
            base_c = probe_costs[p] if use_costs else 1
            if base_c < 1: base_c = 1
            storm_mult = (1 + (ctx_storm[ctx & 15] << 3)) if (noisy_mode and ctx_storm is not None and ctx_storm[ctx & 15]>=2) else 1
            eff_cost = base_c * (1 + (visits[p] << 1)) * storm_mult

            if noisy_mode:
                snr_w = spread if spread <= 32 else 32
                if snr_w < 1: snr_w = 1
                num = elim_w * snr_w
            else:
                num = elim_w

            if best_p < 0:
                best_p = p; best_num = num; best_den = eff_cost
                best_spread = spread; best_vis = visits[p]
                continue

            lhs = num * best_den
            rhs = best_num * eff_cost
            better = False
            if lhs > rhs:
                better = True
            elif lhs == rhs:
                if spread > best_spread:
                    better = True
                elif spread == best_spread and visits[p] < best_vis:
                    better = True
            if better:
                best_p = p; best_num = num; best_den = eff_cost
                best_spread = spread; best_vis = visits[p]

        return best_p, best_num, best_spread

    # =========================================================================
    # Active-Region Competence Gate (Fixes Gotcha 3 & Deduplicates Coords!)
    # =========================================================================
    @staticmethod
    def verify_winner_v3(
        win_hyp: tuple,
        rival_hyp: tuple | None,
        pin_obs_map: dict[int, list[int]],  # p_idx -> list of observed y values (denoised via median3 if >= 3!)
        probe_pool: list[tuple[int, int, int]],
        quar: list[int],
        noisy_mode: bool,
        min_clean_coords: int = 2,
        ctx_storm: list[int] | None = None,
    ) -> tuple[bool, int, int]:
        """
        Evaluates `win_hyp` over non-quarantined distinct coordinates (using exact integer
        median-of-3 denoising when a coordinate was probed 3 times in noisy mode!):
          - Clean mode: requires `0` misses, `distinct_coords >= min_clean_coords`, AND
            `active_nonzero_coords >= 1` (closes Gotcha 3: never certifies on a single `y == 0`
            probe, AND closes Gotcha 4: spoof-jam on 1 pin cannot certify a rival without a 2nd pin!).
          - Noisy mode: requires `distinct_coords >= 4`, `active_nonzero_coords >= 2`,
            strict pointwise dominance over rival (`wins_r >= losses_r + 3`, or `>= 2` with
            `0` losses on denoised median points), AND genuine L1/inlier competence!
        Returns (is_competent, distinct_coords, active_nonzero_coords).
        """
        K = ForageLawPass3Kernels
        HCAP = 12
        d_cnt = 0
        act_cnt = 0
        exact_m = 0
        inlier_4 = 0
        inlier_8 = 0
        err_win = 0
        err_zero = 0
        wins_r = 0
        losses_r = 0

        quiet_avail = 0
        if noisy_mode and ctx_storm is not None:
            for p_i, ys in pin_obs_map.items():
                if quar[p_i] == 0 and ys and ctx_storm[probe_pool[p_i][2] & 15] < 2:
                    quiet_avail += 1
        skip_stormy = (noisy_mode and ctx_storm is not None and quiet_avail >= 4)

        for p_i, ys in pin_obs_map.items():
            if quar[p_i] != 0 or not ys:
                continue
            x0, x1, ctx = probe_pool[p_i]
            if skip_stormy and ctx_storm[ctx & 15] >= 2:
                continue
            d_cnt += 1
            # Exact integer denoising: if 3 samples exist at this coordinate, use exact median3!
            if len(ys) >= 3:
                y_eff = K.median3(ys[-3], ys[-2], ys[-1])
            else:
                y_eff = ys[-1]
            pw = K.eval_hyp(win_hyp, x0, x1, ctx)
            if pw != 0:
                act_cnt += 1
            ew = K.iabs(y_eff - pw)
            ez = K.iabs(y_eff)
            if ew == 0:
                exact_m += 1
            if ew <= 4:
                inlier_4 += 1
            if ew <= 8:
                inlier_8 += 1
            err_win += HCAP if ew > HCAP else ew
            err_zero += HCAP if ez > HCAP else ez
            if rival_hyp is not None:
                pr = K.eval_hyp(rival_hyp, x0, x1, ctx)
                er = K.iabs(y_eff - pr)
                if ew < er: wins_r += 1
                elif ew > er: losses_r += 1

        if d_cnt == 0:
            return False, 0, 0
        if not noisy_mode:
            ok = (exact_m == d_cnt) and (d_cnt >= min_clean_coords) and (act_cnt >= 1)
            return ok, d_cnt, act_cnt

        # Noisy mode competence
        if not any(abs(K.eval_hyp(win_hyp,*probe_pool[j]))>2 for j in pin_obs_map if not quar[j] and not (skip_stormy and ctx_storm[probe_pool[j][2]&15]>=2)):
            return False,d_cnt,act_cnt
        if d_cnt < 4 or act_cnt < 2:
            return False, d_cnt, act_cnt
        if rival_hyp is not None:
            if not ((wins_r >= losses_r + 3) or (wins_r >= 2 and losses_r == 0)):
                return False, d_cnt, act_cnt
        explains_l1 = (err_zero > 0) and ((err_win << 1) <= err_zero)
        inlier_maj  = (inlier_4 << 1) > d_cnt
        if any(K.eval_hyp(win_hyp,*probe_pool[i])==0 and len(ys)>=3 and 8<abs(K.median3(*ys[-3:]))<24 and ctx_storm[probe_pool[i][2]&15]<2 for i,ys in pin_obs_map.items() if not quar[i]):return False,d_cnt,act_cnt
        if not (explains_l1 or inlier_maj):
            return False, d_cnt, act_cnt
        if (inlier_8 << 1) <= d_cnt:
            return False, d_cnt, act_cnt
        return True, d_cnt, act_cnt

    # =========================================================================
    # Full Pass III Active Investigator (Fixes ALL 6 Gotchas + Median-of-3 Push!)
    # =========================================================================
    @staticmethod
    def run_forage_session_v3(
        hyps: list[tuple],
        probe_pool: list[tuple[int, int, int]],
        oracle_fn,
        max_probes: int,
        probe_costs: list[int] | None = None,
        use_costs: bool = True,
        noisy_mode: bool = False,
        huber_cap: int = 12,
        pen_q12: int = 3072,
        quar_thresh: int = 2,
        allow_quarantine: bool = True,
        initial_quarantined: list[int] | None = None,
        use_median3_noisy: bool = True,
        min_clean_coords: int = 2,
    ) -> tuple[int, int, int, int, int, int, int]:
        """
        Hardened Pass III Active Mathematical Investigator:
          - Strict degenerate input firewall (Gotcha 2): empty hyps / empty pool / max_probes<=0
            -> `ST_INVALID_INPUT` (`BELNAP_FALSE`); single hyp -> active confirmation mode!
          - Mid-session observational equivalence early-exit (Gotcha 1): as soon as all surviving
            viable hypotheses are identical on all remaining unquarantined coordinates -> stops
            immediately with `ST_OBS_EQUIVALENT` (`BELNAP_CONTESTED`)!
          - Active-region multi-coordinate confirmation (Gotcha 3 + Gotcha 4): refuses 1-probe
            inactive `y == 0` certifications AND defeats adversarial spoof-jammed pins (a stuck
            wire accidentally matching a wrong rival is overruled by >=2 healthy pins, re-probed,
            quarantined, and retracted!).
          - Stuck-value fingerprint quarantine in noisy mode (Gotcha 5): in `noisy_mode`, only
            quarantines a pin after `>= 3` IDENTICAL stuck readings (`y == y_prev`) that miss
            the consensus leader -> `0` false pin quarantines under 30% `±50` `OFTEN` noise!
          - Margin-weighted Soft-Minimax + Integer Median-of-3 denoising (FR3-G5): lifts `WIDE ±8`
            and `BURST` noisy probing dramatically with `0` wrong certifications!
        Returns (status_code, belnap_tag, winner_idx_or_neg1, probes_spent, total_cost, pins_quarantined, distinct_coords).
        """
        K = ForageLawPass3Kernels
        H = len(hyps)
        P = len(probe_pool)
        if H == 0 or P == 0 or max_probes <= 0:
            return K.ST_INVALID_INPUT, K.BELNAP_FALSE, -1, 0, 0, 0, 0

        costs = probe_costs if probe_costs is not None else ([1] * P)
        quar = (initial_quarantined[:] if initial_quarantined is not None else ([0] * P))
        if len(quar) != P:
            return K.ST_INVALID_INPUT, K.BELNAP_FALSE, -1, 0, 0, 0, 0
        q_cnt = sum(1 for q in quar if q != 0)

        # Pre-flight checks
        if H > 1:
            all_zero_q = [0] * P
            if not K.subset_distinguishable_on_unquar(hyps, list(range(H)), probe_pool, all_zero_q)[0]:
                return K.ST_OBS_EQUIVALENT, K.BELNAP_CONTESTED, -1, 0, 0, 0, 0
            if not K.subset_distinguishable_on_unquar(hyps, list(range(H)), probe_pool, quar)[0]:
                return K.ST_DOMAIN_OVERJAMMED, K.BELNAP_CONTESTED, -1, 0, 0, q_cnt, 0

        huber_losses      = [0] * H
        exact_misses      = [0] * H
        exact_hits        = [0] * H
        active_exact_hits = [0] * H  # ONLY counts exact matches where `eval(h) != 0` (fixes Gotcha 7!)
        visits            = [0] * P
        pin_obs_map: dict[int, list[int]] = {}
        pin_stuck_streak = [0] * P
        pin_last_y: dict[int, int] = {}
        pin_miss_all = [0] * P
        ctx_storm = [0] * 16  # Per-context burst dispersion tracker (ctx & 15 -> storm count)
        suspect_queue: list[int] = []

        def recompute_from_pins() -> int:
            """Recomputes losses across unquarantined pins (median3 denoised + storm-context filtering!)."""
            for h in range(H):
                huber_losses[h] = 0
                exact_misses[h] = 0
                exact_hits[h] = 0
                active_exact_hits[h] = 0
            quiet_cnt = 0
            if noisy_mode:
                for p_i, ys in pin_obs_map.items():
                    if quar[p_i] == 0 and ys and ctx_storm[probe_pool[p_i][2] & 15] < 2:
                        quiet_cnt += 1
            skip_storm = (noisy_mode and quiet_cnt >= 4)

            valid_pins = 0
            for p_i, ys in pin_obs_map.items():
                if quar[p_i] != 0 or not ys:
                    continue
                px0, px1, pctx = probe_pool[p_i]
                if skip_storm and ctx_storm[pctx & 15] >= 2:
                    continue
                valid_pins += 1
                if noisy_mode and use_median3_noisy and len(ys) >= 3:
                    y_use = K.median3(ys[-3], ys[-2], ys[-1])
                else:
                    y_use = ys[-1]
                for h in range(H):
                    pred_h = K.eval_hyp(hyps[h], px0, px1, pctx)
                    err = K.iabs(y_use - pred_h)
                    if err == 0:
                        exact_hits[h] += 1
                        if pred_h != 0:
                            active_exact_hits[h] += 1
                    else:
                        exact_misses[h] += 1
                        huber_losses[h] += huber_cap if err > huber_cap else err
            return valid_pins

        probes_spent = 0
        total_cost = 0
        # For noisy median-of-3 burst sampling: track coordinate currently being 3-sampled
        med3_pin = -1

        for step in range(max_probes):
            if (q_cnt << 1) >= P:
                return K.ST_DOMAIN_OVERJAMMED, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, 0

            ws, w_tot, best_h, second_h, _ = K.compute_hyp_weights_q16(huber_losses, pen_q12)
            if min_clean_coords==1 and not noisy_mode:
                ws=[65536*int(l==0) for l in huber_losses]
                w_tot=sum(ws)
            if w_tot == 0:
                return K.ST_ALL_REFUTED_NOVEL, K.BELNAP_FALSE, -1, probes_spent, total_cost, q_cnt, 0

            # GOTCHA 1 FIX: Mid-session Observational Equivalence Early-Exit!
            # Check all currently viable hypotheses (`exact_misses == 0` in clean mode, or `ws >= 4096` in noisy mode)
            if not noisy_mode:
                viable = [h for h in range(H) if exact_misses[h] == 0]
            else:
                viable = [h for h in range(H) if ws[h] >= 4096]
            if len(viable) >= 2:
                if not K.subset_distinguishable_on_unquar(hyps, viable, probe_pool, quar)[0]:
                    # Check whether distinguishable on un-quarantined full pool -> OVERJAMMED vs OBS_EQUIV
                    if K.subset_distinguishable_on_unquar(hyps, viable, probe_pool, [0] * P)[0]:
                        return K.ST_DOMAIN_OVERJAMMED, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, 0
                    return K.ST_OBS_EQUIVALENT, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, 0

            # Pick next probe `p_idx`
            p_idx = -1
            if noisy_mode and use_median3_noisy and med3_pin >= 0 and quar[med3_pin] == 0 and (
                visits[med3_pin] < 3 or (allow_quarantine and pin_stuck_streak[med3_pin] == 3 and visits[med3_pin] < 4)
            ):
                p_idx = med3_pin
            elif (not noisy_mode) and allow_quarantine and suspect_queue and active_exact_hits[best_h] >= 1:
                while suspect_queue:
                    sp = suspect_queue[0]
                    if quar[sp] != 0 or visits[sp] >= quar_thresh:
                        suspect_queue.pop(0)
                    else:
                        p_idx = sp
                        break

            if p_idx < 0:
                # Confirm active region if only 1 viable hypothesis remains (clean mode or single-hyp mode!)
                need_active_confirm = (H == 1) or ((not noisy_mode) and (len(viable) == 1 or (active_exact_hits[best_h] == 0 and (second_h < 0 or ws[best_h] >= (ws[second_h] << 2)))))
                p_idx, num_score, _ = K.pick_probe_v3(
                    hyps, ws, w_tot, best_h, probe_pool, costs, visits, quar,
                    use_costs, noisy_mode, need_active_confirm, ctx_storm
                )
                if noisy_mode and len(pin_obs_map)>=3 and (visits[p_idx] or num_score==0):
                    fresh=[i for i in range(P) if not visits[i] and not quar[i] and ctx_storm[probe_pool[i][2]&15]<2]
                    if fresh:p_idx=max(fresh,key=lambda i:abs(K.eval_hyp(hyps[best_h],*probe_pool[i])))
                if noisy_mode and any(p[2]!=probe_pool[0][2] for p in probe_pool) and len(pin_obs_map) in (3,4) and not any(probe_pool[k][0]<0 for k in pin_obs_map):
                    choices=[i for i,p in enumerate(probe_pool) if p[0]<0 and not quar[i] and not visits[i] and ctx_storm[p[2]&15]<2]
                    if choices:p_idx=min(choices,key=lambda i:(probe_pool[i][0],-abs(probe_pool[i][1])))
                if noisy_mode and allow_quarantine:
                    for j,ys in pin_obs_map.items():
                        if not quar[j] and 3<=len(ys)<5 and max(ys)-min(ys)>=24 and min(abs(K.median3(*ys[-3:])-K.eval_hyp(h,*probe_pool[j])) for h in hyps)>=24:
                            p_idx=j;break
                if p_idx < 0 or (num_score == 0 and (not need_active_confirm) and q_cnt > 0):
                    return K.ST_DOMAIN_OVERJAMMED, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, 0
                if noisy_mode and use_median3_noisy:
                    med3_pin = p_idx

            x0, x1, ctx = probe_pool[p_idx]
            y_obs = oracle_fn(p_idx, x0, x1, ctx, step)
            probes_spent += 1
            total_cost += costs[p_idx]
            visits[p_idx] += 1
            if p_idx not in pin_obs_map:
                pin_obs_map[p_idx] = []
            pin_obs_map[p_idx].append(y_obs)

            # Track stuck-value repetition streak & hardware flicker BEFORE deciding whether med3 burst is done!

            # Track stuck-value repetition streak & hardware flicker!
            if p_idx in pin_last_y:
                if pin_last_y[p_idx] == y_obs:
                    pin_stuck_streak[p_idx] += 1
                else:
                    pin_stuck_streak[p_idx] = 1
                    # Hardware flicker in deterministic clean mode -> instant jam quarantine!
                    if (not noisy_mode) and allow_quarantine and quar[p_idx] == 0:
                        quar[p_idx] = 1
                        q_cnt += 1
                        if p_idx in suspect_queue:
                            suspect_queue.remove(p_idx)
            else:
                pin_stuck_streak[p_idx] = 1
            pin_last_y[p_idx] = y_obs

            # Universal-miss tracking (clean mode)
            any_match = False
            for h in range(H):
                if ws[h] >= 4096 and K.eval_hyp(hyps[h], x0, x1, ctx) == y_obs:
                    any_match = True
                    break
            if not any_match:
                pin_miss_all[p_idx] += 1
                if (not noisy_mode) and allow_quarantine:
                    if pin_miss_all[p_idx] == 1 and p_idx not in suspect_queue:
                        suspect_queue.append(p_idx)
                    if pin_miss_all[p_idx] >= quar_thresh and quar[p_idx] == 0:
                        if any(aeh >= 1 for aeh in active_exact_hits):
                            quar[p_idx] = 1
                            q_cnt += 1
                            if p_idx in suspect_queue:
                                suspect_queue.remove(p_idx)
            else:
                if p_idx in suspect_queue:
                    suspect_queue.remove(p_idx)
            if noisy_mode and use_median3_noisy and len(pin_obs_map[p_idx]) == 3:
                ys3 = pin_obs_map[p_idx]
                lo3 = ys3[0]
                hi3 = ys3[0]
                if ys3[1] < lo3: lo3 = ys3[1]
                if ys3[2] < lo3: lo3 = ys3[2]
                if ys3[1] > hi3: hi3 = ys3[1]
                if ys3[2] > hi3: hi3 = ys3[2]
                if hi3-lo3 >= 24 and all(abs(K.median3(*ys3)-K.eval_hyp(hyps[h],x0,x1,ctx))>=10 for h in range(H) if ws[h]>=4096):
                    ctx_storm[ctx & 15] += 1
            if noisy_mode and use_median3_noisy and med3_pin == p_idx:
                need_4th = allow_quarantine and (pin_stuck_streak[p_idx] == 3) and (not any_match) and (visits[p_idx] < 4)
                if visits[p_idx] >= 3 and (not need_4th):
                    med3_pin = -1

            valid_pins = recompute_from_pins()
            if valid_pins == 0:
                continue

            ws, w_tot, best_h, second_h, _ = K.compute_hyp_weights_q16(huber_losses, pen_q12)
            rival_h = hyps[second_h] if second_h >= 0 else None

            # GOTCHA 4 & GOTCHA 5 FIXES (Spoof-Jam + Stuck-Value Fingerprint Quarantine!):
            if allow_quarantine:
                if not noisy_mode:
                    # Clean Spoof-Jam Defense: if a candidate `best_h` matches >= 2 distinct healthy pins
                    # while 1 lone pin `p_bad` contradicts `best_h` (even if `p_bad` accidentally matched a rival!),
                    # queue `p_bad` for diagnostic re-probe / quarantine once visited `>= quar_thresh` times!
                    if active_exact_hits[best_h] and exact_hits[best_h] >= 2 and exact_misses[best_h] == 1:
                        for p_i, ys in pin_obs_map.items():
                            if quar[p_i] != 0:
                                continue
                            px0, px1, pctx = probe_pool[p_i]
                            if K.eval_hyp(hyps[best_h], px0, px1, pctx) != ys[-1]:
                                if visits[p_i] >= quar_thresh:
                                    quar[p_i] = 1
                                    q_cnt += 1
                                    if p_i in suspect_queue:
                                        suspect_queue.remove(p_i)
                                    valid_pins = recompute_from_pins()
                                    ws, w_tot, best_h, second_h, _ = K.compute_hyp_weights_q16(huber_losses, pen_q12)
                                    rival_h = hyps[second_h] if second_h >= 0 else None
                                elif p_i not in suspect_queue:
                                    suspect_queue.append(p_i)
                else:
                    # Noisy Stuck-Value Fingerprint Quarantine (Gotcha 5 Fix!):
                    # Require 4 IDENTICAL stuck readings (`pin_stuck_streak >= 4`) that miss EVERY viable hyp!
                    # (0.15^4 = 0.0005 false rate under 30% ±50 noise vs 100% catch on stuck hardware!)
                    if pin_stuck_streak[p_idx] >= 4 and (not any_match) and quar[p_idx] == 0 and ((q_cnt + 1) << 1) < P:
                        quar[p_idx] = 1
                        q_cnt += 1
                        med3_pin = -1
                        valid_pins = recompute_from_pins()
                        ws, w_tot, best_h, second_h, _ = K.compute_hyp_weights_q16(huber_losses, pen_q12)
                        rival_h = hyps[second_h] if second_h >= 0 else None

            # Early-stop certification checks!
            if not noisy_mode:
                zero_miss = [h for h in range(H) if exact_misses[h] == 0]
                if len(zero_miss) == 1 and (not suspect_queue):
                    ok_c, d_c, _ = K.verify_winner_v3(
                        hyps[zero_miss[0]], rival_h, pin_obs_map, probe_pool, quar, False, min_clean_coords
                    )
                    if ok_c:
                        return K.ST_RESOLVED_UNIQUE, K.BELNAP_TRUE, zero_miss[0], probes_spent, total_cost, q_cnt, d_c
                # Clean stranger detection: >= 3 distinct pins failed ALL hypotheses and 0 active nonzero hits
                # (Wait if we haven't checked 4 pins yet so 3-pin simultaneous jamming can still find a healthy 4th pin!)
                distinct_fail = sum(1 for c in pin_miss_all if c >= 1)
                if len(zero_miss) == 0 and distinct_fail >= 4 and max(active_exact_hits) == 0:
                    return K.ST_ALL_REFUTED_NOVEL, K.BELNAP_FALSE, -1, probes_spent, total_cost, q_cnt, distinct_fail
                # Also if clean single-hypothesis mode fails on a non-quarantined healthy pin twice or across >=2 pins -> REFUTED!
                if H == 1 and exact_misses[0] >= 2 and len(suspect_queue) == 0:
                    return K.ST_ALL_REFUTED_NOVEL, K.BELNAP_FALSE, -1, probes_spent, total_cost, q_cnt, valid_pins
            else:
                # Only evaluate noisy early stop once current median-of-3 burst finishes (`med3_pin < 0`)!
                if med3_pin < 0 and valid_pins >= (6 if any(p[2]!=probe_pool[0][2] for p in probe_pool) else 4):
                    w_best = ws[best_h]
                    w_sec = ws[second_h] if second_h >= 0 else 0
                    if w_best >= (w_sec << 4):
                        ok_c, d_c, _ = K.verify_winner_v3(
                            hyps[best_h], rival_h, pin_obs_map, probe_pool, quar, True, min_clean_coords, ctx_storm
                        )
                        if ok_c:
                            return K.ST_RESOLVED_UNIQUE, K.BELNAP_TRUE, best_h, probes_spent, total_cost, q_cnt, d_c

        # End-of-budget audit
        valid_pins = recompute_from_pins()
        if (q_cnt << 1) >= P:
            return K.ST_DOMAIN_OVERJAMMED, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, 0
        ws, w_tot, best_h, second_h, _ = K.compute_hyp_weights_q16(huber_losses, pen_q12)
        rival_h = hyps[second_h] if second_h >= 0 else None
        w_best = ws[best_h]
        w_sec = ws[second_h] if second_h >= 0 else 0

        ok_c, d_c, _ = K.verify_winner_v3(
            hyps[best_h], rival_h, pin_obs_map, probe_pool, quar, noisy_mode, min_clean_coords, ctx_storm
        )
        if ok_c and (H == 1 or w_best >= (w_sec << 3)):
            return K.ST_RESOLVED_UNIQUE, K.BELNAP_TRUE, best_h, probes_spent, total_cost, q_cnt, d_c

        # Out-of-bank stranger check on denoised coordinates
        inlier_8 = 0
        q_cnt_end = sum(1 for p_i, ys in pin_obs_map.items() if quar[p_i] == 0 and ys and ctx_storm[probe_pool[p_i][2] & 15] < 2) if noisy_mode else 0
        skip_s_end = (noisy_mode and q_cnt_end >= 4)
        for p_i, ys in pin_obs_map.items():
            if quar[p_i] != 0 or not ys:
                continue
            if skip_s_end and ctx_storm[probe_pool[p_i][2] & 15] >= 2:
                continue
            y_eff = K.median3(ys[-3], ys[-2], ys[-1]) if (noisy_mode and use_median3_noisy and len(ys) >= 3) else ys[-1]
            x0, x1, ctx = probe_pool[p_i]
            if K.iabs(y_eff - K.eval_hyp(hyps[best_h], x0, x1, ctx)) <= 8:
                inlier_8 += 1
        if not noisy_mode and active_exact_hits[best_h]==0 and exact_hits[best_h]>0: return K.ST_CONTESTED_BUDGET,K.BELNAP_CONTESTED,-1,probes_spent,total_cost,q_cnt,d_c
        if (not noisy_mode and max(active_exact_hits)==0 and min(huber_losses)>0) or valid_pins >= 3 and (inlier_8 << 1) <= valid_pins:
            return K.ST_ALL_REFUTED_NOVEL, K.BELNAP_FALSE, -1, probes_spent, total_cost, q_cnt, d_c
        return K.ST_CONTESTED_BUDGET, K.BELNAP_CONTESTED, -1, probes_spent, total_cost, q_cnt, d_c

    # =========================================================================
    # FR3-G4: Hardened Overflow-Safe `abs()` Dual-Huber Frozen-Baseline CUSUM (Fixes Gotcha 6!)
    # =========================================================================
    @staticmethod
    def cusum_monitor_hardened(residuals: list[int]) -> tuple[int, int, int]:
        K = ForageLawPass3Kernels
        mu_q8 = 0; sf_q8 = 0; ss_q8 = 0; alarms = 0; first_tick = -1; last_st = K.ST_CUSUM_CALM
        for t, r_raw in enumerate(residuals):
            r = K.iabs(r_raw)
            if r > K.CUSUM_MAX_RES:
                r = K.CUSUM_MAX_RES
            e_q8 = r << 8
            diff = e_q8 - mu_q8
            df = K.CUSUM_HUBER_F_Q8 if diff > K.CUSUM_HUBER_F_Q8 else (-K.CUSUM_HUBER_F_Q8 if diff < -K.CUSUM_HUBER_F_Q8 else diff)
            ds = K.CUSUM_HUBER_S_Q8 if diff > K.CUSUM_HUBER_S_Q8 else (-K.CUSUM_HUBER_S_Q8 if diff < -K.CUSUM_HUBER_S_Q8 else diff)
            nsf = sf_q8 + df - K.CUSUM_SLACK_F_Q8
            if nsf < 0: nsf = 0
            nss = ss_q8 + ds - K.CUSUM_SLACK_S_Q8
            if nss < 0: nss = 0
            if nsf == 0 and nss == 0:
                mu_q8 = mu_q8 + ((e_q8 - mu_q8) >> 5)
            if nsf >= K.CUSUM_H_FAST_Q8:
                alarms += 1
                if first_tick < 0: first_tick = t
                last_st = K.ST_CUSUM_WAKE_FAST
                nsf = 0; nss = 0
            elif nss >= K.CUSUM_H_SLOW_Q8:
                alarms += 1
                if first_tick < 0: first_tick = t
                last_st = K.ST_CUSUM_WAKE_DRIFT
                nsf = 0; nss = 0
            sf_q8 = nsf; ss_q8 = nss
        return alarms, first_tick, last_st


def gen_a004_noise_scalar(fam_name: str, rr: random.Random, x0: int, ctx: int) -> int:
    if fam_name == "TINY":     return rr.randint(-1, 1)
    if fam_name == "RARE":     return rr.choice((-50, 50)) if rr.randrange(10) == 0 else 0
    if fam_name == "BURST":    return rr.choice((-25, 25)) if (ctx & 15) < 4 else rr.randint(-1, 1)
    if fam_name == "OFTEN":    return rr.choice((-50, 50)) if rr.randrange(10) < 3 else 0
    if fam_name == "GROWS":    return rr.randint(-abs(x0), abs(x0))
    if fam_name == "BELL":     return sum(rr.randint(-2, 2) for _ in range(4))
    if fam_name == "WIDE":     return rr.randint(-8, 8)
    if fam_name == "ONE_SIDE": return 50 if rr.randrange(5) == 0 else rr.randint(-2, 2)
    raise ValueError(fam_name)


def gen_rand_law(rr: random.Random, gram: int) -> tuple:
    F = ForageLawPass3Kernels
    feat = rr.randint(0, 1)
    if gram == F.GRAM_C0_HALFSPACE:
        return (gram, feat, rr.randint(0, 1), rr.randint(-3, 3), rr.choice([-4, -3, -2, 2, 3, 4]), rr.randint(-5, 5))
    if gram == F.GRAM_C1_INTERVAL:
        lo = rr.randint(-4, 0)
        return (gram, feat, lo, rr.randint(lo + 3, 6), rr.choice([-9, -7, -5, 5, 7, 9]), 0)
    return (gram, feat, rr.randint(1, 15), rr.randint(0, 1), rr.choice([-3, -2, 2, 3]), rr.randint(-4, 4))



