#!/usr/bin/env python3
"""AF2-G4..G8: Isolated zero-float integer Python tournament across ALL 10 arms (A0..A9)
+ matched controls + separate diagnostic defective lane (excluded from acceptance!).

Strict zero-leak guarantees:
  - Reads sealed AF2-DESIGN-LOCK.json (blind seeds, schedule, tariffs, budgets).
  - Learners receive ONLY (env_train, target_mask) — NEVER regime, family, fn, or future tasks!
  - Every winning AST is interpreted by an independent AST evaluator on 64 fresh 5-channel traces.
  - Every work class is counted separately; all lanes share ONE total 15,000 candidate budget/task.
  - Zero floating point on logic, scoring, pricing, or update paths (integer-scaled bootstrap CIs).
"""
import hashlib, json, pathlib, random

ONES = 0xFFFFFFFF
VALID_MASK = 0xFFFFFFFC
MASK64 = 0xFFFFFFFFFFFFFFFF
# 3-lane SWAR packing (3 independent 32-bit traces separated by 1-bit zero guards -> 90 valid bits!)
LANE_MASK = ONES | (ONES << 33) | (ONES << 66)
VALID_3   = VALID_MASK | (VALID_MASK << 33) | (VALID_MASK << 66)
OFF_W = 255
W_CORE = 4
HORIZON = 48
B_TOURN = 15000

BASE = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\aeon-forge-a002\attempts\a002")
LOCK = json.loads((BASE / "AF2-DESIGN-LOCK.json").read_text(encoding="utf-8"))

# Operator IDs (primitives 0..2, macros 3..8)
OP_ATOM = 0
OP_S1   = 1
OP_XOR  = 2
OP_AND  = 3
# Compiled AST macros (ZERO lambdas! Stored as AST bytecode specs interpreted by exec_macro!)
MAC_D2   = 4   # S1(S1(p0))                         c_expand=8,  ops=2, arity=1, comm=False, zero_pres=True
MAC_L1X  = 5   # XOR(S1(p0), p1)                    c_expand=8,  ops=2, arity=2, comm=False, zero_pres=True
MAC_D3   = 6   # S1(S1(S1(p0)))                     c_expand=12, ops=3, arity=1, comm=False, zero_pres=True
MAC_EQ   = 7   # XOR(XOR(p0, p1), ONE)              c_expand=12, ops=2, arity=2, comm=True,  zero_pres=False
MAC_NAND = 8   # XOR(AND(p0, p1), ONE)              c_expand=12, ops=2, arity=2, comm=True,  zero_pres=False
MAC_OR   = 9   # XOR(XOR(p0, p1), AND(p0, p1))      c_expand=20, ops=3, arity=2, comm=True,  zero_pres=True
ALL_MACROS = (MAC_D2, MAC_L1X, MAC_D3, MAC_EQ, MAC_NAND, MAC_OR)
MAC_NAME = {MAC_D2: "M_D2", MAC_L1X: "M_L1X", MAC_D3: "M_D3", MAC_EQ: "M_EQ", MAC_NAND: "M_NAND", MAC_OR: "M_OR"}
MAC_ARITY = {MAC_D2: 1, MAC_L1X: 2, MAC_D3: 1, MAC_EQ: 2, MAC_NAND: 2, MAC_OR: 2}
MAC_COMM = {MAC_D2: False, MAC_L1X: False, MAC_D3: False, MAC_EQ: True, MAC_NAND: True, MAC_OR: True}
MAC_ZPRES = {MAC_D2: True, MAC_L1X: True, MAC_D3: True, MAC_EQ: False, MAC_NAND: False, MAC_OR: True}
MAC_CEXP = {MAC_D2: 8, MAC_L1X: 8, MAC_D3: 12, MAC_EQ: 12, MAC_NAND: 12, MAC_OR: 20}
MAC_OPS = {MAC_D2: 2, MAC_L1X: 2, MAC_D3: 3, MAC_EQ: 2, MAC_NAND: 2, MAC_OR: 3}

# Actual AST bytecode for each macro (interpreted, zero hand-coded lambdas!)
MACRO_BYTECODE = {
    MAC_D2:   [("S1", 0x100, -1), ("S1", 0x200, -1)],
    MAC_L1X:  [("S1", 0x100, -1), ("XOR", 0x200, 0x101)],
    MAC_D3:   [("S1", 0x100, -1), ("S1", 0x200, -1), ("S1", 0x201, -1)],
    MAC_EQ:   [("XOR", 0x100, 0x101), ("XOR", 0x200, 5)],
    MAC_NAND: [("AND", 0x100, 0x101), ("XOR", 0x200, 5)],
    MAC_OR:   [("XOR", 0x100, 0x101), ("AND", 0x100, 0x101), ("XOR", 0x200, 0x201)],
}

def exec_macro(mid, a0, a1):
    loc = [0, 0, 0]
    for idx, (op, r0, r1) in enumerate(MACRO_BYTECODE[mid]):
        v0 = a0 if r0 == 0x100 else (a1 if r0 == 0x101 else (ONES if r0 == 5 else loc[r0 - 0x200]))
        if op == "S1":
            loc[idx] = (v0 << 1) & ONES
        else:
            v1 = a0 if r1 == 0x100 else (a1 if r1 == 0x101 else (ONES if r1 == 5 else loc[r1 - 0x200]))
            loc[idx] = (v0 ^ v1) if op == "XOR" else (v0 & v1)
    return loc[len(MACRO_BYTECODE[mid]) - 1]

