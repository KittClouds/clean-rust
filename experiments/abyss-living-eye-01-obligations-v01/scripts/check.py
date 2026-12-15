"""Independent checker (Python, exact integer arithmetic). Run: python -I -B check.py <data dir> <out json>.

It shares no code with the Rust crates: it reads the admitted bundle, rebuilds the six LE05 worlds itself,
computes every dot product as an exact integer (binary32 products scaled by 2^298), and checks the Rust dumps.
It was written by reading the Rust source, so it is an independent implementation, not an independent author.
"""
import json, math, struct, sys
from collections import deque
from pathlib import Path

DATA = Path(sys.argv[1])
B = Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01")
ORIG = Path(__file__).resolve().parents[2] / "abyss-living-eye-01-v01"
J = lambda p: json.loads(Path(p).read_text(encoding="utf-8"))
LINES = lambda p: [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines() if x.strip()]
S = 298
f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]
fromb = lambda b: struct.unpack("<d", struct.pack("<Q", b))[0]
ints = lambda v: [int(math.ldexp(x, 149)) for x in v]

passport = J(B / "vectors/generation_passport.json")
N, D = passport["rows"], passport["dimension"]
flat = struct.unpack(f"<{N*D}f", (B / "vectors/vectors_f32.bin").read_bytes())
VEC = [list(flat[r * D:(r + 1) * D]) for r in range(N)]
qraw = (B / "vectors/w1_query_vectors_f32.bin").read_bytes()
QS = [list(struct.unpack(f"<{D}f", qraw[i * D * 4:(i + 1) * D * 4])) for i in range(len(qraw) // (D * 4))]
man = LINES(B / "vectors/vectors_manifest.jsonl")
ID = [None] * N
DOMAIN = [None] * N
for m in man:
    ID[m["row_index"]] = f"{m['domain_id']}::{m['local_id']}"
    DOMAIN[m["row_index"]] = m["domain_id"]
IDX = {v: i for i, v in enumerate(ID)}
AUTH = [DOMAIN[i] in ("notebook", "library") for i in range(N)]
EDGES = []
for r in LINES(B / "relationships.jsonl"):
    u, v = IDX.get(r["from"]["resource_id"]), IDX.get(r["to"]["resource_id"])
    if u is not None and v is not None:
        EDGES.append((u, v))
tasks = J(B / "tasks_w1.json")
ROOT = next(IDX[t["seed_resource_id"]] for t in tasks["relationship_filtered"] if t["seed_resource_id"] in IDX)


def reach(edges, root):
    adj = [[] for _ in range(N)]
    for u, v in edges:
        if AUTH[u] and AUTH[v]:
            adj[u].append(v)
    seen = [False] * N
    seen[root] = True
    d = deque([root])
    while d:
        for v in adj[d.popleft()]:
            if not seen[v]:
                seen[v] = True
                d.append(v)
    return seen


UNDER = next((r for r in range(N) if 2 <= sum(reach(EDGES, r)) <= 4), ROOT)


def worlds():
    edges, vec, q = list(EDGES), [list(v) for v in VEC], list(QS[0])
    task = dict(root=ROOT, k=5, scores=False, wit=False)
    out, edit = [], None
    for step in range(6):
        if step == 1:
            for j in range(8):
                q[j] = f32(q[j] + f32(1e-4))
        if step == 2:
            q = list(QS[0])
        if step == 3:
            rc = reach(edges, task["root"])
            u = next(i for i in range(N) if not rc[i])
            r = max(i for i in range(N) if rc[i])
            d_u = [0.0] * D
            d_u[0] = f32(0.05)
            d_r = [f32(f32(0.02) * q[j]) if j < 16 else 0.0 for j in range(D)]
            edit = []
            for row, delta in ((u, d_u), (r, d_r)):
                old = vec[row]
                vec[row] = [f32(old[j] + delta[j]) for j in range(D)]
                realised = sum(abs(a - b) for a, b in zip(ints(vec[row]), ints(old)))  # exact, scale 2^149
                allow = 0.0
                for x in delta:
                    allow = math.nextafter(allow + abs(x), math.inf)
                edit.append(dict(row=row, allowance=allow, realised=realised / (1 << 149),
                                 allowance_covers=int(math.ldexp(allow, 149)) >= realised))
        if step == 4:
            pos = next(i for i, (u, _) in enumerate(edges) if u == task["root"])
            edges = edges[:pos] + edges[pos + 1:]
        if step == 5:
            task = dict(root=UNDER, k=6, scores=True, wit=True)
        out.append(dict(edges=list(edges), vec=[v for v in vec], q=list(q), task=dict(task)))
    return out, edit


W, EDIT = worlds()
cache = {}


def dots(qv, vec):
    qi = ints(qv)
    key_q = tuple(qi)
    out = []
    for r in range(N):
        key = (key_q, id(vec[r]))
        if key not in cache:
            cache[key] = sum(a * b for a, b in zip(qi, ints(vec[r])))
        out.append(cache[key])
    return out


def inside(exact, lo, hi):  # exact/2^298 in [lo, hi]
    ln, ld = lo.as_integer_ratio()
    hn, hd = hi.as_integer_ratio()
    return ln << S <= exact * ld and exact * hd <= hn << S


as_float = lambda e: e / (1 << S)  # int/int true division is correctly rounded
EXACT = [dots(w["q"], w["vec"]) for w in W]
ORACLE = []
for w, ex in zip(W, EXACT):
    rc = reach(w["edges"], w["task"]["root"])
    el = sorted((i for i in range(N) if rc[i]), key=lambda i: (-ex[i], ID[i]))
    ORACLE.append(dict(ids=[ID[i] for i in el[:w["task"]["k"]]], under=len(el) < w["task"]["k"], eligible=len(el),
                       kth_gap=as_float(ex[el[w["task"]["k"] - 1]] - ex[el[w["task"]["k"]]]) if len(el) > w["task"]["k"] else None))

res = {"oracle": ORACLE, "step3_edit_allowance": EDIT}
shipped_le05 = J(ORIG / "results/LE05-INHABITED-EYE-V01.json")
res["shipped_trace_vs_exact_oracle"] = [
    {"step": t["step"], "shipped_oracle_equals_exact": t["oracle_top_ids"] == ORACLE[t["step"]]["ids"],
     "shipped_delivered_equals_exact": t["delivered_top_ids"] == ORACLE[t["step"]]["ids"]} for t in shipped_le05["traces"]]

q0x = [dots(q, VEC) for q in QS]
for variant in ("shipped", "corrected", "corrected_roundtrip"):
    if not (DATA / variant).exists():
        continue
    d = DATA / variant
    v = {}
    bad_enc = bad_round = 0
    worst = 0.0
    for qi, row in enumerate(J(d / "dots.json")["dots_bits"]):
        for r, bits in enumerate(row):
            s0 = fromb(bits)
            lo = math.nextafter(math.nextafter(s0, -math.inf), -math.inf)
            hi = math.nextafter(math.nextafter(s0, math.inf), math.inf)
            bad_enc += not inside(q0x[qi][r], lo, hi)
            t = as_float(q0x[qi][r])
            bad_round += s0 != t
            worst = max(worst, abs(s0 - t))
    v["reference_dot"] = dict(pairs=len(QS) * N, not_correctly_rounded=bad_round, outside_2ulp_enclosure=bad_enc, max_abs_error=worst)
    warm = J(d / "warm.json")
    parity, encl, viol, max_excess, wit_bad, score_diff = [], 0, 0, 0.0, 0, 0
    cold_same = reser = dbg = 0
    cold_encl = cold_viol = cold_answers = 0
    pids = set()
    for rec in warm:
        k, arm = rec["step"], rec["arm"]
        w, o = W[k], ORACLE[k]
        parity.append(rec["ids"] == o["ids"] and rec["underfilled"] == o["under"])
        for row, directional, lo_b, hi_b in rec["anchors"]:
            lo, hi = fromb(lo_b), fromb(hi_b)
            encl += 1
            if not inside(EXACT[k][row], lo, hi):
                viol += 1
                t = as_float(EXACT[k][row])
                max_excess = max(max_excess, lo - t, t - hi)
        if w["task"]["scores"]:
            for i, b in rec["scores_bits"] or []:
                score_diff += fromb(b) != as_float(EXACT[k][IDX[i]])
        if w["task"]["wit"]:
            es = set(w["edges"])
            for i, path in rec["witnesses"] or []:
                at = w["task"]["root"]
                for a, b2 in path:
                    wit_bad += not (a == at and (a, b2) in es)
                    at = b2
                wit_bad += at != IDX[i]
        c = J(d / f"cold-{arm}-{k}.json")
        pids.add(c.pop("pid"))
        cold_answers += all(c[x] == rec[x] for x in ("ids", "underfilled", "struct_acq", "score_acq", "scores_bits", "witnesses", "generation"))
        for row, directional, lo_b, hi_b in c["anchors"]:
            cold_encl += 1
            cold_viol += not inside(EXACT[k][row], fromb(lo_b), fromb(hi_b))
        cold_same += c == rec
        reser += rec["reload_reserialises_identically"]
        dbg += rec["reload_debug_identical"]
    v["parity_steps_arms"] = [sum(parity), len(parity)]
    v["anchor_interval_checks"] = encl
    v["anchor_intervals_not_enclosing_exact"] = viol
    v["max_violation_distance"] = max_excess
    v["delivered_exact_scores_not_correctly_rounded"] = score_diff
    v["witness_path_errors"] = wit_bad
    v["cold_restart"] = dict(records_identical_to_warm=[cold_same, len(warm)], distinct_processes=len(pids),
                             reserialise_identical=reser, debug_identical=dbg,
                             deliveries_and_acquisitions_identical=[cold_answers, len(warm)],
                             cold_anchor_intervals_not_enclosing_exact=[cold_viol, cold_encl])
    res[variant] = v

afe = J(DATA / "afe/afe.json")
keys = afe["keys"]
assert keys == ID
a = {}
for r in afe["rows"]:
    x = a.setdefault(r["kernel"], dict(intervals=0, not_enclosing=0, top10_mismatch=0, queries=0, median_width=[]))
    ex = q0x[r["query"]]
    for row, (lo_b, hi_b) in enumerate(zip(r["lows"], r["highs"])):
        lo, hi = fromb(lo_b), fromb(hi_b)
        x["intervals"] += 1
        x["not_enclosing"] += not inside(ex[row], lo, hi)
        x["median_width"].append(hi - lo)
    truth = [keys[i] for i in sorted(range(N), key=lambda i: (-ex[i], keys[i]))[:10]]
    x["top10_mismatch"] += r["order"][:10] != truth
    x["queries"] += 1
for x in a.values():
    w_ = sorted(x["median_width"])
    x["median_width"] = w_[len(w_) // 2]
res["afe01_tq4_enclosures"] = a
Path(sys.argv[2]).write_text(json.dumps(res, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in res.items() if k != "oracle"}, indent=1))
print("distinct oracle top lists, steps 0-4:", len({tuple(o["ids"]) for o in ORACLE[:5]}))
print([(o["eligible"], o["under"], o["kth_gap"]) for o in ORACLE])
