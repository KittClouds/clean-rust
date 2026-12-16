"""Family V cross-shape transfer (exposed; outcome only). Learn T2 of the first k shapes of seed 30800, then answer the
Tier-3 targets of seed 30801. A target shape is NOVEL if the law a learner gets from its own T2 is not among the laws
learned from the training shapes. Savings are compared with the same library minus all descendants.

    python -B sidecar/ad4/family_v_transfer.py <out.json>
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import family_v as V  # noqa: E402
import sweep4 as S4  # noqa: E402

sv = V.Solver()
train, _ = V.generate(sv, 30800, 60)
test, _ = V.generate(sv, 30801, 60)
own = [set(V.learnability(sv, s)["keys"]) for s in test]
train_d0 = {V.canon_rule(*s["D0"])[0] for s in train}
rows = []
for k in (0, 5, 10, 20, 40, 60):
    F = S4.fork(sv.base)
    for s in train[:k]:
        F.step(s["T2"])
    D = S4.descendants(F, sv.p)
    have = {repr(V.canon_rule(F.laws[i]["l"], F.laws[i]["r"])[0]) for i in D}
    lib, cut = F.library(), S4.drop_ids(F, D)
    row = {"train_shapes": k, "descendants": len(D), "laws_after_P_not_descended": len(F.laws) - len(sv.base.laws) - len(D)}
    for tier in ("T3", "T3_bare"):
        full = [S4.evaluate(lib, sv.sup, [s[tier]], "A") for s in test]
        none = [S4.evaluate(cut, sv.sup, [s[tier]], "C") for s in test]
        gain = [a["saved"] - b["saved"] for a, b in zip(full, none)]
        novel = [not (o & have) for o in own]
        g = [x for x, n in zip(gain, novel) if n]
        row[tier] = {"helped": sum(x > 0 for x in gain), "gain_mean": S4.mean(gain), "unsound": sum(a["unsound"] for a in full),
                     "novel_targets": len(g), "novel_helped": sum(x > 0 for x in g), "novel_gain_mean": S4.mean(g)}
    rows.append(row)
    print(json.dumps(row))
res = {"stage": "Family V cross-shape transfer (exposed, outcome only)", "train_seed": 30800, "test_seed": 30801, "test_shapes": 60,
       "test_shapes_with_D0_in_train": sum(V.canon_rule(*s["D0"])[0] in train_d0 for s in test), "rows": rows}
print(res["test_shapes_with_D0_in_train"])
pathlib.Path(sys.argv[1]).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