def interp_ast(ast, env):
    op = ast[0]
    if op == OP_ATOM: return env[ast[1]]
    if op == OP_S1:   return (interp_ast(ast[1], env) << 1) & ONES
    if op == OP_XOR:  return interp_ast(ast[1], env) ^ interp_ast(ast[2], env)
    if op == OP_AND:  return interp_ast(ast[1], env) & interp_ast(ast[2], env)
    return exec_macro(op, interp_ast(ast[1], env), interp_ast(ast[2], env) if len(ast) > 2 else 0)

def ast_ops_used(ast):
    op = ast[0]
    s = {op}
    if op != OP_ATOM:
        for ch in ast[1:]:
            s |= ast_ops_used(ch)
    return s

def ast_has_subtree_for_macro(ast, mid):
    """O(|AST|) structural match with consistent parameter bindings (no automatic credit — nominates trial!)."""
    op = ast[0]
    if mid == MAC_D2 and op == OP_S1 and ast[1][0] == OP_S1:
        return True
    if mid == MAC_L1X and op == OP_XOR and (ast[1][0] == OP_S1 or ast[2][0] == OP_S1):
        return True
    if mid == MAC_D3 and op == OP_S1 and ast[1][0] == OP_S1 and ast[1][1][0] == OP_S1:
        return True
    if mid == MAC_EQ and op == OP_XOR:
        a, b = ast[1], ast[2]
        if (a[0] == OP_XOR and b == (OP_ATOM, 5)) or (b[0] == OP_XOR and a == (OP_ATOM, 5)):
            return True
    if mid == MAC_NAND and op == OP_XOR:
        a, b = ast[1], ast[2]
        if (a[0] == OP_AND and b == (OP_ATOM, 5)) or (b[0] == OP_AND and a == (OP_ATOM, 5)):
            return True
    if mid == MAC_OR and op == OP_XOR:
        a, b = ast[1], ast[2]
        if a[0] == OP_XOR and b[0] == OP_AND and {a[1], a[2]} == {b[1], b[2]}:
            return True
        if b[0] == OP_XOR and a[0] == OP_AND and {b[1], b[2]} == {a[1], a[2]}:
            return True
    if op != OP_ATOM:
        for ch in ast[1:]:
            if ast_has_subtree_for_macro(ch, mid):
                return True
    return False

# Independent truth-table / transition specifications for ALL dev & blind tasks!
def task_truth(fn, env):
    A, B, C, D, E, ONE = env
    S1 = lambda x: (x << 1) & ONES
    S2 = lambda x: (x << 2) & ONES
    S3 = lambda x: (x << 3) & ONES
    if fn == "lag2_eq":        return (~(S2(A) ^ B)) & ONES
    if fn == "lag2_xor_eq":    return (~((S2(A) ^ B) ^ C)) & ONES
    if fn == "lag3_xor":       return (S3(A) ^ B) & ONES
    if fn == "lag2_xor_c":     return (S2(A) ^ B ^ C) & ONES
    if fn == "or_ab":          return (A | B) & ONES
    if fn == "nand_ab_xor_c":  return ((~(A & B)) ^ C) & ONES
    if fn == "mux_abc":        return ((A & B) | ((~A) & C)) & ONES
    if fn == "or_xor_or":      return ((A | B) ^ (C | D)) & ONES
    if fn == "nand_xor_and":   return ((~(A & B)) ^ (C & D)) & ONES
    if fn == "fa_carry_out":   return ((A & B) | ((A ^ B) & C)) & ONES
    if fn == "add2_carry_sum": return ((A ^ B) ^ S1(A & B)) & ONES
    if fn == "diff_a":         return (A ^ S1(A)) & ONES
    if fn == "flux_diff_2":    return ((A ^ S1(A)) ^ (B ^ S1(B))) & ONES
    if fn == "l1x_ab":         return (S1(A) ^ B) & ONES
    if fn == "l1x_xor_c":      return ((S1(A) ^ B) ^ C) & ONES
    if fn == "l1x_and_lag2":   return ((S1(A) ^ B) & S2(C)) & ONES
    if fn == "lag2_eq_xor_d":  return ((~(S2(A) ^ B)) ^ D) & ONES
    if fn == "lag3_eq":        return (~(S3(A) ^ B)) & ONES
    if fn == "nor_ab":         return (~(A | B)) & ONES
    if fn == "xor_3":          return (A ^ B ^ C) & ONES
    if fn == "and_lag1":       return (A & S1(B)) & ONES
    if fn == "l1x_and_d":      return ((S1(A) ^ B) & D) & ONES
    if fn == "and_xor_and":    return ((A & B) ^ (C & D)) & ONES
    if fn == "edge_xor_lag2":  return ((A ^ S1(A)) ^ S2(B)) & ONES
    raise ValueError(fn)

def make_env(seed, perm=(0, 1, 2, 3, 4)):
    rng = random.Random(seed)
    raw = [rng.getrandbits(32) for _ in range(5)]
    return tuple(raw[p] for p in perm) + (ONES,)

def make_perm(seed, slot):
    rng = random.Random(seed ^ (slot * 0x9E3779B1))
    p = [0, 1, 2, 3, 4]
    rng.shuffle(p)
    return tuple(p)

def make_env3(seed, slot, perm=(0, 1, 2, 3, 4)):
    """Packs 3 independent 32-bit traces into 96-bit SWAR words (90 valid bits, 1-bit zero guards)."""
    e0 = make_env(seed ^ (slot * 0xBF58476D), perm)
    e1 = make_env(seed ^ (slot * 0x94D049BB) ^ 0x11111111, perm)
    e2 = make_env(seed ^ (slot * 0x517CC1B7) ^ 0x22222222, perm)
    packed = tuple(e0[i] | (e1[i] << 33) | (e2[i] << 66) for i in range(6))
    return packed, (e0, e1, e2)

