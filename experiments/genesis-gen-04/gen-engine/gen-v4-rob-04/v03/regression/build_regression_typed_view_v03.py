"""Build the V03 regression feasible view: V02 cases with typed applicability on the two CW01 bridges.

Reads  : ../../workbench/cwb_v02.json (frozen; not modified)
Writes : regression/cwb_v02_typed_view_v03.json
Only CW01-P and CW01-A gain an applicability_typed field (authored, checked against their text).
"""
import hashlib, json, os
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "workbench", "cwb_v02.json")
OUT = os.path.join(HERE, "cwb_v02_typed_view_v03.json")
TYPED = {
    "CW01-P": {"kind": "interval", "lower": {"v": "2.0", "inclusive": True}, "upper": None},
    "CW01-A": {"kind": "interval", "lower": None, "upper": {"v": "2.0", "inclusive": False}},
}
wb = json.load(open(SRC, encoding="utf-8"))
cases = []
for c in wb["cases"]:
    c = json.loads(json.dumps(c))
    if c["id"] in TYPED:
        for p in c["passages"]:
            if p["id"] == "r1":
                p["applicability_typed"] = TYPED[c["id"]]
    cases.append(c)
out = {"instrument": "V02 cases with V03 typed applicability on CW01 bridges", "source": "cwb_v02.json",
       "source_sha256": hashlib.sha256(open(SRC, "rb").read()).hexdigest(), "cases": cases}
json.dump(out, open(OUT, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print("regression view", hashlib.sha256(open(OUT, "rb").read()).hexdigest())
