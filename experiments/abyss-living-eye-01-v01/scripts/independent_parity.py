import hashlib
import json
import math
import pathlib
import struct
from collections import deque

BASE = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-v01")
RESULTS = BASE / "results"
BUNDLE = pathlib.Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01")


def python_exact_real_dot(q, x):
    return math.fsum(float(a) * float(b) for a, b in zip(q, x))


def load_le_json(name):
    p = RESULTS / name
    if not p.exists():
        return None
    return json.loads(p.read_text(encoding="utf-8"))


def independent_pass1_check():
    # Analytical Control 1: g=(0,0,0,1), T=(0,0,3,3), R=(0,1,0,0)
    g = [0, 0, 0, 1]
    T = [0, 0, 3, 3]
    R = [0, 1, 0, 0]
    c0 = {(u, v) for u in range(4) for v in range(u + 1, 4) if g[u] != g[v]}
    c1 = set(c0)
    for u in range(4):
        for v in range(u + 1, 4):
            if R[u] == R[v]:
                nu, nv = T[u], T[v]
                if nu != nv:
                    pair = (min(nu, nv), max(nu, nv))
                    if pair in c0:
                        c1.add((u, v))
    nontrans = ((0, 1) not in c1) and ((1, 2) not in c1) and ((0, 2) in c1)

    # Analytical Control 2: g=(0,0,0,0,1), T=(2,3,2,4,4), opaque R=(0,0,0,0,0)
    g2 = [0, 0, 0, 0, 1]
    T2 = [2, 3, 2, 4, 4]
    c = {(u, v) for u in range(5) for v in range(u + 1, 5) if g2[u] != g2[v]}
    hist = [set(c)]
    for _ in range(2):
        nxt = set(hist[-1])
        for u in range(5):
            for v in range(u + 1, 5):
                nu, nv = T2[u], T2[v]
                if nu != nv and (min(nu, nv), max(nu, nv)) in hist[-1]:
                    nxt.add((u, v))
        hist.append(nxt)
    depth2 = ((0, 1) not in hist[1]) and ((0, 1) in hist[2])
    return nontrans and depth2


def independent_real_step0_check(le05):
    passport = json.loads((BUNDLE / "vectors" / "generation_passport.json").read_text(encoding="utf-8"))
    rows = passport["rows"]
    dim = passport["dimension"]
    vec_raw = (BUNDLE / "vectors" / "vectors_f32.bin").read_bytes()
    q_raw = (BUNDLE / "vectors" / "w1_query_vectors_f32.bin").read_bytes()

    vec_floats = struct.unpack(f"<{rows * dim}f", vec_raw)
    q0 = struct.unpack(f"<{dim}f", q_raw[: dim * 4])

    nodes = [None] * rows
    id_to_idx = {}
    for line in (BUNDLE / "vectors" / "vectors_manifest.jsonl").read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        r = json.loads(line)
        rid = f"{r['domain_id']}::{r['local_id']}"
        nodes[r["row_index"]] = rid
        id_to_idx[rid] = r["row_index"]

    adj = [[] for _ in range(rows)]
    for line in (BUNDLE / "relationships.jsonl").read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        rel = json.loads(line)
        u = id_to_idx.get(rel["from"]["resource_id"])
        v = id_to_idx.get(rel["to"]["resource_id"])
        if u is not None and v is not None:
            adj[u].append(v)

    tasks = json.loads((BUNDLE / "tasks_w1.json").read_text(encoding="utf-8"))
    seed_rid = tasks["relationship_filtered"][0]["seed_resource_id"]
    root = id_to_idx[seed_rid]

    # Independent BFS
    vis = [False] * rows
    vis[root] = True
    dq = deque([root])
    while dq:
        u = dq.popleft()
        for v in adj[u]:
            if not vis[v]:
                vis[v] = True
                dq.append(v)

    scored = []
    for idx in range(rows):
        if vis[idx]:
            row_vec = vec_floats[idx * dim : (idx + 1) * dim]
            s = python_exact_real_dot(q0, row_vec)
            scored.append((-s, nodes[idx]))
    scored.sort()
    py_top5 = [item[1] for item in scored[:5]]

    rust_step0 = le05["traces"][0]["oracle_top_ids"]
    rust_deliv0 = le05["traces"][0]["delivered_top_ids"]
    return {
        "python_step0_top5": py_top5,
        "rust_oracle_step0_top5": rust_step0,
        "rust_delivered_step0_top5": rust_deliv0,
        "step0_python_matches_rust": py_top5 == rust_step0 == rust_deliv0,
    }


def main():
    le01 = load_le_json("LE01-OBSERVATION-CONTRACT-V01.json")
    le02 = load_le_json("LE02-MEMORY-OF-DISTINCTION-V01.json")
    le03 = load_le_json("LE03-CLOSED-EYE-STATE-V01.json")
    le04 = load_le_json("LE04-CREATIVE-EYE-V01.json")
    le05 = load_le_json("LE05-INHABITED-EYE-V01.json")
    if not all([le01, le02, le03, le04, le05]):
        raise RuntimeError("Missing Rust result JSON(s); run_expedition first.")

    p1_ok = independent_pass1_check()
    real_step0 = independent_real_step0_check(le05)

    out = {
        "schema": "abyss.living_eye.le06.independent_parity.v1",
        "campaign": "abyss-living-eye-01-v01",
        "independent_python_pass1_controls_ok": p1_ok,
        "real_cohort_step0_parity": real_step0,
        "rust_le01_verified": le01["exact_integer_overflow_checked"] and le01["exact_real_shewchuk_verified"],
        "rust_le02_mismatches": le02["pass2_numerical_mismatches"] + le02["pass2_structural_mismatches"] + le02["pass3_ordered_mismatches"],
        "rust_le03_mismatches": le03["reload_oracle_mismatches"],
        "rust_le04_controls_ok": le04["nontransitive_control_passed"] and le04["depth2_delayed_divergence_control_passed"] and le04["deterministic_transform_rejected"] and le04["transparent_macro_control_passed"] and le04["eye_structural_conflict_resolved"],
        "rust_le05_mismatches": le05["parity_mismatches"],
    }
    RESULTS.mkdir(parents=True, exist_ok=True)
    out_path = RESULTS / "LE06-INDEPENDENT-PARITY-V01.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    assert p1_ok
    assert real_step0["step0_python_matches_rust"]
    assert out["rust_le02_mismatches"] == 0
    assert out["rust_le03_mismatches"] == 0
    assert out["rust_le05_mismatches"] == 0


if __name__ == "__main__":
    main()
