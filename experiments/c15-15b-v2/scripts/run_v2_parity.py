"""50-sentence exact parity check between arc_hybrid_v2_ref.py and arc_hybrid_v2_rs.dll (with dynamic exploration)."""
import json, math, os, sys, time
from collections import Counter, defaultdict
from pathlib import Path
sys.path.insert(0, os.path.dirname(__file__))
import ah_v2_bridge as B
import arc_hybrid_v2_ref as R

T0 = time.process_time(); W0 = time.time()
ah = B.load_v1_ref()
CACHE = Path(B.EXP + r"\orraenix-15b-ext\data\source-cache-v06")
proj = [s for s in ah.read_conllu(CACHE / "ewt" / "en_ewt-ud-train.conllu") if ah.is_projective(s)][:50]
dev50 = ah.read_conllu(CACHE / "ewt" / "en_ewt-ud-dev.conllu")[:50]

rels = sorted({r for s in proj for r in s.rels[1:]}); rid = {r: i for i, r in enumerate(rels)}
rc = defaultdict(Counter)
for s in proj:
    for d in range(1, len(s.forms)):
        h = s.heads[d]; rc[(s.upos[h], s.upos[d], "LA" if h > d else "RA")][s.rels[d]] += 1
rel_pair = {k: [r for r, _ in c.most_common(6)] for k, c in rc.items()}

py = R.PyV2(rels, rel_pair)
for e, exp in ((0, 0), (1, 50)):
    for s in proj: py.train_sent(s, exp)
py.t.finalize(); py.r.finalize()

rs = B.RustV2(rels, bits=21); rs.set_pairs(rel_pair); rs.log(True)
enc = B.Enc(proj, rid)
for e, exp in ((0, 0), (1, 50)):
    rs.epoch(enc, list(range(len(proj))), exp)
rs.finalize()
rs_log = [int(x) for x in rs.get_log()]
train_identical = (py.log == rs_log)

de = B.Enc(dev50, rid)
oh, orl, orb, meta = rs.parse(de, 8)
same_c = same_a = same_r = 0; max_mdiff = 0.0
for i, s in enumerate(dev50):
    pc, pm, pa, pr = py.parse(s, 8)
    rc = bool(meta[i, 0]); a, z = int(de.off[i]), int(de.off[i + 1])
    if pc == rc: same_c += 1
    if pc and rc:
        ra = {(int(oh[a + d]), d, int(orl[a + d])) for d in range(1, z - a)}
        rr = {(int(oh[a + d]), d, int(orl[a + d])) for d in range(1, z - a) if orb[a + d]}
        if ra == pa: same_a += 1
        if rr == pr: same_r += 1
        if pm is not None and not math.isnan(meta[i, 1]):
            max_mdiff = max(max_mdiff, abs(pm - meta[i, 1]))

res = {"schema": "C15-15B-V2-PARITY-v1", "train_sentences": 50, "epochs": "2 (epoch1 static, epoch2 50% dynamic explore)",
       "steps_py": len(py.log), "steps_rs": len(rs_log), "training_log_identical": train_identical,
       "dev_sentences": 50, "same_complete": same_c, "same_arcs_and_labels": same_a, "same_robust_sets": same_r,
       "max_abs_margin_diff": max_mdiff, "PASS_exact": bool(train_identical and same_c == 50 and same_a == 50 and same_r == 50),
       "cpu_seconds": round(time.process_time() - T0, 3), "dll_sha256": B.sha_file(B.DLL)}
Path(B.V2 + r"\results").mkdir(parents=True, exist_ok=True)
(Path(B.V2) / "results" / "15B-V2-PARITY-A001.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
print(json.dumps(res, indent=1))