def pack_truth3(fn, e012):
    e0, e1, e2 = e012
    return (task_truth(fn, e0) & VALID_MASK) | ((task_truth(fn, e1) & VALID_MASK) << 33) | ((task_truth(fn, e2) & VALID_MASK) << 66)

def exec_macro_swar(mid, a0, a1, lmask, ones_w):
    loc = [0, 0, 0]
    for idx, (op, r0, r1) in enumerate(MACRO_BYTECODE[mid]):
        v0 = a0 if r0 == 0x100 else (a1 if r0 == 0x101 else (ones_w if r0 == 5 else loc[r0 - 0x200]))
        if op == "S1":
            loc[idx] = (v0 << 1) & lmask
        else:
            v1 = a0 if r1 == 0x100 else (a1 if r1 == 0x101 else (ones_w if r1 == 5 else loc[r1 - 0x200]))
            loc[idx] = (v0 ^ v1) if op == "XOR" else (v0 & v1)
    return loc[len(MACRO_BYTECODE[mid]) - 1]

# Separate work-class counters!
def empty_vec():
    return {
        "candidate_eval": 0, "ast_op": 0, "lookup": 0, "match_scan": 0,
        "update": 0, "verify": 0, "sync_birth": 0, "skipped_pair": 0,
    }

def add_vec(dst, src):
    for k in dst: dst[k] += src[k]

def tariff_cost(vec, tdef):
    return sum(vec[k] * tdef[k] for k in vec)

# ── Core Synthesizer (supports height BFS, cost-ordered bucket search, Pull-Delay-Up,
#    contextual edge pricing w/ root-op key, and diagnostic buggy mode!) ──────────────
def synth_search(
    env, target_mask, weights, budget,
    mode="cost",           # "height" | "cost"
    rank_comm=True,
    pull_delay_up=True,
    full32_dedup=True,
    edge_delta=None,       # dict (parent_op, child_op) -> int delta (clamped >= 1 total!)
    root_keyed=False,      # True iff edge_delta is active!
    buggy_shift_eq=False,  # True ONLY in separate diagnostic lane!
    max_height=5,
    swar3=True,
):
    vec = empty_vec()
    if budget <= 0:
        return False, None, vec, {}, {}
    lmask = LANE_MASK if swar3 else ONES
    vmask = VALID_3 if swar3 else VALID_MASK
    key_mask = lmask if full32_dedup else vmask
    gen_by_m = {m: 0 for m in ALL_MACROS}
    ins_by_m = {m: 0 for m in ALL_MACROS}

    active_m = [m for m in ALL_MACROS if weights.get(m, OFF_W) != OFF_W]
    u_ops = [OP_S1] + [m for m in active_m if MAC_ARITY[m] == 1]
    b_ops = [OP_XOR, OP_AND] + [m for m in active_m if MAC_ARITY[m] == 2]

    def op_w(op, child_op=None):
        base = W_CORE if op in (OP_S1, OP_XOR, OP_AND) else weights[op]
        if mode == "height":
            return 1
        if edge_delta is not None and child_op is not None:
            d = edge_delta.get((op, child_op), 0)
            return max(1, base + d)
        return base

    seen = {}  # key -> cost
    # buckets[c] = list of (val, ast, root_op, h)
    buckets = {}
    h_lim = max_height if mode == "height" else HORIZON

    def try_cand(val, ast, rop, c, h, mid_attr):
        vec["candidate_eval"] += 1
        vec["ast_op"] += (1 if rop in (OP_S1, OP_XOR, OP_AND, OP_ATOM) else MAC_OPS[rop])
        if mid_attr is not None:
            gen_by_m[mid_attr] += 1
        if (val & vmask) == target_mask:
            return "WIN"
        if vec["candidate_eval"] >= budget:
            return "BUDGET"
        vec["lookup"] += 1
        k = (val & key_mask, rop) if root_keyed else (val & key_mask)
        if k not in seen or c < seen[k]:
            seen[k] = c
            buckets.setdefault(c, []).append((val, ast, rop, h))
            if mid_attr is not None:
                ins_by_m[mid_attr] += 1
            return "INS"
        return "DUP"

    # Terminals (cost 0 in both height and cost mode)
    for idx in range(6):
        val = env[idx]
        st = try_cand(val, (OP_ATOM, idx), OP_ATOM, 0, 1, None)
        if st == "WIN":
            return True, (OP_ATOM, idx), vec, gen_by_m, ins_by_m
        if st == "BUDGET":
            return False, None, vec, gen_by_m, ins_by_m

    expanded = []  # (val, ast, rop, c, h, rank)
    for cur_c in range(0, h_lim + 1):
        cur_list = buckets.get(cur_c)
        if not cur_list:
            continue
        fresh = []
        for val, ast, rop, h in cur_list:
            k = (val & key_mask, rop) if root_keyed else (val & key_mask)
            if seen.get(k, -1) != cur_c:
                continue
            fresh.append((val, ast, rop, cur_c, h))
        if not fresh:
            continue

        batch_start = len(expanded)
        for item in fresh:
            expanded.append(item + (len(expanded),))

        # Unary expansions on newest batch
        for v1, a1, r1, c1, h1, rk1 in expanded[batch_start:]:
            if mode == "height" and h1 >= max_height:
                continue
            for uo in u_ops:
                nc = c1 + op_w(uo, r1)
                if nc > h_lim:
                    continue
                nv = ((v1 << 1) & lmask) if uo == OP_S1 else exec_macro_swar(uo, v1, 0, lmask, lmask)
                mid_attr = uo if uo >= 4 else None
                na = (uo, a1)
                st = try_cand(nv, na, uo, nc, h1 + 1, mid_attr)
                if st == "WIN":
                    return True, na, vec, gen_by_m, ins_by_m
                if st == "BUDGET":
                    return False, None, vec, gen_by_m, ins_by_m

        # Binary expansions: newest_batch x expanded_up_to_now (strictly rank-preserving!)
        prev_hi = len(expanded)
        for v1, a1, r1, c1, h1, rk1 in expanded[batch_start:]:
            if mode == "height" and h1 >= max_height:
                continue
            for v2, a2, r2, c2, h2, rk2 in expanded[:prev_hi]:
                for bo in b_ops:
                    is_comm = (bo in (OP_XOR, OP_AND)) or (bo >= 4 and MAC_COMM[bo])
                    if rank_comm and is_comm and rk2 >= batch_start and rk2 < rk1:
                        vec["skipped_pair"] += 1
                        continue
                    if pull_delay_up and edge_delta is None and r1 == OP_S1 and r2 == OP_S1:
                        if bo in (OP_XOR, OP_AND, MAC_OR):
                            vec["skipped_pair"] += 1
                            continue
                    if buggy_shift_eq and r1 == OP_S1 and r2 == OP_S1 and bo in (MAC_EQ, MAC_NAND):
                        vec["skipped_pair"] += 1
                        continue
                    nc = c1 + c2 + op_w(bo, r1)
                    if mode == "height":
                        nc = max(c1, c2) + 1
                    if nc > h_lim:
                        continue
                    if bo == OP_XOR: nv = v1 ^ v2
                    elif bo == OP_AND: nv = v1 & v2
                    else: nv = exec_macro_swar(bo, v1, v2, lmask, lmask)
                    mid_attr = bo if bo >= 4 else None
                    na = (bo, a1, a2)
                    st = try_cand(nv, na, bo, nc, max(h1, h2) + 1, mid_attr)
                    if st == "WIN":
                        return True, na, vec, gen_by_m, ins_by_m
                    if st == "BUDGET":
                        return False, None, vec, gen_by_m, ins_by_m
    return False, None, vec, gen_by_m, ins_by_m

