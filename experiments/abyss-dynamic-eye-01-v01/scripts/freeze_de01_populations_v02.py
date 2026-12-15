from __future__ import annotations
import array
import hashlib
import json
import random
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "frozen"
MAGIC = b"DE01POP1"
HEADER = struct.Struct("<8sHHIIIIIIQQ12s")
EDGE = struct.Struct("<IIHH")
FOOTER = b"END1"
ROLES = [("DEV", 128, 2026121201), ("SELECT", 1024, 2026121202),
         ("SCALE-4096", 4096, 2026121203), ("STRESS", 16384, 2026121204)]
FAMILIES = ["isotropic", "lowrank", "shifted_energy", "shared_center",
            "ties_duplicates", "zero_query", "heterogeneous_residual"]
D = 32
NQ = 8
K = 4


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def dump_json(path: Path, value: object) -> bytes:
    data = (json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n").encode("utf-8")
    path.write_bytes(data)
    return data


def vector_population(n: int, d: int, seed: int, family: str) -> tuple[list[int], list[int]]:
    rng = random.Random(seed)
    if family == "lowrank":
        basis = [[rng.randint(-9, 9) for _ in range(d)] for _ in range(4)]
        xs = []
        for _ in range(n):
            c = [rng.randint(-12, 12) for _ in range(4)]
            xs.extend(sum(c[r] * basis[r][j] for r in range(4)) for j in range(d))
    elif family == "shared_center":
        center = [rng.randint(-50, 50) for _ in range(d)]
        xs = [center[j] + rng.randint(-3, 3) for _ in range(n) for j in range(d)]
    elif family == "ties_duplicates":
        pool_n = max(1, n // 4)
        pool = [[rng.randint(-24, 24) for _ in range(d)] for _ in range(pool_n)]
        xs = [v for i in range(n) for v in pool[i % pool_n]]
    elif family == "heterogeneous_residual":
        centers = [[rng.randint(-30, 30) for _ in range(d)] for _ in range(8)]
        xs = []
        for i in range(n):
            c = centers[(i // 8) % len(centers)]
            radius = 2 if (i // 8) % 2 == 0 else 19
            xs.extend(c[j] + rng.randint(-radius, radius) for j in range(d))
    else:
        xs = [rng.randint(-31, 31) for _ in range(n * d)]
    if family == "shifted_energy":
        qs0 = [rng.randint(-2, 2) for _ in range(d - 8)] + [rng.randint(-12, 12) for _ in range(8)]
    else:
        qs0 = [rng.randint(-4, 4) for _ in range(d)]
    if family == "zero_query":
        queries = [0] * (NQ * d)
    else:
        queries = list(qs0) + list(qs0)
        queries.extend(qs0[j] + (rng.randint(-1, 1) if j < d else 0) for j in range(d))
        queries.extend(rng.randint(-5, 5) for _ in range(d))
        while len(queries) < NQ * d:
            queries.extend(rng.randint(-5, 5) for _ in range(d))
    return xs, queries[:NQ * d]


def make_edges(n: int, seed: int) -> list[tuple[int, int, int, int]]:
    rng = random.Random(seed ^ 0xA5A55A5A)
    edges: list[tuple[int, int, int, int]] = []
    allowed = ((1, 2), (2, 3), (1, 3))
    for candidate in range(n):
        mask = rng.randrange(1, 8)
        for consumer in range(3):
            if mask & (1 << consumer):
                kind = rng.choice(allowed[consumer])
                edges.append((n + consumer, candidate, kind, 0))
        if rng.randrange(5) == 0:
            edges.append((n + 3, candidate, 4, 0))
    return sorted(edges)


def pack_i16(values: list[int]) -> bytes:
    out = array.array("h", values)
    if sys.byteorder != "little":
        out.byteswap()
    return out.tobytes()


def write_numeric(role: str, n: int, base_seed: int, family_id: int, family: str) -> dict:
    seed = base_seed + family_id * 101
    xs, qs = vector_population(n, D, seed, family)
    edges = make_edges(n, seed)
    xbytes, qbytes = pack_i16(xs), pack_i16(qs)
    query_off = HEADER.size + len(xbytes)
    edge_off = (query_off + len(qbytes) + 3) & ~3
    padding = b"\0" * (edge_off - query_off - len(qbytes))
    ebytes = b"".join(EDGE.pack(*e) for e in edges)
    header = HEADER.pack(MAGIC, 1, HEADER.size, n, D, NQ, len(edges),
                         ROLES.index(next(r for r in ROLES if r[0] == role)), family_id,
                         query_off, edge_off, b"\0" * 12)
    payload = header + xbytes + qbytes + padding + ebytes + FOOTER
    name = f"numeric-{role.lower()}-{family}.de01"
    path = OUT / name
    path.write_bytes(payload)
    return {"path": f"data/frozen/{name}", "bytes": len(payload), "sha256": sha(payload),
            "role": role, "family": family, "seed": seed, "objects": n, "dimension": D,
            "queries": NQ, "edges": len(edges), "generation": f"de01-{role.lower()}-{family}-g0",
            "candidate_ids": "0..n-1", "root_ids": [n, n + 1, n + 2, n + 3],
            "score_contract": "exact i128 dot of signed i16 coordinates; score desc, candidate ID asc; k=4"}


def finite_world_controls() -> dict:
    xor_worlds = [{"a": a, "b": b} for a in (0, 1) for b in (0, 1)]
    address_worlds = []
    for address in range(4):
        for data in range(16):
            address_worlds.append({"address": address, "data": data,
                                   "target": (data >> address) & 1})
    return {
      "schema": "abyss.dynamic_eye.finite_world_controls.v1",
      "note": "reference-only truth tables; selectors receive operations through the runtime interface, never this table",
      "fixtures": [
        {"id":"fw-xor-complementarity-v1","worlds":xor_worlds,
         "observations":[{"id":"read-a","outcomes":[w["a"] for w in xor_worlds],"cost":1,"setup":None},
                         {"id":"read-b","outcomes":[w["b"] for w in xor_worlds],"cost":1,"setup":None}],
         "task_values":[w["a"] ^ w["b"] for w in xor_worlds],"weights":[1,1,1,1],"purpose":"zero first-step risk reduction; complementary observations"},
        {"id":"fw-addressing-2bit-v1","worlds":address_worlds,
         "observations":[{"id":"address-bit-0","outcomes":[w["address"]&1 for w in address_worlds],"cost":1,"setup":None},
                         {"id":"address-bit-1","outcomes":[(w["address"]>>1)&1 for w in address_worlds],"cost":1,"setup":None}]+
                        [{"id":f"data-bit-{j}","outcomes":[(w["data"]>>j)&1 for w in address_worlds],"cost":1,"setup":"data"} for j in range(4)],
         "task_values":[w["target"] for w in address_worlds],"weights":[1]*len(address_worlds),"purpose":"adaptive address then selected data; fixed subset versus early-stop order"},
        {"id":"fw-redundant-v1","worlds":[{"x":x} for x in (0,1,2,3)],
         "observations":[{"id":"x-first","outcomes":[0,0,1,1],"cost":1,"setup":None},{"id":"x-copy","outcomes":[0,0,1,1],"cost":2,"setup":None}],
         "task_values":[0,0,1,1],"weights":[1,1,1,1],"purpose":"redundant observation"},
        {"id":"fw-setup-groups-v1","worlds":[{"a":a,"b":b} for a in (0,1) for b in (0,1)],
         "observations":[{"id":"setup-a","outcomes":[w["a"] for w in [{"a":a,"b":b} for a in (0,1) for b in (0,1)]],"cost":1,"setup":"A"},
                         {"id":"setup-b","outcomes":[w["b"] for w in [{"a":a,"b":b} for a in (0,1) for b in (0,1)]],"cost":1,"setup":"B"}],
         "setup_costs":{"A":5,"B":5},"task_values":[0,1,1,0],"weights":[1,1,1,1],"purpose":"setup-aware versus marginal-only planning"},
        {"id":"fw-impossible-v1","worlds":[{"hidden":x} for x in (0,1)],
         "observations":[{"id":"constant-0","outcomes":[0,0],"cost":1,"setup":None}],
         "task_values":[0,1],"weights":[1,1],"purpose":"no admitted observation resolves task; explicit unresolved/refusal"},
        {"id":"fw-misleading-gain-v1","worlds":[{"a":a,"b":b,"c":c} for a in (0,1) for b in (0,1) for c in (0,1)],
         "observations":[{"id":"cheap-partial","outcomes":[w["a"] for w in [{"a":a,"b":b,"c":c} for a in (0,1) for b in (0,1) for c in (0,1)]],"cost":1,"setup":None},
                         {"id":"pair-left","outcomes":[(w["a"]<<1)|w["b"] for w in [{"a":a,"b":b,"c":c} for a in (0,1) for b in (0,1) for c in (0,1)]],"cost":2,"setup":None},
                         {"id":"pair-right","outcomes":[(w["b"]<<1)|w["c"] for w in [{"a":a,"b":b,"c":c} for a in (0,1) for b in (0,1) for c in (0,1)]],"cost":2,"setup":None}],
         "task_values":[(w["a"]<<2)|(w["b"]<<1)|w["c"] for w in [{"a":a,"b":b,"c":c} for a in (0,1) for b in (0,1) for c in (0,1)]],"weights":[1]*8,"purpose":"myopic immediate-gain failure/adverse control"}
      ]
    }


def small_atlas_controls() -> dict:
    return {"schema":"abyss.dynamic_eye.atlas_controls.v1","fixtures":[
      {"id":"atlas-crossing-tie-v1","vectors":[[2,0],[0,2],[1,1]],"query_line":{"q0":[0,0],"direction":[1,-1],"t_min":"-2","t_max":"2"},"k":1,"purpose":"exact pair crossings, coincident tie point and boundary ownership"},
      {"id":"atlas-duplicate-vector-v1","vectors":[[3,1],[3,1],[0,4],[-1,1]],"query_line":{"q0":[1,0],"direction":[0,1],"t_min":"-3","t_max":"3"},"k":2,"purpose":"canonical ID ties and ordered-output changes"},
      {"id":"atlas-order-only-v1","vectors":[[5,0],[4,2],[1,3],[-2,1]],"query_line":{"q0":[1,0],"direction":[0,1],"t_min":"-2","t_max":"2"},"k":2,"purpose":"membership can survive while within-top-k order changes"}
    ]}


def mutation_controls() -> dict:
    return {"schema":"abyss.dynamic_eye.mutation_controls.v1","contract":"complete changed-ID list, immutable source hash, new generation, no inferred delta","fixtures":[
      {"id":"mut-single-winner-v1","n":12,"k":3,"old_vectors":[[i,((i*7)%11)-5] for i in range(12)],"changes":[{"id":2,"new_vector":[-19,9]}]},
      {"id":"mut-two-boundary-v1","n":12,"k":3,"old_vectors":[[i,((i*5)%13)-6] for i in range(12)],"changes":[{"id":2,"new_vector":[0,11]},{"id":8,"new_vector":[15,-12]}]},
      {"id":"mut-cluster-v1","n":16,"k":4,"old_vectors":[[i,((i*3)%17)-8] for i in range(16)],"changes":[{"id":4,"new_vector":[-10,7]},{"id":5,"new_vector":[-9,7]},{"id":6,"new_vector":[-8,8]}]},
      {"id":"mut-incomplete-receipt-v1","n":8,"k":2,"old_vectors":[[i,7-i] for i in range(8)],"changes":[],"receipt_complete":False,"purpose":"must refuse mutation reuse"}
    ]}


def cooperative_controls() -> dict:
    return {"schema":"abyss.dynamic_eye.cooperative_controls.v1","fixtures":[
      {"id":"coop-complementary-intervals-v1","source":"src-A","generation":"g0","candidate_ids":[0,1,2,3],"exact_scores":[12,10,5,0],"k":2,"eyes":[{"id":"eye-A","bounds":[[11,13],[8,12],[1,7],[0,2]],"scope":"scope-A"},{"id":"eye-B","bounds":[[9,12],[9,11],[4,6],[-1,1]],"scope":"scope-A"}],"purpose":"neither alone need certify; compatible intersection may certify"},
      {"id":"coop-incompatible-generation-v1","source":"src-A","generation":"g0","candidate_ids":[0,1],"exact_scores":[3,1],"k":1,"eyes":[{"id":"eye-A","generation":"g0","bounds":[[2,4],[0,2]]},{"id":"eye-B","generation":"g1","bounds":[[2,4],[0,2]]}],"purpose":"incompatible generations refuse intersection"},
      {"id":"coop-empty-intersection-v1","source":"src-A","generation":"g0","candidate_ids":[0],"exact_scores":[3],"k":1,"eyes":[{"id":"eye-A","bounds":[[0,2]]},{"id":"eye-B","bounds":[[3,4]]}],"purpose":"empty intersection is contradiction/invalid evidence"}
    ]}


def constructive_controls() -> dict:
    return {"schema":"abyss.dynamic_eye.constructive_controls.v1","field":"GF(101)","fixtures":[
      {"id":"construct-row-missing-v1","dimension":3,"observed_rows":[[1,0,0]],"target_rows":[[1,0,0],[0,1,0]],"admitted_source_rows":[[1,0,0],[0,1,0],[0,0,1]],"purpose":"one missing task direction; rank-minimal added observation"},
      {"id":"construct-already-sufficient-v1","dimension":3,"observed_rows":[[1,0,0],[0,1,0]],"target_rows":[[1,1,0]],"admitted_source_rows":[[1,0,0],[0,1,0]],"purpose":"sufficiency with zero new observations"},
      {"id":"construct-unauthorized-direction-v1","dimension":3,"observed_rows":[[1,0,0]],"target_rows":[[0,1,0]],"admitted_source_rows":[[1,0,0]],"purpose":"obstruction witness but no admitted source row; refuse"},
      {"id":"construct-costly-synthesis-v1","dimension":4,"observed_rows":[],"target_rows":[[1,1,1,1]],"admitted_source_rows":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"operation_costs":[1,1,1,1],"synthesized_dense_cost":10,"purpose":"minimum-rank is not minimum-cost; direct or primitive acquisition may win"}
    ]}


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest_path = OUT / "DE01-POPULATION-MANIFEST-V01.json"
    if manifest_path.exists():
        raise SystemExit("frozen population manifest already exists; never overwrite a freeze")
    entries = []
    for role, n, base_seed in ROLES:
        for family_id, family in enumerate(FAMILIES):
            entries.append(write_numeric(role, n, base_seed, family_id, family))
    control_files = []
    for name, payload in (("reference-worlds-v01.json", finite_world_controls()),
                          ("atlas-controls-v01.json", small_atlas_controls()),
                          ("mutation-controls-v01.json", mutation_controls()),
                          ("cooperative-controls-v01.json", cooperative_controls()),
                          ("constructive-controls-v01.json", constructive_controls())):
        path = OUT / name
        data = dump_json(path, payload)
        control_files.append({"path":f"data/frozen/{name}","bytes":len(data),"sha256":sha(data),"visibility":"reference-only or contract-controlled"})
    design = {
      "schema":"abyss.dynamic_eye.population_manifest.v1","campaign":"abyss-dynamic-eye-01-v01",
      "freeze_status":"FROZEN_BEFORE_CANDIDATE_IMPLEMENTATION_OR_SELECTION","generator":"scripts/freeze_de01_populations_v02.py",
      "generator_sha256":sha(Path(__file__).read_bytes()),"binary_format":{"magic":MAGIC.decode(),"version":1,"header_bytes":HEADER.size,"edge_bytes":EDGE.size,"footer":FOOTER.decode(),"integer_endian":"little","coordinate_type":"signed i16"},
      "task_contract":{"score":"exact signed integer dot, contract scale only applied at presentation","tie":"score descending then canonical candidate ID ascending","k":K,"outputs":["ordered IDs","exact scores","typed one-edge witness","source and generation evidence"]},
      "scales":[{"role":r,"objects":n,"seed_base":s} for r,n,s in ROLES],"dimension":D,"queries_per_population":NQ,"families":FAMILIES,
      "consumer_relation_contract":{"root_ids":"n,n+1,n+2","permitted_kinds":{"0":[1,2],"1":[2,3],"2":[1,3]},"decoy_root":"n+3","decoy_kind":4,"direction":"root to candidate","witness":"exact typed edge"},
      "numeric_files":entries,"control_files":control_files,
      "totals":{"numeric_fixture_count":len(entries),"objects_across_role_fixtures":sum(x["objects"] for x in entries),"coordinate_values":sum(x["objects"]*x["dimension"] for x in entries),"numeric_file_bytes":sum(x["bytes"] for x in entries),"control_file_bytes":sum(x["bytes"] for x in control_files)},
      "policy_boundary":"SELECT and STRESS are frozen accessible evaluations, not training. Reference-only control tables are not passed to selectors.",
      "original_mathematical_archive":"not recovered; these are new DE01 frozen populations, not historical artifact reconstruction"
    }
    dump_json(manifest_path, design)
    check = json.loads(manifest_path.read_text(encoding="utf-8"))
    for row in check["numeric_files"] + check["control_files"]:
        p = ROOT / row["path"]
        data = p.read_bytes()
        if len(data) != row["bytes"] or sha(data) != row["sha256"]:
            raise SystemExit(f"freeze verification failed: {row['path']}")
    print(json.dumps({"manifest":str(manifest_path),"numeric_fixtures":len(entries),"control_files":len(control_files),"totals":design["totals"],"generator_sha256":design["generator_sha256"],"status":"FROZEN_AND_REHASHED"},indent=2))

if __name__ == "__main__":
    main()
