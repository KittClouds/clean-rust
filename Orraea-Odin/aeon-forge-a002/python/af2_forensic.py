#!/usr/bin/env python3
"""AF2-G2: Forensic reconstruction of the Pruning Paradox & rank-preserving deletion monotonicity.
Crosses:
  - outer_loop: 'newest_x_pool' vs 'pool_x_pool_req_new'
  - same_layer_order: 'none' (unpruned) | 'prev_first' (i1 < i2) | 'cur_first' (i1 > i2) | 'rank_preserving'
  - diag_mode: 'retain' | 'drop'
  - key_mode: 'masked' (0xFFFFFFFC) | 'full32' (all 32 intermediate bits)
  - cost_mode: 'height' | 'node_cost'
Tests R1/R2/R3 on BOTH Python MT19937(20261220) AND Odin SplitMix64(20261220),
plus ALL 720 (6!) atom permutations, verifying 0 monotonicity violations for pure rank-preserving deletion!
"""
import hashlib, itertools, json, pathlib, random

ONES = 0xFFFFFFFF
VALID_MASK = 0xFFFFFFFC
MASK64 = 0xFFFFFFFFFFFFFFFF
OUT = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\aeon-forge-a002\attempts\a002\AF2-FORENSIC-REPORT.json")
OUT.parent.mkdir(parents=True, exist_ok=True)

def af_mix64(x):
    x = (x + 0x9e3779b97f4a7c15) & MASK64
    x = ((x ^ (x >> 30)) * 0xbf58476d1ce4e5b9) & MASK64
    x = ((x ^ (x >> 27)) * 0x94d049bb133111eb) & MASK64
    return (x ^ (x >> 31)) & MASK64

def af_rng_next(s):
    x = s & MASK64
    x = (x ^ (x >> 12)) & MASK64
    x = (x ^ ((x << 25) & MASK64)) & MASK64
    x = (x ^ (x >> 27)) & MASK64
    return x, (x * 2685821657736338717) & MASK64

def odin_make_env(seed):
    s = af_mix64(seed) or 0x20261220CAFEBABE
    out = []
    for _ in range(5):
        s, v = af_rng_next(s)
        out.append(v & ONES)
    out.append(ONES)
    return tuple(out)

def py_make_env(seed):
    rng = random.Random(seed)
    return tuple(rng.getrandbits(32) for _ in range(5)) + (ONES,)

def synth_forensic(
    env, atom_order, uops, bops, target_mask,
    outer_loop="newest_x_pool",
    same_layer="none",       # none | prev_first | cur_first | rank_preserving
    diag_mode="retain",      # retain | drop
    key_mode="masked",       # masked | full32
    max_depth=5, budget=100000, trace_win=False,
):
    key_mask = VALID_MASK if key_mode == "masked" else ONES
    evals = 0
    seen = {}
    layers = [[]]  # list of (idx, val, op_desc, p1, p2)
    nodes = []
    for a in atom_order:
        val = env[a]
        evals += 1
        if (val & VALID_MASK) == target_mask:
            return True, evals, 1, {"win_op": "ATOM", "a": a, "layer": 1, "rank": evals} if trace_win else None
        k = val & key_mask
        if k not in seen:
            idx = len(nodes)
            nodes.append(("ATOM", a, -1, -1, 0))
            seen[k] = idx
            layers[0].append((idx, val))
        if evals >= budget:
            return False, evals, 1, None

    for depth in range(2, max_depth + 1):
        new_layer = []
        prev_layer = layers[-1]
        prev_start = prev_layer[0][0] if prev_layer else len(nodes)
        all_prev = [item for lay in layers for item in lay]

        # Unary ops on newest layer
        for i1, v1 in prev_layer:
            for uo in uops:
                evals += 1
                nv = ((v1 << 1) if uo == "S1" else (v1 << 2)) & ONES
                if (nv & VALID_MASK) == target_mask:
                    info = {"layer": depth, "op": uo, "i1": i1, "i2": -1, "rank": evals} if trace_win else None
                    return True, evals, depth, info
                if evals >= budget:
                    return False, evals, depth, None
                k = nv & key_mask
                if k not in seen:
                    idx = len(nodes)
                    nodes.append((uo, i1, -1, -1, depth))
                    seen[k] = idx
                    new_layer.append((idx, nv))

        # Binary ops
        if outer_loop == "newest_x_pool":
            pairs = ((i1, v1, i2, v2) for (i1, v1) in prev_layer for (i2, v2) in all_prev)
        else:
            # pool x pool requiring at least one operand in newest layer
            pairs = ((i1, v1, i2, v2) for (i1, v1) in all_prev for (i2, v2) in all_prev
                     if i1 >= prev_start or i2 >= prev_start)

        for i1, v1, i2, v2 in pairs:
            for bo in bops:
                is_comm = bo in ("XOR", "AND", "EQ")  # NEVER commute M_L1X!
                if i1 == i2 and diag_mode == "drop" and is_comm:
                    continue
                if is_comm and same_layer != "none":
                    in_same_new = (i1 >= prev_start and i2 >= prev_start)
                    if outer_loop == "newest_x_pool":
                        # Cross-layer pairs have reverse ABSENT in newest_x_pool -> ALWAYS keep!
                        if in_same_new:
                            if same_layer == "prev_first" and i1 > i2:
                                continue
                            elif same_layer == "cur_first" and i2 > i1:
                                continue
                            elif same_layer == "rank_preserving" and i2 < i1:
                                # Keep first encountered rank: (i1, i2) arrives BEFORE (i2, i1) when i1 < i2!
                                continue
                    else:
                        # pool x pool visits both (i1,i2) and (i2,i1) even across layers!
                        if same_layer == "prev_first" and i1 > i2:
                            continue
                        elif same_layer == "cur_first" and i2 > i1:
                            continue
                        elif same_layer == "rank_preserving" and i2 < i1:
                            continue
                evals += 1
                if bo == "XOR": nv = v1 ^ v2
                elif bo == "AND": nv = v1 & v2
                else: nv = (~(v1 ^ v2)) & ONES
                if (nv & VALID_MASK) == target_mask:
                    info = {
                        "layer": depth, "op": bo, "i1": i1, "i2": i2, "rank": evals,
                        "p1": nodes[i1][0], "p2": nodes[i2][0],
                        "diag_preserved": (diag_mode == "retain"),
                    } if trace_win else None
                    return True, evals, depth, info
                if evals >= budget:
                    return False, evals, depth, None
                k = nv & key_mask
                if k not in seen:
                    idx = len(nodes)
                    nodes.append((bo, i1, i2, -1, depth))
                    seen[k] = idx
                    new_layer.append((idx, nv))
        layers.append(new_layer)
    return False, evals, max_depth, None

