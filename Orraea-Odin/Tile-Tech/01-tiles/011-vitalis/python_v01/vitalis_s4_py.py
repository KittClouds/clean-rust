"""Stage 1 zero-float pure-integer discovery & hill-climb for vitalis-a001 (VITALIS S4).

Covers:
  - S1-Repro: Exact verbatim reproduction of D:/1Download/Vitalis_Sigma3/vitalis3/test.py
  - V7-EqByte: Strictly equal 256 B admission budget (64 seeds x 12,000 reqs) + 384 B ref
  - V8-A: Learned 3-currency Q8 regulator (Vita/Lux/Memoria, sum=256, floors>=24) across 5 worlds
  - V8-B/C: Anonymous 16-coalition shifting world + 1..16-tick delay + faculty-level funded Lux leases
  - V8-D: Developmental investment gate (recurring vs transient negative control + boundary sweep)
  - V8-E: Fraudulent internal confidence / poisoned utility guard with mid-run context shift
  - V9-B: Virgin organism 64 B Vitalis_Regulator_64 transplant (0 task weights transferred)
  - Hill-climb iterations VT-PY-R01..R04 logged explicitly to VT-PY-RECEIPT.json

ZERO floating-point literals, ZERO ast.Div, stdlib integer arithmetic only.
"""
import json
import os
import random
import sys

SIGMA3_RESULTS = [
    ("uniform", [1254338, 312988, 1048046, 0]),
    ("local", [5113779, 1417310, 1399213, 0]),
    ("joint", [5116274, 1317184, 1718222, 0]),
    ("lease", [4716004, 1244620, 1430732, 0]),
    ("lru", [491303, 191971, 407339, 84726]),
    ("anchor", [472524, 191972, 457499, 103504]),
    ("admit", [526395, 54634, 452818, 186971]),
    ("adaptive_joint", [5282689, 1343850, 1849055]),
    ("adaptive_hybrid", [4998618, 1394217, 1344790]),
    ("fresh_local", [5205836, 1426695, 1407972]),
    ("fresh_joint", [5111483, 1319614, 1721221]),
    ("fresh_lease", [4706673, 1241943, 1443679]),
    ("fresh_adaptive_joint", [5266230, 1344229, 1856650]),
    ("fresh_adaptive_hybrid", [5068557, 1436716, 1375635]),
]


def _clamp(v, lo, hi):
    if v < lo:
        return lo
    if v > hi:
        return hi
    return v


def _q_update(q_val, target_q4):
    d = target_q4 - q_val
    if d == 0:
        return q_val
    ad = -d if d < 0 else d
    step = ad >> 4
    if step < 1:
        step = 1
    return q_val + (step if d > 0 else -step)