def verify_ast(ast, fn, seed_base, n_traces=64):
    errs = 0
    for k in range(n_traces):
        ev = make_env(seed_base + k * 997)
        tr = task_truth(fn, ev) & VALID_MASK
        pr = interp_ast(ast, ev) & VALID_MASK
        if pr != tr:
            errs += 1
    return errs

# Dev calibration for A3_dev (strictly on 2 dev streams — NEVER touches blind bank!)
def calibrate_a3_dev():
    cands = [
        {"name": "bal_mid",   "w": {MAC_D2: 6, MAC_L1X: 6, MAC_D3: 9,  MAC_EQ: 9,  MAC_NAND: 9,  MAC_OR: 12}},
        {"name": "agg_low",   "w": {MAC_D2: 5, MAC_L1X: 5, MAC_D3: 7,  MAC_EQ: 7,  MAC_NAND: 7,  MAC_OR: 10}},
        {"name": "temp_lean", "w": {MAC_D2: 5, MAC_L1X: 5, MAC_D3: 10, MAC_EQ: 9,  MAC_NAND: 255, MAC_OR: 12}},
        {"name": "cons_high", "w": {MAC_D2: 7, MAC_L1X: 7, MAC_D3: 11, MAC_EQ: 11, MAC_NAND: 11, MAC_OR: 16}},
    ]
    best = None
    for c in cands:
        slv = 0; evs = 0
        for ds in LOCK["dev_seeds"]:
            for ti, dt in enumerate(LOCK["dev_templates"]):
                ev, e012 = make_env3(ds, ti)
                tm = pack_truth3(dt["fn"], e012)
                ok, ast, v, _, _ = synth_search(ev, tm, c["w"], B_TOURN, mode="cost")
                if ok and verify_ast(ast, dt["fn"], ds + 50000 + ti * 100, 32) == 0:
                    slv += 1
                evs += v["candidate_eval"]
        score = (-slv, evs)
        if best is None or score < best[0]:
            best = (score, c)
    return best[1]

