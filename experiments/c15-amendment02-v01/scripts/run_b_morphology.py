"""Quick bounded SuffixFST morphology evaluation on EWT and GUM test splits (15B-rs-a001)."""
import json, sys, time
from pathlib import Path
sys.path.insert(0, r"c:\code land\clean-rust\experiments\orraenix-15b-ext\scripts")
import run_15b_ext_a001 as ext

T0 = time.process_time()
CACHE = Path(r"c:\code land\clean-rust\experiments\orraenix-15b-ext\data\source-cache-v06")
OUT = Path(r"c:\code land\clean-rust\experiments\c15-amendment02-v01\results\15B-RS-MORPHOLOGY-A001.json")
tr = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
te = [CACHE / "ewt" / "en_ewt-ud-test.conllu", CACHE / "gum" / "en_gum-ud-test.conllu"]

fst = ext.SuffixFST()
fst.fit(tr)
res = {p.parent.name: ext.morphology_eval(p, fst, p.parent.name) for p in te}
cpu = round(time.process_time() - T0, 4)
payload = {"schema": "C15-15B-RS-MORPHOLOGY-v1", "attempt": "15B-rs-a001", "cpu_seconds": cpu, "morphology": res}
OUT.write_text(json.dumps(payload, indent=1), encoding="utf-8")
print(json.dumps(payload, indent=1))