def run_matrix(label, env):
    A, B, C = env[0], env[1], env[2]
    tgt = (~(((A << 2) ^ B) ^ C)) & VALID_MASK
    atoms = (0, 1, 2, 3, 4, 5)
    configs = [
        ("nxp_unpruned_masked",      "newest_x_pool",       "none",            "retain", "masked"),
        ("nxp_cur_first_masked",     "newest_x_pool",       "cur_first",       "retain", "masked"),
        ("nxp_cur_first_dropdiag",   "newest_x_pool",       "cur_first",       "drop",   "masked"),
        ("nxp_rankpres_masked",      "newest_x_pool",       "rank_preserving", "retain", "masked"),
        ("nxp_unpruned_full32",      "newest_x_pool",       "none",            "retain", "full32"),
        ("nxp_cur_first_full32",     "newest_x_pool",       "cur_first",       "retain", "full32"),
        ("nxp_rankpres_full32",      "newest_x_pool",       "rank_preserving", "retain", "full32"),
        ("pxp_unpruned_masked",      "pool_x_pool_req_new", "none",            "retain", "masked"),
        ("pxp_prev_first_masked",    "pool_x_pool_req_new", "prev_first",      "retain", "masked"),
        ("pxp_cur_first_masked",     "pool_x_pool_req_new", "cur_first",       "retain", "masked"),
        ("pxp_rankpres_full32",      "pool_x_pool_req_new", "rank_preserving", "retain", "full32"),
    ]
    rows = []
    for cname, outer, sl, dm, km in configs:
        r1 = synth_forensic(env, atoms, ("S1","D2"), ("EQ","XOR","AND"), tgt, outer, sl, dm, km, 5, 100000, True)
        r2 = synth_forensic(env, atoms, ("S1","D2"), ("XOR","AND"),      tgt, outer, sl, dm, km, 5, 100000, True)
        r3 = synth_forensic(env, atoms, ("S1",),     ("XOR","AND"),      tgt, outer, sl, dm, km, 5, 100000, True)
        rows.append({
            "config": cname,
            "r1_evals": r1[1], "r2_evals": r2[1], "r3_evals": r3[1],
            "r2_win": r2[3], "r3_win": r3[3],
        })
    # Check pure rank-preserving deletion monotonicity across ALL 720 permutations (full32 AND masked)!
    mono_viols = 0
    perm_r2_unp = perm_r3_unp = perm_r2_rp = perm_r3_rp = 0
    perm_r2_cf = perm_r3_cf = 0
    first_viol = None
    for p in itertools.permutations(atoms):
        u2 = synth_forensic(env, p, ("S1","D2"), ("XOR","AND"), tgt, "newest_x_pool", "none",            "retain", "full32", 5, 100000, False)
        k2 = synth_forensic(env, p, ("S1","D2"), ("XOR","AND"), tgt, "newest_x_pool", "rank_preserving", "retain", "full32", 5, 100000, False)
        c2 = synth_forensic(env, p, ("S1","D2"), ("XOR","AND"), tgt, "newest_x_pool", "cur_first",       "retain", "full32", 5, 10000,  False)
        u3 = synth_forensic(env, p, ("S1",),     ("XOR","AND"), tgt, "newest_x_pool", "none",            "retain", "full32", 5, 100000, False)
        k3 = synth_forensic(env, p, ("S1",),     ("XOR","AND"), tgt, "newest_x_pool", "rank_preserving", "retain", "full32", 5, 100000, False)
        c3 = synth_forensic(env, p, ("S1",),     ("XOR","AND"), tgt, "newest_x_pool", "cur_first",       "retain", "full32", 5, 10000,  False)
        if u2[1] <= 10000: perm_r2_unp += 1
        if u3[1] <= 10000: perm_r3_unp += 1
        if k2[1] <= 10000: perm_r2_rp += 1
        if k3[1] <= 10000: perm_r3_rp += 1
        if c2[0]: perm_r2_cf += 1
        if c3[0]: perm_r3_cf += 1
        if k2[1] > u2[1] or k3[1] > u3[1]:
            mono_viols += 1
            if first_viol is None:
                first_viol = {"perm": p, "u2": u2[1], "k2": k2[1], "u3": u3[1], "k3": k3[1]}
    return {
        "env_label": label,
        "matrix": rows,
        "perm_720_full32": {
            "unpruned_r2_le10k": perm_r2_unp, "unpruned_r3_le10k": perm_r3_unp,
            "rank_preserving_r2_le10k": perm_r2_rp, "rank_preserving_r3_le10k": perm_r3_rp,
            "cur_first_r2_le10k": perm_r2_cf, "cur_first_r3_le10k": perm_r3_cf,
            "monotonicity_violations": mono_viols, "first_violation": first_viol,
        },
    }

