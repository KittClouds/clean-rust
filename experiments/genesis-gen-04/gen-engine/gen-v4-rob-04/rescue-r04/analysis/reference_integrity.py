"""ROB-04R reference-integrity and observational-parity checks (read-only; no GENESIS execution).

Checks:
  1. Frozen scientific parent (gen-engine-scale-w1) source files match the POST_BUILD manifest recorded in RG01.
  2. Frozen RG01 packets and the rebuilt 256-token packet are byte-identical.
  3. G00 reproduces the frozen RG01 Pass A / Pass B / Pass C delivery identities (qid, refusal, menu, delivered)
     and, against Pass C, the stage fields (touched, scored, inventory, selected).
  4. Observational parity across budget: upstream fields (touched, scored, inventory, selected, menu) of
     G01 equal G00, and of G11 equal G10 (budget is not expected to affect acquisition, scoring or structural selection).
  5. Executable hashes recorded.
Writes analysis/reference_integrity.json.
"""
import hashlib
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
CENSUS = os.path.abspath(os.path.join(ROOT, "..", "census-w1h32"))
PARENT = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "gen-engine-scale-w1"))
TARGET = os.path.join(ROOT, "target", "release")


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


out = {"schema": "rob04r.reference_integrity/v01", "checks": {}}
ok_all = True

# 1. Parent source identity against the POST_BUILD manifest recorded in RG01.
post = load(os.path.join(CENSUS, "receipts", "SOURCE_MANIFEST_POST_BUILD.json"))
mism = []
for f in post["files"]:
    p = os.path.join(PARENT, f["path"].replace("/", os.sep))
    if not os.path.isfile(p) or sha(p) != f["sha256"]:
        mism.append(f["path"])
out["checks"]["parent_source_manifest"] = {"files": post["count"], "mismatches": mism, "ok": not mism}
ok_all &= not mism

# 2. Packets.
rebuilt_ok = True
for name in ["census_runtime_dev_v02.json", "census_evaluator_dev_v02.json"]:
    a = sha(os.path.join(CENSUS, "packets", "v02", name))
    b = sha(os.path.join(ROOT, "packets", "repro_w256", name))
    rebuilt_ok &= a == b
out["checks"]["packet_256_rebuild_byte_identical"] = {"ok": rebuilt_ok}
ok_all &= rebuilt_ok

# Executable identity.
exe = {}
for n in ["rescue_run.exe", "rescue_packet.exe"]:
    exe[n] = sha(os.path.join(TARGET, n))
out["executables"] = exe
out["lockfile_sha256"] = sha(os.path.join(ROOT, "Cargo.lock"))
out["census_lockfile_sha256"] = sha(os.path.join(CENSUS, "Cargo.lock"))

# 3. G00 versus frozen RG01 passes.
arms = {k: load(os.path.join(ROOT, "outputs", f"arm_{k}.json")) for k in ["G00", "G01", "G10", "G11"]}
passes = {k: load(os.path.join(CENSUS, "outputs", f"pass_{k}.json")) for k in ["A", "B", "C"]}


def by_qid(doc):
    return {q["qid"]: q for q in doc["queries"]}


def delivery_key(q):
    return (q["refusal"], tuple(q["menu"]), tuple(q["delivered"]))


g00 = by_qid(arms["G00"])
frozen = {k: by_qid(v) for k, v in passes.items()}
for k in ["A", "B", "C"]:
    diff = [qid for qid in g00 if qid not in frozen[k] or delivery_key(g00[qid]) != delivery_key(frozen[k][qid])]
    out["checks"][f"G00_vs_RG01_pass_{k}_delivery"] = {"queries": len(g00), "mismatches": diff, "ok": not diff}
    ok_all &= not diff

stage_keys = ["touched", "scored", "inventory", "selected", "menu", "delivered"]
diffC = []
for qid, q in g00.items():
    fc = frozen["C"][qid]
    for s in stage_keys:
        if q[s] != fc[s]:
            diffC.append((qid, s))
out["checks"]["G00_vs_RG01_pass_C_stage_fields"] = {"mismatches": diffC[:20], "count": len(diffC), "ok": not diffC}
ok_all &= not diffC


# 4. Upstream observational parity across budget.
def upstream_diff(a, b):
    A, B = by_qid(arms[a]), by_qid(arms[b])
    d = []
    for qid in A:
        for s in ["touched", "scored", "inventory", "selected", "menu"]:
            if A[qid][s] != B[qid][s]:
                d.append((qid, s))
    return d


for a, b in [("G00", "G01"), ("G10", "G11")]:
    d = upstream_diff(a, b)
    out["checks"][f"upstream_{a}_vs_{b}"] = {"mismatches": d[:20], "count": len(d), "ok": not d}
    ok_all &= not d

out["all_checks_ok"] = ok_all
os.makedirs(os.path.join(ROOT, "analysis"), exist_ok=True)
with open(os.path.join(ROOT, "analysis", "reference_integrity.json"), "w", encoding="utf-8") as f:
    json.dump(out, f, indent=1)
print(json.dumps({k: v for k, v in out["checks"].items()}, indent=1)[:3000])
print("ALL_OK", ok_all)
sys.exit(0 if ok_all else 1)