# Run ONE arm across ONE 24-task blind stream!
def run_arm_stream(arm, stream_idx, seed, dev_w):
    rng_a = random.Random(seed ^ (hash(arm) & 0xFFFF))
    # Initialize plastic state per arm (NO labels, NO future peek!)
    w_init_flat = {MAC_D2: 6, MAC_L1X: 6, MAC_D3: 8, MAC_EQ: 8, MAC_NAND: 8, MAC_OR: 12}
    w_w3_diag   = {MAC_D2: 3, MAC_L1X: 3, MAC_D3: 3, MAC_EQ: 3, MAC_NAND: 3, MAC_OR: 3}
    w = dict(dev_w) if arm in ("A3_dev", "A4", "A5", "A6", "A7", "A7_scalar_ctrl", "A7_shuffled_ctrl", "A8", "A8_7slot", "A9", "A9_reset") else dict(w_init_flat)
    evals_attr = {m: 0 for m in ALL_MACROS}
    wins_m     = {m: 0 for m in ALL_MACROS}
    # A7 contextual edge table (max 32 edges x 32 B = 1,024 B logical!)
    edge_sup = {}  # (parent_op, child_op) -> int
    edge_opp = {}
    # Shuffled map for A7_shuffled_ctrl
    edge_ops_list = [OP_ATOM, OP_S1, OP_XOR, OP_AND] + list(ALL_MACROS)
    shuf_map = list(edge_ops_list)
    rng_a.shuffle(shuf_map)
    shuf_d = dict(zip(edge_ops_list, shuf_map))

    # A8 2-slot & 7-slot gauges (and A9 7 isolated Echo histories!)
    def make_gauge_bank(n):
        base = [
            dict(dev_w),
            {MAC_D2: 5, MAC_L1X: 5, MAC_D3: 9, MAC_EQ: 9, MAC_NAND: OFF_W, MAC_OR: OFF_W},
            {MAC_D2: OFF_W, MAC_L1X: OFF_W, MAC_D3: OFF_W, MAC_EQ: 8, MAC_NAND: 8, MAC_OR: 10},
            {MAC_D2: 6, MAC_L1X: 5, MAC_D3: OFF_W, MAC_EQ: OFF_W, MAC_NAND: OFF_W, MAC_OR: OFF_W},
            {MAC_D2: OFF_W, MAC_L1X: OFF_W, MAC_D3: OFF_W, MAC_EQ: OFF_W, MAC_NAND: OFF_W, MAC_OR: OFF_W},
            {MAC_D2: 6, MAC_L1X: 6, MAC_D3: 8, MAC_EQ: 8, MAC_NAND: 8, MAC_OR: 12},
            {MAC_D2: 7, MAC_L1X: 7, MAC_D3: 10, MAC_EQ: 10, MAC_NAND: 10, MAC_OR: 14},
        ]
        return [{"w": dict(base[i]), "miss": 0, "wins": 0, "last_cost": 0, "e_attr": {m: 0 for m in ALL_MACROS}} for i in range(n)]

    a8_slots = make_gauge_bank(2 if arm == "A8" else 7)
    a8_cur = 0
    a9_echoes = make_gauge_bank(7)
    a9_cur = 0

    tot_vec = empty_vec()
    solved = 0; timeouts = 0; verify_fails = 0; unknowns = 0
    wake_events = 0; false_wakes = 0; unused_probes = 0; delayed_savings = 0
    mac_wins_total = 0
    mac_gen_tot = {m: 0 for m in ALL_MACROS}
    mac_ins_tot = {m: 0 for m in ALL_MACROS}
    mac_use_tot = {m: 0 for m in ALL_MACROS}
    per_task = []
    peak_bytes = 0

    def cur_edge_delta():
        if arm not in ("A7", "A7_shuffled_ctrl"):
            return None
        d = {}
        keys = set(edge_sup.keys()) | set(edge_opp.keys())
        # Cap at 32 edges!
        ranked = sorted(keys, key=lambda k: -(edge_sup.get(k, 0) + edge_opp.get(k, 0)))[:32]
        for k in ranked:
            sup = edge_sup.get(k, 0); opp = edge_opp.get(k, 0)
            dv = -2 if sup >= opp + 2 else (-1 if sup > opp else (1 if opp >= sup + 2 else 0))
            if arm == "A7_shuffled_ctrl":
                k_use = (shuf_d[k[0]], shuf_d[k[1]])
            else:
                k_use = k
            d[k_use] = dv
        return d

    def update_edges_from_ast(ast, ok):
        def walk(n):
            op = n[0]
            if op != OP_ATOM:
                for ch in n[1:]:
                    k = (op, ch[0])
                    if ok: edge_sup[k] = edge_sup.get(k, 0) + 1
                    else:  edge_opp[k] = edge_opp.get(k, 0) + 1
                    walk(ch)
        walk(ast)
        # Keep table <= 32 edges!
        while len(set(edge_sup) | set(edge_opp)) > 32:
            all_k = list(set(edge_sup) | set(edge_opp))
            drop = min(all_k, key=lambda k: edge_sup.get(k, 0) + edge_opp.get(k, 0))
            edge_sup.pop(drop, None); edge_opp.pop(drop, None)

    for task in LOCK["blind_schedule"]:
        slot = task["slot"]
        fn = task["fn"]
        perm = make_perm(seed, slot)
        env, e012 = make_env3(seed, slot, perm)
        tmask = pack_truth3(fn, e012)
        env1 = e012[0]
        tmask1 = task_truth(fn, env1) & VALID_MASK
        tvec = empty_vec()
        ok = False; ast = None; g_m = {}; i_m = {}

        if arm == "A0":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, {m: 4 for m in ALL_MACROS}, B_TOURN, mode="height", rank_comm=False, pull_delay_up=False, full32_dedup=True)
            peak_bytes = max(peak_bytes, 64)
        elif arm == "A1":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, {m: 4 for m in ALL_MACROS}, B_TOURN, mode="height", rank_comm=True, pull_delay_up=False, full32_dedup=True)
            peak_bytes = max(peak_bytes, 64)
        elif arm == "A2":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, {m: 4 for m in ALL_MACROS}, B_TOURN, mode="height", rank_comm=True, pull_delay_up=True, full32_dedup=True)
            peak_bytes = max(peak_bytes, 64)
        elif arm == "A2_bridge":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, {m: 4 for m in ALL_MACROS}, B_TOURN, mode="cost", rank_comm=True, pull_delay_up=True, full32_dedup=True)
            peak_bytes = max(peak_bytes, 64)
        elif arm in ("A3_flat", "A3_dev"):
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, w, B_TOURN, mode="cost", rank_comm=True, pull_delay_up=True, full32_dedup=True)
            peak_bytes = max(peak_bytes, 96)
        elif arm == "DIAG_w3_zombie":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, w_w3_diag, B_TOURN, mode="cost", rank_comm=True, pull_delay_up=True, full32_dedup=True)
            peak_bytes = max(peak_bytes, 96)
        elif arm == "DIAG_defective_masked_shift":
            ok, ast, tvec, g_m, i_m = synth_search(env1, tmask1, w_init_flat, B_TOURN, mode="height", rank_comm=False, pull_delay_up=False, full32_dedup=False, buggy_shift_eq=True, swar3=False)
            peak_bytes = max(peak_bytes, 64)
        elif arm == "A4":
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, w, B_TOURN, mode="cost")
            tvec["update"] += 1
            if ok:
                used = ast_ops_used(ast)
                for m in ALL_MACROS:
                    if m in used and w[m] != OFF_W:
                        w[m] = max(W_CORE, w[m] - 1); wins_m[m] += 1
                    elif w[m] != OFF_W:
                        nw = w[m] + 1
                        w[m] = OFF_W if nw >= MAC_CEXP[m] else nw
            peak_bytes = max(peak_bytes, 128)
        elif arm in ("A5", "A6", "A7", "A7_scalar_ctrl", "A7_shuffled_ctrl"):
            ed = cur_edge_delta() if arm in ("A7", "A7_shuffled_ctrl") else None
            rk = (ed is not None)
            # Reserve small audit slice only on scheduled audit tasks (every 6th task, incl. cheap successes!) or hard/fail
            main_cap = B_TOURN - 2500 if (slot % 6 == 5) else B_TOURN
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, w, main_cap, mode="cost", edge_delta=ed, root_keyed=rk)
            for m in ALL_MACROS:
                evals_attr[m] += g_m.get(m, 0)
            used = ast_ops_used(ast) if ok else set()
            if ok:
                for m in ALL_MACROS:
                    if m in used:
                        wins_m[m] += 1; evals_attr[m] = 0
                        if w[m] != OFF_W: w[m] = max(W_CORE, w[m] - 1)
                    elif w[m] != OFF_W and evals_attr[m] >= 1200:
                        nw = w[m] + 1
                        w[m] = OFF_W if nw >= MAC_CEXP[m] else nw
                        evals_attr[m] = 0
                # Zero-cost AST subtree wakeup check for dormant macros (bills match_scan!)
                for m in ALL_MACROS:
                    if w[m] == OFF_W:
                        tvec["match_scan"] += 1
                        if ast_has_subtree_for_macro(ast, m):
                            w[m] = MAC_CEXP[m] - 2
                            wake_events += 1
                            tvec["update"] += 1
                if arm in ("A7", "A7_shuffled_ctrl"):
                    update_edges_from_ast(ast, True)
                    tvec["update"] += 2
            else:
                # Failure: demote parasites, or run bounded wakeup trial if budget remains!
                for m in ALL_MACROS:
                    if w[m] != OFF_W and evals_attr[m] >= 800:
                        w[m] = OFF_W; evals_attr[m] = 0; tvec["update"] += 1
            # Scheduled Inward Sentinel / Reverse Jester paired trial inside remaining B_TOURN budget!
            rem = B_TOURN - tvec["candidate_eval"]
            if slot % 6 == 5 or (not ok and rem >= 1500):
                if rem < 800:
                    unknowns += 1
                else:
                    dorm = [m for m in ALL_MACROS if w[m] == OFF_W]
                    if dorm:
                        cand_m = dorm[slot % len(dorm)]
                        w_try = dict(w); w_try[cand_m] = MAC_CEXP[cand_m] - 2
                        ok_c, ast_c, tv_c, _, _ = synth_search(env, tmask, w_try, min(rem // (2 if arm == "A6" else 1), 2500), mode="cost", edge_delta=ed, root_keyed=rk)
                        add_vec(tvec, tv_c)
                        if ok_c and (not ok or tv_c["candidate_eval"] < tvec["candidate_eval"] - tv_c["candidate_eval"]):
                            w[cand_m] = MAC_CEXP[cand_m] - 2
                            wake_events += 1
                            delayed_savings += 1
                            if not ok:
                                ok, ast = True, ast_c
                        elif ok_c:
                            unused_probes += 1
                        else:
                            false_wakes += 1
                        # A6: Paired Reverse Jester remove trial on an active macro from identical pre-task state!
                        if arm == "A6":
                            rem2 = B_TOURN - tvec["candidate_eval"]
                            act = [m for m in ALL_MACROS if w[m] != OFF_W]
                            if act and rem2 >= 400:
                                drop_m = act[slot % len(act)]
                                w_drop = dict(w); w_drop[drop_m] = OFF_W
                                ok_d, ast_d, tv_d, _, _ = synth_search(env, tmask, w_drop, min(rem2, 1200), mode="cost")
                                add_vec(tvec, tv_d)
                                if ok_d and not ok:
                                    w[drop_m] = OFF_W
                                    ok, ast = True, ast_d
                                tvec["update"] += 1
            peak_bytes = max(peak_bytes, 1024 if arm in ("A7", "A7_scalar_ctrl", "A7_shuffled_ctrl") else 256)
        elif arm in ("A8", "A8_7slot"):
            g = a8_slots[a8_cur]
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, g["w"], B_TOURN, mode="cost")
            tvec["lookup"] += len(a8_slots)
            if ok:
                g["wins"] += 1; g["miss"] = 0; g["last_cost"] = tvec["candidate_eval"]
                used = ast_ops_used(ast)
                for m in ALL_MACROS:
                    if m in used and g["w"][m] != OFF_W: g["w"][m] = max(W_CORE, g["w"][m] - 1)
                    if g["w"][m] == OFF_W and ast_has_subtree_for_macro(ast, m):
                        g["w"][m] = MAC_CEXP[m] - 2; tvec["match_scan"] += 1
                tvec["update"] += 1
            else:
                g["miss"] += 1
                if g["miss"] >= 1:
                    a8_cur = (a8_cur + 1) % len(a8_slots)
                    tvec["update"] += 1
            peak_bytes = max(peak_bytes, 16 * len(a8_slots) + 64)
        elif arm in ("A9", "A9_reset"):
            if arm == "A9_reset":
                a9_echoes = make_gauge_bank(7)
            # Focused schedule over shared B_TOURN=15,000 (billing sync_birth=4 per Echo switch!)
            primary = a9_echoes[a9_cur]
            ok, ast, tvec, g_m, i_m = synth_search(env, tmask, primary["w"], 10000, mode="cost")
            tvec["sync_birth"] += 1
            if not ok:
                # Consult up to 2 alternate persistent Echoes inside the remaining 5,000 budget!
                for off in (1, 2):
                    rem = B_TOURN - tvec["candidate_eval"]
                    if rem < 1500: break
                    idx_e = (a9_cur + off) % 7
                    ec = a9_echoes[idx_e]
                    ok_e, ast_e, tv_e, g_e, i_e = synth_search(env, tmask, ec["w"], min(rem, 2500), mode="cost")
                    add_vec(tvec, tv_e)
                    tvec["sync_birth"] += 1
                    if ok_e:
                        ok, ast = True, ast_e
                        a9_cur = idx_e
                        ec["wins"] += 1
                        break
            if ok:
                used = ast_ops_used(ast)
                ec = a9_echoes[a9_cur]
                for m in ALL_MACROS:
                    if m in used and ec["w"][m] != OFF_W: ec["w"][m] = max(W_CORE, ec["w"][m] - 1)
                    if ec["w"][m] == OFF_W and ast_has_subtree_for_macro(ast, m):
                        ec["w"][m] = MAC_CEXP[m] - 2; tvec["match_scan"] += 1
                tvec["update"] += 1
            else:
                a9_cur = (a9_cur + 1) % 7
            peak_bytes = max(peak_bytes, 16 * 7 + 128)

        # Verify winning AST independently on 64 fresh traces (NEVER counts toward search budget, billed to verify!)
        v_errs = 0
        if ok:
            tvec["verify"] += 64
            v_errs = verify_ast(ast, fn, seed + 900000 + slot * 1000, 64)
            if v_errs == 0:
                solved += 1
                u_ops_win = ast_ops_used(ast)
                for m in ALL_MACROS:
                    if m in u_ops_win: mac_use_tot[m] += 1
                if any(op >= 4 for op in u_ops_win):
                    mac_wins_total += 1
            else:
                verify_fails += 1
                print(f"  [VF CEX] arm={arm} stream={stream_idx} slot={slot} fn={fn} evals={tvec['candidate_eval']} ast={ast}")
        else:
            timeouts += 1
        for m in ALL_MACROS:
            mac_gen_tot[m] += g_m.get(m, 0)
            mac_ins_tot[m] += i_m.get(m, 0)

        add_vec(tot_vec, tvec)
        per_task.append({
            "slot": slot, "regime": task["regime"], "family": task["family"],
            "ok": ok and v_errs == 0, "v_errs": v_errs, "evals": tvec["candidate_eval"],
            "cost_v1": tariff_cost(tvec, LOCK["tariffs"]["TARIFF_V1_COMMON"]) + (0 if (ok and v_errs == 0) else 15000),
        })

    return {
        "arm": arm, "stream": stream_idx, "solved": solved, "timeouts": timeouts,
        "verify_fails": verify_fails, "unknowns": unknowns, "mac_wins": mac_wins_total,
        "wake_events": wake_events, "false_wakes": false_wakes,
        "unused_probes": unused_probes, "delayed_savings": delayed_savings,
        "peak_logical_bytes": peak_bytes,
        "mac_gen": mac_gen_tot, "mac_ins": mac_ins_tot, "mac_use": mac_use_tot,
        "vec": tot_vec,
        "cost_v1": tariff_cost(tot_vec, LOCK["tariffs"]["TARIFF_V1_COMMON"]) + timeouts * 15000,
        "cost_v2": tariff_cost(tot_vec, LOCK["tariffs"]["TARIFF_V2_HIGH_MACRO_SCAN"]) + timeouts * 15000,
        "cost_v3": tariff_cost(tot_vec, LOCK["tariffs"]["TARIFF_V3_SKIP_CHARGED"]) + timeouts * 15000,
        "per_task": per_task,
    }

def paired_bootstrap_ci_int(diffs, n_resamp=10000, seed=42):
    """Exact integer-scaled 95% percentile bootstrap CI over independent streams (zero float bias!)."""
    n = len(diffs)
    rng = random.Random(seed)
    means_x100 = []
    for _ in range(n_resamp):
        s = sum(diffs[rng.randrange(n)] for _ in range(n))
        means_x100.append((s * 100) // n)
    means_x100.sort()
    lo = means_x100[int(0.025 * n_resamp)]
    hi = means_x100[int(0.975 * n_resamp)]
    mean_x100 = (sum(diffs) * 100) // n
    return {"mean_x100": mean_x100, "ci95_lo_x100": lo, "ci95_hi_x100": hi, "excl_zero": (lo > 0 or hi < 0)}

def main():
    dev_pick = calibrate_a3_dev()
    print(f"DEV CALIBRATION PICKED: {dev_pick['name']} {dev_pick['w']}")
    arms_accept = [
        "A0", "A1", "A2", "A2_bridge", "A3_flat", "A3_dev", "A4", "A5", "A6",
        "A7", "A7_scalar_ctrl", "A7_shuffled_ctrl", "A8", "A8_7slot", "A9", "A9_reset",
    ]
    arms_diag = ["DIAG_w3_zombie", "DIAG_defective_masked_shift"]

    all_runs = {}
    summary = []
    ledger_lines = []
    for arm in arms_accept + arms_diag:
        runs = []
        for si, sd in enumerate(LOCK["blind_seeds"]):
            r = run_arm_stream(arm, si, sd, dev_pick["w"])
            runs.append(r)
            for pt in r["per_task"]:
                ledger_lines.append(json.dumps({"arm": arm, "stream": si, **pt}))
        all_runs[arm] = runs
        tot_slv = sum(r["solved"] for r in runs)
        tot_vf  = sum(r["verify_fails"] for r in runs)
        tot_to  = sum(r["timeouts"] for r in runs)
        tot_mw  = sum(r["mac_wins"] for r in runs)
        c1 = sum(r["cost_v1"] for r in runs)
        c2 = sum(r["cost_v2"] for r in runs)
        c3 = sum(r["cost_v3"] for r in runs)
        ev = sum(r["vec"]["candidate_eval"] for r in runs)
        pk = max(r["peak_logical_bytes"] for r in runs)
        # Per-regime solved count
        reg_slv = {}
        reg_cost = {}
        for r in runs:
            for pt in r["per_task"]:
                rg = pt["regime"]
                reg_slv[rg] = reg_slv.get(rg, 0) + (1 if pt["ok"] else 0)
                reg_cost[rg] = reg_cost.get(rg, 0) + pt["cost_v1"]
        worst_reg = min(reg_slv.items(), key=lambda kv: (kv[1], -reg_cost[kv[0]]))[0]
        row = {
            "arm": arm, "lane": "diagnostic" if arm in arms_diag else "acceptance",
            "solved_of_192": tot_slv, "timeouts": tot_to, "verify_fails": tot_vf,
            "mac_wins": tot_mw, "total_cand_evals": ev,
            "cost_v1": c1, "cost_v2": c2, "cost_v3": c3,
            "peak_logical_bytes": pk,
            "unknowns": sum(r["unknowns"] for r in runs),
            "wake_events": sum(r["wake_events"] for r in runs),
            "false_wakes": sum(r["false_wakes"] for r in runs),
            "unused_probes": sum(r["unused_probes"] for r in runs),
            "delayed_savings": sum(r["delayed_savings"] for r in runs),
            "mac_gen": {MAC_NAME[m]: sum(r["mac_gen"][m] for r in runs) for m in ALL_MACROS},
            "mac_first_inserted": {MAC_NAME[m]: sum(r["mac_ins"][m] for r in runs) for m in ALL_MACROS},
            "mac_used_wins": {MAC_NAME[m]: sum(r["mac_use"][m] for r in runs) for m in ALL_MACROS},
            "work_vec": {k: sum(r["vec"][k] for r in runs) for k in empty_vec()},
            "worst_regime": worst_reg, "regime_solved": reg_slv, "regime_cost_v1": reg_cost,
        }
        summary.append(row)
        print(f"{arm:28s} | {tot_slv:3d}/192 | vf={tot_vf} | mw={tot_mw:3d} | evals={ev:9,d} | c_v1={c1:10,d} | c_v2={c2:10,d} | c_v3={c3:10,d}")

    # Paired differences & 10,000-resample bootstrap CIs (positive diff = challenger SAVES cost over baseline!)
    def pair_cmp(base_arm, chal_arm):
        d_cost = [all_runs[base_arm][i]["cost_v1"] - all_runs[chal_arm][i]["cost_v1"] for i in range(8)]
        d_slv  = [all_runs[chal_arm][i]["solved"] - all_runs[base_arm][i]["solved"] for i in range(8)]
        return {
            "base": base_arm, "challenger": chal_arm,
            "delta_solved_total": sum(d_slv),
            "cost_saved_ci": paired_bootstrap_ci_int(d_cost),
        }

    pairs = [
        pair_cmp("A4", "A5"),
        pair_cmp("A5", "A6"),
        pair_cmp("A5", "A7"),
        pair_cmp("A7_scalar_ctrl", "A7"),
        pair_cmp("A7_shuffled_ctrl", "A7"),
        pair_cmp("A8", "A9"),
        pair_cmp("A8_7slot", "A9"),
        pair_cmp("A9_reset", "A9"),
        pair_cmp("A0", "A1"),
        pair_cmp("A1", "A2"),
        pair_cmp("A2_bridge", "A3_dev"),
    ]
    out_p = BASE / "AF2-PY-TOURNAMENT.json"
    out_p.write_text(json.dumps({"dev_pick": dev_pick, "summary": summary, "paired_comparisons": pairs}, indent=2) + "\n", encoding="utf-8")
    (BASE / "AF2-PY-TASK-LEDGER.jsonl").write_text("\n".join(ledger_lines) + "\n", encoding="utf-8")
    print("PAIRED COMPARISONS (positive cost_saved_ci = challenger saves cost over base):")
    for p in pairs:
        ci = p["cost_saved_ci"]
        print(f"  {p['challenger']:16s} vs {p['base']:16s}: d_slv={p['delta_solved_total']:+3d} | saved_mean={ci['mean_x100']/100:+9.1f} [{ci['ci95_lo_x100']/100:+9.1f}, {ci['ci95_hi_x100']/100:+9.1f}] excl0={ci['excl_zero']}")
    # Soundness check across ALL acceptance arms!
    bad_acc = [r["arm"] for r in summary if r["lane"] == "acceptance" and r["verify_fails"] > 0]
    assert not bad_acc, f"UNSOUND ACCEPTANCE ARMS: {bad_acc}"
    print(f"TOURNAMENT COMPLETE! sha256={hashlib.sha256(out_p.read_bytes()).hexdigest()}")

if __name__ == "__main__":
    main()