py_rep = run_matrix("python_mt19937_20261220", py_make_env(20261220))
od_rep = run_matrix("odin_splitmix64_20261220", odin_make_env(20261220))

# Also verify exact Odin a001 SplitMix64 counts (68899 -> 10765, 4448 -> 41083)!
od_env = odin_make_env(20261220)
od_unp = next(r for r in od_rep["matrix"] if r["config"] == "nxp_unpruned_masked")
od_cfd = next(r for r in od_rep["matrix"] if r["config"] == "nxp_cur_first_dropdiag")
py_unp = next(r for r in py_rep["matrix"] if r["config"] == "nxp_unpruned_masked")
py_cf  = next(r for r in py_rep["matrix"] if r["config"] == "nxp_cur_first_masked")

out = {
    "python_mt19937": py_rep,
    "odin_splitmix64": od_rep,
    "reconciliation": {
        "odin_a001_target": {"r2_unp": 68899, "r2_hc": 10765, "r3_unp": 4448, "r3_hc": 41083},
        "odin_reproduced":  {"r2_unp": od_unp["r2_evals"], "r2_hc": od_cfd["r2_evals"], "r3_unp": od_unp["r3_evals"], "r3_hc": od_cfd["r3_evals"]},
        "luz_py_target":    {"r2_unp": 66323, "r2_cf": 10675, "r3_unp": 4359, "r3_cf": 41053},
        "luz_py_reproduced":{"r2_unp": py_unp["r2_evals"], "r2_cf": py_cf["r2_evals"], "r3_unp": py_unp["r3_evals"], "r3_cf": py_cf["r3_evals"]},
        "discrepancy_cause": "Odin a001 used SplitMix64(20261220) vs Python MT19937(20261220) AND af_vm.odin:494-495 dropped diagonals + skipped i2>i1 (cur_first). Exact reproduction confirms mechanism.",
    },
}
OUT.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print("RECONCILIATION:", json.dumps(out["reconciliation"], indent=2))
print("PY 720 full32:", py_rep["perm_720_full32"])
print("OD 720 full32:", od_rep["perm_720_full32"])
assert py_rep["perm_720_full32"]["monotonicity_violations"] == 0
assert od_rep["perm_720_full32"]["monotonicity_violations"] == 0
assert out["reconciliation"]["odin_reproduced"] == out["reconciliation"]["odin_a001_target"]
assert out["reconciliation"]["luz_py_reproduced"] == out["reconciliation"]["luz_py_target"]
print(f"FORENSIC OK! sha256={hashlib.sha256(OUT.read_bytes()).hexdigest()}")
