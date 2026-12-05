#!/usr/bin/env python3
"""ROB-01B minimum-sufficiency analysis (label-joined, post-run).

For each decision the full V3 verifier at HIGH budget returns a correct committed
judgment, enumerate subsets of the seven observation features and find the
inclusion-minimal subsets that (a) reproduce the correct judgment and (b) make no
unsupported commitment (a commitment differing from the reference judgment).
Also reports single-deletion necessity, which only establishes local necessity.

Usage: rob01b_ablate.py <split>
Writes: raw/rob01b/ablation_<split>.json
"""
import itertools
import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob01b_verify as V  # noqa: E402

FEATS = ["grammar", "scope", "relation", "polarity", "modality", "time", "provenance"]


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    labels = json.load(open(os.path.join(ROOT, "inputs", "rob01b_labels_EVALUATOR_ONLY.json"),
                            encoding="utf-8"))["labels"]
    roots = [r for r in V.load_packets() if r["split"] == split]
    full = frozenset(FEATS)
    per = {}
    feat_necessary = Counter()
    minimal_hist = Counter()
    n_eval = 0
    for r in roots:
        pk = V.Packet(r)
        for d in r["decisions"]:
            lab = labels[d["did"]]
            truth = lab["identity"]
            if truth not in ("SAME", "NOT_SAME", "CONFLICT"):
                continue
            base = V.run(pk, d, "V3", "high", feats=full, conflict="preserve", relations=True)
            if base["state"] != truth:
                continue
            n_eval += 1
            ok_sets = []
            for k in range(len(FEATS) + 1):
                for sub in itertools.combinations(FEATS, k):
                    fs = frozenset(sub)
                    res = V.run(pk, d, "V3", "high", feats=fs, conflict="preserve",
                                relations=("relation" in fs))
                    if res["state"] == truth:
                        ok_sets.append(fs)
            minimal = [s for s in ok_sets if not any(t < s for t in ok_sets)]
            for s in minimal:
                minimal_hist[",".join(sorted(s))] += 1
            for f in FEATS:
                res = V.run(pk, d, "V3", "high", feats=full - {f}, conflict="preserve",
                            relations=("relation" in (full - {f})))
                if res["state"] != truth:
                    feat_necessary[f] += 1
            per[d["did"]] = {"truth": truth, "stratum": lab["stratum"],
                             "minimal_sets": [sorted(s) for s in minimal]}
    out = {"schema": "rob01b.ablation/v1", "split": split, "evaluated_correct_high": n_eval,
           "single_deletion_necessity_counts": dict(feat_necessary),
           "minimal_set_frequency": dict(minimal_hist.most_common()),
           "per_decision": per}
    p = os.path.join(ROOT, "raw", "rob01b", f"ablation_{split}.json")
    with open(p, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("split", split, "correct-at-high committed decisions:", n_eval)
    print("single-deletion necessity:", dict(feat_necessary))
    print("top minimal sets:", minimal_hist.most_common(8))
    print("written", p)


if __name__ == "__main__":
    main()
