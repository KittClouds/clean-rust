"""Scores the frozen AD-DF-02 predictions (PREDICTIONS-FROZEN-AD2.md) against a dev_screen receipt.

    python -B analysis2/check_predictions.py <receipt.json> <out.json>

Thresholds are the frozen ones; nothing here may be changed after the freeze commit.
"""
import json
import pathlib
import sys

H = ("abs", "dist", "dem", "mixed")


def main(rec_path, out_path):
    r = json.load(open(rec_path, encoding="utf-8"))
    A, C = r["arms"], r["controls"]
    pool = lambda h, a: A[f"{h}/{a}"]["eval"]["_pooled"]["minimal_rate"]
    fam = lambda h, a, f: A[f"{h}/{a}"]["eval"][f]["minimal_rate"]
    res = {}

    def P(name, cond, detail):
        res[name] = {"pass": bool(cond), "detail": detail}

    P("F1 experience is genuine", all(pool(h, "au-shape") >= 0.25 and pool(h, "au-shape") - pool(h, "none") >= 0.15 for h in H)
      and all(pool(h, "whole") <= 0.2 and pool(h, "au-shape") >= 3 * pool(h, "whole") for h in H),
      {h: (pool(h, "au-shape"), pool(h, "whole"), pool(h, "none")) for h in H})
    P("F2 verification is necessary", all(A[f"{h}/{a}"]["eval"]["_pooled"]["wrong"] == 0 for h in H for a in A_ARMS(A) if a != "au-unverified")
      and all(A[f"{h}/au-unverified"]["eval"]["_pooled"]["wrong"] > 0 for h in H),
      {h: A[f"{h}/au-unverified"]["eval"]["_pooled"]["wrong"] for h in H})
    P("F3 census still dominates", all(pool(h, "census7") >= 0.9 and pool(h, "au-shape") < pool(h, "census7") for h in H)
      and all(abs(pool(h, "au-census") - pool(h, "census7")) <= 0.02 for h in H),
      {h: (pool(h, "census7"), pool(h, "au-shape"), pool(h, "au-census")) for h in H})
    P("F4 history-dependent capability",
      fam("abs", "au-shape", "abs") >= 0.5 and fam("abs", "au-shape", "dist") <= 0.35
      and fam("dist", "au-shape", "dist") >= 0.6 and fam("dist", "au-shape", "dem") <= 0.35,
      {"abs-hist": (fam("abs", "au-shape", "abs"), fam("abs", "au-shape", "dist")), "dist-hist": (fam("dist", "au-shape", "dist"), fam("dist", "au-shape", "dem"))})
    P("F5 exchange loses",
      fam("dist", "au-shape", "dist") >= fam("abs", "au-shape", "dist") + 0.4
      and fam("dem", "au-shape", "dem") >= fam("dist", "au-shape", "dem") + 0.4,
      {"dist on dist-family": (fam("dist", "au-shape", "dist"), fam("abs", "au-shape", "dist")),
       "dem on dem-family": (fam("dem", "au-shape", "dem"), fam("dist", "au-shape", "dem"))})
    P("F6 capability grows with experience",
      all(C[f"{h}/restore-checkpoint-120"]["minimal_rate"] - C[f"{h}/restore-checkpoint-30"]["minimal_rate"] >= 0.1 for h in ("dist", "dem", "mixed")),
      {h: (C[f"{h}/restore-checkpoint-30"]["minimal_rate"], C[f"{h}/restore-checkpoint-120"]["minimal_rate"]) for h in H})
    shams = {h: next(v for k, v in C.items() if k.startswith(f"{h}/sham-valid-irrelevant")) for h in H}
    P("F7 valid-irrelevant sham is not the experience",
      all(shams[h]["minimal_rate"] <= pool(h, "none") + 0.2 and shams[h]["minimal_rate"] <= 0.5 * C[f"{h}/own"]["minimal_rate"] for h in H),
      {h: (shams[h]["minimal_rate"], C[f"{h}/own"]["minimal_rate"]) for h in H})
    P("F8 reset returns to baseline", all(abs(C[f"{h}/reset"]["minimal_rate"] - pool(h, "none")) <= 0.01 for h in H),
      {h: (C[f"{h}/reset"]["minimal_rate"], pool(h, "none")) for h in H})
    P("F9 recurrence gating hurts at this horizon", sum(pool(h, "au-shape-rec2") < pool(h, "au-shape") for h in H) >= 3,
      {h: (pool(h, "au-shape-rec2"), pool(h, "au-shape")) for h in H})
    P("F10 typed parameters do not beat shape-general", sum(pool(h, "au-typed") < pool(h, "au-shape") for h in H) >= 3,
      {h: (pool(h, "au-typed"), pool(h, "au-shape")) for h in H})
    P("F11 matched cheap census beats experience", sum(pool(h, "census6") >= pool(h, "au-shape") for h in H) >= 3,
      {h: (pool(h, "census6"), pool(h, "au-shape")) for h in H})
    rand = {h: next(v for k, v in C.items() if k.startswith(f"{h}/random-census")) for h in H}
    P("F12 same-size random census subsets match experience", sum(rand[h]["minimal_rate"] >= C[f"{h}/own"]["minimal_rate"] for h in H) >= 2,
      {h: (rand[h]["minimal_rate"], C[f"{h}/own"]["minimal_rate"]) for h in H})
    P("F13 no collapse at novel sizes",
      all(C[f"{h}/own-xl-sizes-11-12"]["minimal_rate"] >= C[f"{h}/own"]["minimal_rate"] - 0.15 for h in H)
      and all(C[f"{h}/census7-xl-sizes-11-12"]["minimal_rate"] >= 0.85 for h in H),
      {h: (C[f"{h}/own-xl-sizes-11-12"]["minimal_rate"], C[f"{h}/own"]["minimal_rate"]) for h in H})
    P("F14 acquisition cost units differ",
      all(A[f"{h}/au-shape"]["acq"]["checks"] > A[f"{h}/census7"]["acq"]["checks"] and A[f"{h}/au-shape"]["acq"]["constructions"] < A[f"{h}/census7"]["acq"]["constructions"] for h in H),
      {h: (A[f"{h}/au-shape"]["acq"]["checks"], A[f"{h}/census7"]["acq"]["checks"], A[f"{h}/au-shape"]["acq"]["constructions"], A[f"{h}/census7"]["acq"]["constructions"]) for h in H})
    ov = r["overlap"]
    P("F15 low term overlap", all(v["term"] <= 0.06 for h in H for v in ov[h].values()) and all(v["class"] <= 0.9 for h in H for v in ov[h].values()),
      {h: (max(v["term"] for v in ov[h].values()), max(v["class"] for v in ov[h].values())) for h in H})
    P("F16 bounded memo is exact but incomplete", r["a0b_bounded_memo"]["wrong"] == 0 and 0.8 <= r["a0b_bounded_memo"]["minimal_rate"] <= 0.95,
      r["a0b_bounded_memo"]["minimal_rate"])
    P("F17 conditional acquisition helps", sum(pool(h, "au-cond") >= pool(h, "au-shape") + 0.05 for h in H) >= 3 and all(A[f"{h}/au-cond"]["eval"]["_pooled"]["wrong"] == 0 for h in H),
      {h: (pool(h, "au-cond"), pool(h, "au-shape")) for h in H})
    out = {"receipt": str(rec_path), "predictions": res, "passed": sum(v["pass"] for v in res.values()), "total": len(res)}
    pathlib.Path(out_path).write_text(json.dumps(out, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    for k, v in res.items():
        print("PASS" if v["pass"] else "FAIL", k, v["detail"])
    print(out["passed"], "/", out["total"])


def A_ARMS(A):
    return sorted({k.split("/", 1)[1] for k in A})


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