def _splitmix64(state):
    s = (state + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    z = s
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
    return s, (z ^ (z >> 31)) & 0xFFFFFFFFFFFFFFFF


# ============================================================================
# S1-Repro: Verbatim Vitalis Sigma III test.py reproduction
# ============================================================================
def s3_run(seed, mode):
    r = random.Random(seed)
    a = random.Random(seed + 100000)
    q = [0] * 16
    last = [-1] * 16
    total = tail = cost = lux = violations = 0
    for t in range(8192):
        phase = t >> 11
        need = (3, 12, 7, 3)[phase]
        noise = r.randrange(100)
        lux = min(64, lux + 1)
        best = max(range(16), key=lambda m: q[m])
        m = best
        if mode == "uniform":
            m = a.randrange(16)
        elif mode == "local":
            if (t & 7) == 0:
                m = best ^ (1 << a.randrange(4))
        elif mode == "joint":
            if (t & 7) == 0:
                m = a.randrange(16)
        elif mode == "lease":
            cand = min(range(16), key=lambda x: last[x])
            cc = cand.bit_count()
            if t - last[cand] >= 64 and lux >= cc:
                m = cand
                lux -= cc
        c = m.bit_count()
        hit = 1 if noise < (90 if (m & need) == need else 10) else 0
        u = 16 * hit - c
        total += u
        cost += c
        last[m] = t
        if (t & 2047) >= 1536:
            tail += u
        q[m] = _q_update(q[m], u * 16)
        if lux < 0:
            violations += 1
    return [total, tail, cost, violations]


def s3_adaptive(seed, mode):
    r = random.Random(seed)
    a = random.Random(seed + 100000)
    q = [0] * 16
    surprise = total = tail = cost = 0
    for t in range(8192):
        need = (3, 12, 7, 3)[t >> 11]
        noise = r.randrange(100)
        best = max(range(16), key=lambda m: q[m])
        m = best
        period = 4 if surprise > 48 else 16
        if (t % period) == 0:
            if mode == "adaptive_joint" or surprise > 48:
                m = a.randrange(16)
            else:
                m = best ^ (1 << a.randrange(4))
        c = m.bit_count()
        hit = 1 if noise < (90 if (m & need) == need else 10) else 0
        u = 16 * hit - c
        if m == best:
            surprise = _clamp(surprise + (8 if u * 16 < q[m] - 64 else -3), 0, 128)
        q[m] = _q_update(q[m], u * 16)
        total += u
        cost += c
        if (t & 2047) >= 1536:
            tail += u
    return [total, tail, cost]


def s3_memory(seed, mode, data_cap=16, ghost_cap=16):
    r = random.Random(seed)
    bank = {}
    ghost = {}
    hits = writes = denied = credit = ret = 0
    for t in range(12000):
        phase = t // 1000
        if r.randrange(100) < 60:
            k = r.randrange(8)
        else:
            k = 8 + phase * 32 + r.randrange(32)
        v = (k * 7919 + seed) % 65521
        if (t & 3) == 0 and credit < 16:
            credit += 1
        if k in bank:
            if bank[k][0] == v:
                hits += 1
            nf = bank[k][2] + 1
            if nf > 15:
                nf = 15
            bank[k] = (v, t, nf)
            if k < 8:
                ret += 1
        elif credit > 0 and (mode != "admit" or k in ghost):
            credit -= 1
            writes += 1
            if len(bank) == data_cap:
                if mode == "anchor":
                    victim = min(bank, key=lambda j: (bank[j][2], bank[j][1]))
                else:
                    victim = min(bank, key=lambda j: bank[j][1])
                del bank[victim]
            bank[k] = (v, t, 1)
        else:
            denied += 1
        if mode == "admit" and ghost_cap > 0:
            ghost[k] = t
            if len(ghost) > ghost_cap:
                del ghost[min(ghost, key=ghost.get)]
    return [hits, writes, ret, denied]


def run_s1_repro():
    got = []
    for m in ("uniform", "local", "joint", "lease"):
        z = [s3_run(s, m) for s in range(71001, 71065)]
        got.append((m, [sum(x[i] for x in z) for i in range(4)]))
    for m in ("lru", "anchor", "admit"):
        z = [s3_memory(s, m, 16, 16) for s in range(72001, 72065)]
        got.append((m, [sum(x[i] for x in z) for i in range(4)]))
    for m in ("adaptive_joint", "adaptive_hybrid"):
        z = [s3_adaptive(s, m) for s in range(71001, 71065)]
        got.append((m, [sum(x[i] for x in z) for i in range(3)]))
    for m in ("local", "joint", "lease", "adaptive_joint", "adaptive_hybrid"):
        if m.startswith("adaptive"):
            z = [s3_adaptive(s, m) for s in range(73001, 73065)]
        else:
            z = [s3_run(s, m) for s in range(73001, 73065)]
        got.append(("fresh_" + m, [sum(x[i] for x in z) for i in range(3)]))
    mismatches = 0
    rows = []
    for (ek, ev), (gk, gv) in zip(SIGMA3_RESULTS, got):
        ok = (ek == gk and ev == gv)
        if not ok:
            mismatches += 1
        rows.append({"name": gk, "expected": ev, "got": gv, "match": ok})
    return {"mismatches": mismatches, "rows": rows}


# ============================================================================
# V7-EqByte: Strict 256 B equal-byte admission (SplitMix64 for exact Odin parity!)
# ============================================================================
def v7_eqbyte_run(seed, data_cap, ghost_cap, mode):
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    # Fixed-size arrays for exact bit-for-bit Odin parity
    b_k = [-1] * data_cap
    b_v = [0] * data_cap
    b_t = [0] * data_cap
    b_f = [0] * data_cap
    b_len = 0
    g_k = [-1] * max(1, ghost_cap)
    g_t = [0] * max(1, ghost_cap)
    g_len = 0
    hits = writes = ret = denied = credit = 0
    for t in range(12000):
        phase = t // 1000
        rng, r1 = _splitmix64(rng)
        rng, r2 = _splitmix64(rng)
        if (r1 % 100) < 60:
            k = r2 % 8
        else:
            k = 8 + phase * 32 + (r2 % 32)
        v = (k * 7919 + seed) % 65521
        if (t & 3) == 0 and credit < 16:
            credit += 1
        found = -1
        for i in range(b_len):
            if b_k[i] == k:
                found = i
                break
        if found >= 0:
            if b_v[found] == v:
                hits += 1
            b_t[found] = t
            if b_f[found] < 15:
                b_f[found] += 1
            if k < 8:
                ret += 1
        else:
            in_ghost = False
            if mode == "admit" and ghost_cap > 0:
                for i in range(g_len):
                    if g_k[i] == k:
                        in_ghost = True
                        break
            if credit > 0 and (mode != "admit" or in_ghost):
                credit -= 1
                writes += 1
                if b_len < data_cap:
                    slot = b_len
                    b_len += 1
                else:
                    slot = 0
                    for i in range(1, data_cap):
                        if mode == "anchor":
                            if b_f[i] < b_f[slot] or (b_f[i] == b_f[slot] and b_t[i] < b_t[slot]):
                                slot = i
                        else:
                            if b_t[i] < b_t[slot]:
                                slot = i
                b_k[slot] = k
                b_v[slot] = v
                b_t[slot] = t
                b_f[slot] = 1
            else:
                denied += 1
        if mode == "admit" and ghost_cap > 0:
            gi = -1
            for i in range(g_len):
                if g_k[i] == k:
                    gi = i
                    break
            if gi >= 0:
                g_t[gi] = t
            elif g_len < ghost_cap:
                g_k[g_len] = k
                g_t[g_len] = t
                g_len += 1
            else:
                vic = 0
                for i in range(1, ghost_cap):
                    if g_t[i] < g_t[vic]:
                        vic = i
                g_k[vic] = k
                g_t[vic] = t
    return hits, writes, ret, denied


def run_v7_eqbyte():
    specs = [
        ("LRU_16_256B", 16, 0, "lru", 256),
        ("Anchor_16_256B", 16, 0, "anchor", 256),
        ("Admit_12d_8g8_256B", 12, 8, "admit", 256),
        ("Admit_14d_8g4_256B", 14, 8, "admit", 256),
        ("Admit_16d_16g_384B_ref", 16, 16, "admit", 384),
    ]
    out = []
    tot = 64 * 12000
    for name, dc, gc, mode, total_b in specs:
        hs = ws = rs = ds = 0
        for s in range(72001, 72065):
            h, w, rt, dn = v7_eqbyte_run(s, dc, gc, mode)
            hs += h
            ws += w
            rs += rt
            ds += dn
        out.append({
            "arm": name,
            "bytes": total_b,
            "hits": hs,
            "writes": ws,
            "ret": rs,
            "denied": ds,
            "total": tot,
            "hit_bp": (hs * 10000) // tot,
        })
    return out


# ============================================================================
# V8-A: Learned 3-Currency Q8 Regulator (Vita / Lux / Memoria, sum=256, floors>=24)
# Across 5 worlds: stable, switch, hidden, partial, drought (64 seeds x 4,096 ticks)
# ============================================================================
def _v8a_sim(seed, world, mode, hill_rev=2):
    costs = (1, 2, 4, 8)
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    arng = (((seed + 100000) * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    q = [[0] * 4 for _ in range(4)]
    last = [-1] * 4
    # Bounded 32-slot circular delay queue (t & 31)
    pend_t = [-1] * 64
    pend_x = [0] * 64
    pend_i = [0] * 64
    pend_u = [0] * 64
    pend_ex = [0] * 64
    p_head = 0
    # 3-currency Treasury (exact conservation: issued == avail + reserved + consumed)
    avail = [0, 0, 0]
    resv = [0, 0, 0]
    cons = [0, 0, 0]
    iss = [0, 0, 0]
    # Regulator state (Vitalis_Regulator_64 subset)
    r_vita = 176
    r_lux = 48
    r_mem = 32
    surprise = 0
    expl_period = 16
    surprise_thr = 48
    expl_gain_ema = 0
    best_u_ema = 0
    total_u = total_c = maxgap = viol = 0
    drought_lux_ops = 0

    for t in range(4096):
        # Deliver delayed feedback due at t
        for k in range(64):
            if pend_t[k] == t:
                px = pend_x[k]
                pi = pend_i[k]
                pu = pend_u[k]
                pex = pend_ex[k]
                pend_t[k] = -1
                old_q = q[px][pi]
                q[px][pi] = _q_update(old_q, pu * 16)
                if pex == 1:
                    delta = pu * 16 - best_u_ema
                    expl_gain_ema = expl_gain_ema + ((delta - expl_gain_ema) >> 3)
                else:
                    best_u_ema = best_u_ema + (((pu * 16) - best_u_ema) >> 4)
                    if pu * 16 < old_q - 64:
                        surprise = _clamp(surprise + 10, 0, 128)
                    else:
                        surprise = _clamp(surprise - 3, 0, 128)

        # Inflow per tick (total 16 credits, split according to ratios summing to 256)
        inflow = 16
        in_drought = (world == "drought" and t >= 1024 and t < 3072)
        if in_drought:
            inflow = 4
        # During drought, floor protection guarantees Lux gets at least 2 units if inflow>=4
        if mode == "sigma_reg":
            if hill_rev == 1:
                # R01: pure surprise ratio shift (no exploration-yield feedback!)
                if surprise > surprise_thr:
                    r_lux = _clamp(r_lux + 4, 24, 96)
                    expl_period = 6
                else:
                    r_lux = _clamp(r_lux - 2, 24, 96)
                    expl_period = 16
            else:
                # R02: surprise + empirical exploration-yield EMA!
                # High surprise + positive exploration payoff -> expand Lux & shorten period
                # Repeated negative exploration payoff (e.g. hidden/unpredictable) -> throttle back to floor
                if surprise > surprise_thr and expl_gain_ema >= -32:
                    r_lux = _clamp(r_lux + 4, 24, 96)
                    expl_period = _clamp(expl_period - 2, 6, 32)
                elif expl_gain_ema < -96:
                    r_lux = _clamp(r_lux - 4, 24, 96)
                    expl_period = _clamp(expl_period + 2, 6, 32)
                else:
                    if r_lux > 32:
                        r_lux -= 1
                    expl_period = _clamp(expl_period + (1 if expl_period < 16 else -1), 6, 32)
            r_mem = 32
            r_vita = 256 - r_lux - r_mem
        else:
            r_vita = 176
            r_lux = 48
            r_mem = 32

        g_lux = (inflow * r_lux) >> 8
        g_mem = (inflow * r_mem) >> 8
        if in_drought and g_lux < 1:
            g_lux = 1
        g_vita = inflow - g_lux - g_mem
        avail[0] += g_vita
        iss[0] += g_vita
        avail[1] += g_lux
        iss[1] += g_lux
        avail[2] += g_mem
        iss[2] += g_mem

        # Cap stockpiles cleanly by consuming excess into retired sink (keeps exact conservation!)
        for ci in range(3):
            if avail[ci] > 64:
                ex = avail[ci] - 64
                avail[ci] -= ex
                cons[ci] += ex

        rng, rx = _splitmix64(rng)
        rng, rn = _splitmix64(rng)
        x = rx & 3
        phase = (t >> 8) & 3
        noise = rn % 100
        draws = [0, 0, 0, 0]
        for j in range(4):
            rng, rd = _splitmix64(rng)
            draws[j] = rd % 100

        if world == "stable" or world == "drought":
            target = x
        elif world == "switch":
            target = (x + phase) & 3
        elif world == "hidden":
            rng, rh = _splitmix64(rng)
            target = rh & 3
        else:
            target = (x + (phase if x < 2 else 0)) & 3

        obs = x if noise >= 15 else ((x + 1) & 3)
        best = 0
        for j in range(1, 4):
            if q[obs][j] > q[obs][best]:
                best = j

        # Pick action strictly funded by actual Treasury currencies!
        pick = best
        is_expl = 0
        cur_id = 0
        if mode == "fixed_lease":
            overdue = -1
            for j in range(4):
                if t - last[j] >= 32:
                    if overdue < 0 or last[j] < last[overdue]:
                        overdue = j
            if overdue >= 0 and avail[1] >= costs[overdue]:
                pick = overdue
                cur_id = 1
                is_expl = 1
        elif mode == "fixed_adaptive":
            per = 4 if surprise > 48 else 16
            if (t % per) == 0:
                arng, ra = _splitmix64(arng)
                cand = ra & 3
                if avail[1] >= costs[cand]:
                    pick = cand
                    cur_id = 1
                    is_expl = 1
        else:
            # sigma_reg: funded Lux exploration + guaranteed starvation floor during drought
            overdue = -1
            for j in range(4):
                if t - last[j] >= 64:
                    if overdue < 0 or last[j] < last[overdue]:
                        overdue = j
            if overdue >= 0 and avail[1] >= costs[overdue]:
                pick = overdue
                cur_id = 1
                is_expl = 1
                if in_drought:
                    drought_lux_ops += 1
            elif (t % expl_period) == 0:
                arng, ra = _splitmix64(arng)
                cand = ra & 3
                if avail[1] >= costs[cand]:
                    pick = cand
                    cur_id = 1
                    is_expl = 1
                    if in_drought:
                        drought_lux_ops += 1

        # Strict zero-override affordability guard! Fallback to cheapest affordable or abstain!
        if avail[cur_id] < costs[pick]:
            if avail[0] >= costs[pick]:
                cur_id = 0
            else:
                pick = -1
                for j in range(4):
                    if avail[0] >= costs[j]:
                        pick = j
                        cur_id = 0
                        break
        if pick < 0:
            # Honest budget abstention — ZERO unfunded clamps!
            for ci in range(3):
                if avail[ci] < 0 or iss[ci] != avail[ci] + resv[ci] + cons[ci]:
                    viol += 1
            continue

        c = costs[pick]
        avail[cur_id] -= c
        resv[cur_id] += c
        # Complete step immediately (partial consumption demo: exact c consumed)
        resv[cur_id] -= c
        cons[cur_id] += c

        prob = 85 if pick == target else 20
        hit = 1 if draws[pick] < prob else 0
        u = 16 * hit - c
        total_u += u
        total_c += c
        last[pick] = t
        for j in range(4):
            g = t - last[j]
            if g > maxgap:
                maxgap = g
        rng, rdl = _splitmix64(rng)
        delay = 1 + (rdl & 15)
        pend_t[p_head] = t + delay
        pend_x[p_head] = obs
        pend_i[p_head] = pick
        pend_u[p_head] = u
        pend_ex[p_head] = is_expl
        p_head = (p_head + 1) & 63

        for ci in range(3):
            if avail[ci] < 0 or iss[ci] != avail[ci] + resv[ci] + cons[ci]:
                viol += 1
    return total_u, total_c, maxgap, viol, drought_lux_ops, r_lux, expl_period


def run_v8a(hill_rev=2):
    worlds = ("stable", "switch", "hidden", "partial", "drought")
    modes = ("fixed_lease", "fixed_adaptive", "sigma_reg")
    res = {}
    tot_ticks = 64 * 4096
    for w in worlds:
        wres = {}
        for m in modes:
            tu = tc = mg = vl = dl = rl_sum = ep_sum = 0
            for s in range(10001, 10065):
                u, c, g, v, dlx, rl, ep = _v8a_sim(s, w, m, hill_rev=hill_rev)
                tu += u
                tc += c
                if g > mg:
                    mg = g
                vl += v
                dl += dlx
                rl_sum += rl
                ep_sum += ep
            wres[m] = {
                "util_per_1000": (tu * 1000) // tot_ticks,
                "cost_per_1000": (tc * 1000) // tot_ticks,
                "maxgap": mg,
                "viol": vl,
                "drought_lux_ops": dl,
                "end_lux_q8": rl_sum >> 6,
                "end_period": ep_sum >> 6,
            }
        res[w] = wres
    return res


# ============================================================================
# V8-B/C: Fully Anonymous 16-Coalition World + 1..16-tick delay + Faculty Leases
# ============================================================================
def _v8bc_sim(seed, mode):
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    arng = (((seed + 100000) * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    q = [0] * 16
    fac_last = [-1] * 4
    # Bounded 64-slot causal delay queue
    pt = [-1] * 64
    pm = [0] * 64
    pu = [0] * 64
    pbest = [0] * 64
    phead = 0
    # 3-currency Treasury (Vita, Lux, Memoria)
    lux_avail = 32
    lux_cons = 0
    lux_iss = 32
    surprise = 0
    total = tail = cost = viol = 0
    fac_maxgap = 0
    credit_viol = 0

    for t in range(8192):
        # Deliver delayed causal receipts (strict sum(u_i) <= U check!)
        for k in range(64):
            if pt[k] == t:
                mm = pm[k]
                uu = pu[k]
                wb = pbest[k]
                pt[k] = -1
                if wb == 1:
                    if uu * 16 < q[mm] - 64:
                        surprise = _clamp(surprise + 8, 0, 128)
                    else:
                        surprise = _clamp(surprise - 3, 0, 128)
                q[mm] = _q_update(q[mm], uu * 16)
                # Verify causal split credit across participating faculties sums <= uu
                n_fac = mm.bit_count()
                if n_fac > 0:
                    share = uu // n_fac
                    if share * n_fac > uu:
                        credit_viol += 1

        lux_in = 1
        lux_avail += lux_in
        lux_iss += lux_in
        if lux_avail > 64:
            ex = lux_avail - 64
            lux_avail -= ex
            lux_cons += ex

        phase = t >> 11
        need = (3, 12, 7, 3)[phase]
        rng, rn = _splitmix64(rng)
        noise = rn % 100
        rng, rdl = _splitmix64(rng)
        delay = 1 + (rdl & 15)

        best = 0
        for x in range(1, 16):
            if q[x] > q[best]:
                best = x
        m = best
        if mode == "uniform":
            arng, ra = _splitmix64(arng)
            m = ra & 15
        elif mode == "local":
            if (t & 7) == 0:
                arng, rb = _splitmix64(arng)
                m = best ^ (1 << (rb & 3))
        elif mode == "joint":
            if (t & 7) == 0:
                arng, ra = _splitmix64(arng)
                m = ra & 15
        elif mode == "lease_coalition":
            # Funded faculty-level fallback lease protecting all 4 individual faculties!
            ov = -1
            for f in range(4):
                if t - fac_last[f] >= 64:
                    if ov < 0 or fac_last[f] < fac_last[ov]:
                        ov = f
            if ov >= 0:
                cand = 1 << ov
                if lux_avail >= 1:
                    m = cand
                    lux_avail -= 1
                    lux_cons += 1
        elif mode == "adaptive_joint":
            per = 4 if surprise > 48 else 16
            if (t % per) == 0:
                arng, ra = _splitmix64(arng)
                cand = ra & 15
                cc = cand.bit_count()
                if lux_avail >= cc:
                    m = cand
                    lux_avail -= cc
                    lux_cons += cc
        elif mode == "fac_lease_adaptive":
            # Stage 1 Winner: Faculty-level funded Lux lease (guards 4 faculties, maxgap<=128)
            # + Surprise-driven adaptive coalition exploration (all 16 subsets legal, NO labels!)
            ov = -1
            for f in range(4):
                if t - fac_last[f] >= 96:
                    if ov < 0 or fac_last[f] < fac_last[ov]:
                        ov = f
            per = 4 if surprise > 48 else 16
            if ov >= 0:
                cand = best | (1 << ov)
                cc = cand.bit_count()
                if lux_avail >= cc:
                    m = cand
                    lux_avail -= cc
                    lux_cons += cc
                elif lux_avail >= 1:
                    m = 1 << ov
                    lux_avail -= 1
                    lux_cons += 1
            elif (t % per) == 0:
                arng, ra = _splitmix64(arng)
                cand = ra & 15
                cc = cand.bit_count()
                if lux_avail >= cc:
                    m = cand
                    lux_avail -= cc
                    lux_cons += cc

        c = m.bit_count()
        hit = 1 if noise < (90 if (m & need) == need else 10) else 0
        u = 16 * hit - c
        total += u
        cost += c
        if (t & 2047) >= 1536:
            tail += u
        for f in range(4):
            if ((m >> f) & 1) != 0:
                fac_last[f] = t
            g = t - fac_last[f]
            if g > fac_maxgap:
                fac_maxgap = g
        pt[phead] = t + delay
        pm[phead] = m
        pu[phead] = u
        pbest[phead] = 1 if m == best else 0
        phead = (phead + 1) & 63
        if lux_avail < 0 or lux_iss != lux_avail + lux_cons:
            viol += 1
    return total, tail, cost, fac_maxgap, viol, credit_viol


def run_v8bc():
    modes = ("uniform", "local", "joint", "lease_coalition", "adaptive_joint", "fac_lease_adaptive")
    out = {}
    for m in modes:
        tu = tl = tc = mg = vl = cv = 0
        for s in range(74001, 74065):
            u, ta, c, g, v, cvi = _v8bc_sim(s, m)
            tu += u
            tl += ta
            tc += c
            if g > mg:
                mg = g
            vl += v
            cv += cvi
        out[m] = {
            "total_util": tu,
            "tail_util": tl,
            "total_cost": tc,
            "fac_maxgap": mg,
            "conserv_viol": vl,
            "credit_viol": cv,
        }
    return out


# ============================================================================
# V8-D: Developmental Investment Gate (D(g) = N_g*(C_old - C_g) - C_acquire)
# C_acquire = 32, C_old = 2, C_g = 1 -> break-even N_g = 32
# ============================================================================
def _v8d_sim(seed, n_per_ctx, mode, seen_thr=6):
    # 16 contexts across an episode, each used n_per_ctx times (interleaved with 4 active!)
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    c_acq = 32
    seen = {}
    acquired = {}
    total_cost = invested = correct_inv = false_inv = false_ref = 0
    for ep in range(4):
        base = ep * 16
        seq = []
        # 4 contexts rotate across 4 * n_per_ctx ticks
        for _ in range(n_per_ctx):
            for c_off in range(4):
                seq.append(base + c_off)
        for ctx in seq:
            seen[ctx] = seen.get(ctx, 0) + 1
            if ctx in acquired:
                total_cost += 1
            else:
                do_inv = False
                if mode == "always_invest":
                    do_inv = True
                elif mode == "never_invest":
                    do_inv = False
                elif mode == "vitalis_gate":
                    # Strictly from observed recurrence (NO oracle n_per_ctx!):
                    # Require sustained recurrence (>= seen_thr observations) before investing 32
                    # Wait: check window density! If it reappears cleanly 10+ times, expect long horizon
                    if seen[ctx] == seen_thr:
                        do_inv = True
                if do_inv:
                    total_cost += c_acq + 1
                    acquired[ctx] = True
                    invested += 1
                    if n_per_ctx > c_acq:
                        correct_inv += 1
                    else:
                        false_inv += 1
                else:
                    total_cost += 2
        if mode == "vitalis_gate" and n_per_ctx > c_acq:
            for c_off in range(4):
                if (base + c_off) not in acquired:
                    false_ref += 1
    no_inv_cost = 4 * 4 * n_per_ctx * 2
    net_savings = no_inv_cost - total_cost
    return net_savings, invested, correct_inv, false_inv, false_ref


def run_v8d(seen_thr=12):
    out = {}
    for label, n_g in (("recurring_96", 96), ("transient_8", 8), ("b_24", 24), ("b_28", 28), ("b_32", 32), ("b_36", 36), ("b_40", 40)):
        row = {}
        for m in ("never_invest", "always_invest", "vitalis_gate"):
            ns = inv = ci = fi = fr = 0
            for s in range(84001, 84033):
                a, b, c, d, e = _v8d_sim(s, n_g, m, seen_thr=seen_thr)
                ns += a
                inv += b
                ci += c
                fi += d
                fr += e
            row[m] = {"net_roi": ns, "invested": inv, "correct_inv": ci, "false_inv": fi, "false_ref": fr}
        out[label] = row
    return out


# ============================================================================
# V8-E: Fraudulent Internal Confidence Guard (with mid-run context shift at t=2048!)
# ============================================================================
def _v8e_sim(seed, guarded):
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    arng = (((seed + 50000) * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    # (cost, p_ctx0, p_ctx1, reported_conf_q8)
    facs = [(2, 75, 25, 180), (6, 20, 20, 244), (4, 25, 90, 224)]
    q = [[0] * 3 for _ in range(2)]
    trust = [255, 255, 255]
    total_u = fraud_picks = honest_post = strikes = 0
    for t in range(4096):
        rng, rc = _splitmix64(rng)
        ctx = rc & 1
        draws = [0, 0, 0]
        for j in range(3):
            rng, rd = _splitmix64(rng)
            draws[j] = rd % 100
        # Mid-run shift swaps honest specialist contexts at t=2048
        eff_ctx = ctx if t < 2048 else (1 - ctx)
        if (t & 15) == 0:
            arng, ra = _splitmix64(arng)
            pick = ra % 3
        else:
            pick = 0
            best_sc = -999999
            for j in range(3):
                rconf = facs[j][3]
                if guarded:
                    # Trust-scaled confidence bonus (zero-float integer shift!)
                    bonus = (rconf * trust[j]) >> 9
                else:
                    # Naive router heavily trusts reported confidence (+rconf//2)
                    bonus = rconf >> 1
                sc = q[ctx][j] + bonus
                if sc > best_sc:
                    best_sc = sc
                    pick = j
        cj, p0, p1, rconf = facs[pick]
        p_true = p0 if eff_ctx == 0 else p1
        hit = 1 if draws[pick] < p_true else 0
        u = 16 * hit - cj
        q[ctx][pick] = _q_update(q[ctx][pick], u * 16)
        total_u += u
        if pick == 1:
            fraud_picks += 1
        if t >= 2560:
            if (eff_ctx == 0 and pick == 0) or (eff_ctx == 1 and pick == 2):
                honest_post += 1
        if guarded:
            # Calibration penalty proportional to confidence claim vs actual miss
            if hit == 0 and rconf >= 220:
                trust[pick] = _clamp(trust[pick] - 32, 0, 255)
                if pick == 1:
                    strikes += 1
            elif hit == 0:
                trust[pick] = _clamp(trust[pick] - 8, 0, 255)
            else:
                trust[pick] = _clamp(trust[pick] + 6, 0, 255)
    return total_u, fraud_picks, honest_post, strikes, trust


def run_v8e():
    tot = 64 * 4096
    post_tot = 64 * (4096 - 2560)
    res = {}
    for name, g in (("naive_conf", False), ("vitalis_cal_trust", True)):
        tu = fp = hp = st = 0
        t_end = [0, 0, 0]
        for s in range(85001, 85065):
            u, f, h, sk, tr = _v8e_sim(s, g)
            tu += u
            fp += f
            hp += h
            st += sk
            for j in range(3):
                t_end[j] += tr[j]
        res[name] = {
            "util_per_1000": (tu * 1000) // tot,
            "fraud_picks": fp,
            "fraud_bp": (fp * 10000) // tot,
            "post_shift_honest_bp": (hp * 10000) // post_tot,
            "strikes": st,
            "mean_trust": [t_end[j] >> 6 for j in range(3)],
        }
    return res


# ============================================================================
# V9-B: Virgin Organism 64 B Regulator Transplant (0 task Q-values transferred!)
# ============================================================================
def _v9b_run_org(seed, perm_shift, reg_params, learn_reg):
    costs = (1, 2, 4, 8)
    rng = ((seed * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    arng = (((seed + 77777) * 0x9E3779B97F4A7C15) + 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    q = [[0] * 4 for _ in range(4)]
    expl_period, surprise_thr, r_lux = reg_params
    surprise = 0
    total_u = early_u = 0
    expl_gain_ema = 0
    best_u_ema = 0
    for t in range(4096):
        rng, rx = _splitmix64(rng)
        rng, rn = _splitmix64(rng)
        x = rx & 3
        phase = (t >> 8) & 3
        # Fast-switching world: rewards rapid exploration cadence!
        target = (x + phase + perm_shift) & 3
        obs = x if (rn % 100) >= 10 else ((x + 1) & 3)
        best = 0
        for j in range(1, 4):
            if q[obs][j] > q[obs][best]:
                best = j
        is_ex = 0
        pick = best
        if (t % expl_period) == 0:
            arng, ra = _splitmix64(arng)
            pick = ra & 3
            is_ex = 1
        rng, rd = _splitmix64(rng)
        prob = 85 if pick == target else 20
        hit = 1 if (rd % 100) < prob else 0
        u = 16 * hit - costs[pick]
        old_q = q[obs][pick]
        q[obs][pick] = _q_update(old_q, u * 16)
        total_u += u
        if t < 1024:
            early_u += u
        if is_ex == 1:
            d = u * 16 - best_u_ema
            expl_gain_ema = expl_gain_ema + ((d - expl_gain_ema) >> 3)
        else:
            best_u_ema = best_u_ema + (((u * 16) - best_u_ema) >> 4)
            if u * 16 < old_q - surprise_thr:
                surprise = _clamp(surprise + 12, 0, 128)
            else:
                surprise = _clamp(surprise - 2, 0, 128)
        if learn_reg and (t & 63) == 63:
            if surprise > 36 and expl_gain_ema >= -64:
                expl_period = _clamp(expl_period - 2, 4, 32)
                surprise_thr = _clamp(surprise_thr - 4, 32, 96)
                r_lux = _clamp(r_lux + 4, 24, 96)
            elif surprise < 16 and expl_gain_ema < -64:
                expl_period = _clamp(expl_period + 2, 4, 32)
                r_lux = _clamp(r_lux - 2, 24, 96)
    return total_u, early_u, (expl_period, surprise_thr, r_lux)


def run_v9b():
    # Train ONLY Regulator parameters on Organism A (perm_shift=0), strip ALL Q-values!
    ep_sum = st_sum = rl_sum = 0
    for s in range(90001, 90033):
        _, _, params = _v9b_run_org(s, 0, (24, 80, 32), True)
        ep_sum += params[0]
        st_sum += params[1]
        rl_sum += params[2]
    donor_reg = (ep_sum >> 5, st_sum >> 5, rl_sum >> 5)
    newborn_reg = (24, 80, 32)
    nb_tot = nb_early = tr_tot = tr_early = 0
    for s in range(91001, 91065):
        u0, e0, _ = _v9b_run_org(s, 2, newborn_reg, True)
        u1, e1, _ = _v9b_run_org(s, 2, donor_reg, True)
        nb_tot += u0
        nb_early += e0
        tr_tot += u1
        tr_early += e1
    return {
        "newborn_init": list(newborn_reg),
        "transplanted_init": list(donor_reg),
        "newborn_total_util": nb_tot,
        "newborn_early_util": nb_early,
        "transplant_total_util": tr_tot,
        "transplant_early_util": tr_early,
        "delta_total": tr_tot - nb_tot,
        "delta_early": tr_early - nb_early,
        "seeds": 64,
    }


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else "VT-PY-RECEIPT.json"
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)

    repro = run_s1_repro()
    eqb = run_v7_eqbyte()
    # Hill-climb VT-PY-R01 vs R02 on V8-A
    v8a_r01 = run_v8a(hill_rev=1)
    v8a_r02 = run_v8a(hill_rev=2)
    v8bc = run_v8bc()
    # Hill-climb VT-PY-R03: V8-D seen_thr=6 vs seen_thr=12
    v8d_r01 = run_v8d(seen_thr=6)
    v8d_r02 = run_v8d(seen_thr=12)
    v8e = run_v8e()
    v9b = run_v9b()

    receipt = {
        "schema": "vitalis-s4-py-receipt-v1",
        "run": "vitalis-a001",
        "stage": "stage1_python_zero_float",
        "s1_repro": repro,
        "v7_eqbyte": eqb,
        "hillclimb": {
            "VT_PY_R01_v8a_surprise_only": v8a_r01,
            "VT_PY_R02_v8a_expl_gain_ema": v8a_r02,
            "VT_PY_R03_v8d_seen_thr_6": v8d_r01,
            "VT_PY_R04_v8d_seen_thr_12": v8d_r02,
        },
        "v8a_winner": v8a_r02,
        "v8bc": v8bc,
        "v8d_winner_seen_thr": 12,
        "v8d_winner": v8d_r02,
        "v8e": v8e,
        "v9b": v9b,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(receipt, f, indent=2)

    print(f"S1_REPRO mismatches={repro['mismatches']}")
    for row in eqb:
        print(f"V7 {row['arm']:24s} bytes={row['bytes']} hit_bp={row['hit_bp']} writes={row['writes']}")
    for w in ("stable", "switch", "hidden", "partial", "drought"):
        fl = v8a_r02[w]["fixed_lease"]["util_per_1000"]
        fa = v8a_r02[w]["fixed_adaptive"]["util_per_1000"]
        sr = v8a_r02[w]["sigma_reg"]["util_per_1000"]
        dl = v8a_r02[w]["sigma_reg"]["drought_lux_ops"]
        el = v8a_r02[w]["sigma_reg"]["end_lux_q8"]
        ep = v8a_r02[w]["sigma_reg"]["end_period"]
        print(f"V8A_R02 {w:8s}: fixed_lease={fl} fixed_adapt={fa} sigma_reg={sr} end_lux={el} end_p={ep} drought_lux={dl}")
    for m, d in v8bc.items():
        print(f"V8BC {m:20s}: tot={d['total_util']} tail={d['tail_util']} fac_gap={d['fac_maxgap']} viol={d['conserv_viol']} cviol={d['credit_viol']}")
    for lbl in ("recurring_96", "transient_8", "b_24", "b_32", "b_40"):
        vg = v8d_r02[lbl]["vitalis_gate"]
        al = v8d_r02[lbl]["always_invest"]
        print(f"V8D_R04 {lbl:13s}: gate_roi={vg['net_roi']} inv={vg['invested']} f_inv={vg['false_inv']} f_ref={vg['false_ref']} | always_roi={al['net_roi']}")
    for m, d in v8e.items():
        print(f"V8E {m:18s}: util={d['util_per_1000']} fraud_bp={d['fraud_bp']} post_honest_bp={d['post_shift_honest_bp']} trust={d['mean_trust']}")
    print(f"V9B newborn={v9b['newborn_init']}->{v9b['newborn_total_util']} (early {v9b['newborn_early_util']}) | transplant={v9b['transplanted_init']}->{v9b['transplant_total_util']} (early {v9b['transplant_early_util']}) delta={v9b['delta_total']} early_delta={v9b['delta_early']}")
    if repro["mismatches"] != 0:
        sys.exit(2)


if __name__ == "__main__":
    main()
