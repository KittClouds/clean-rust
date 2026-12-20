"""AE-02R R3: why FX0 fails on ambiguous L2 while ExactS0v2 is perfect.

Imports the frozen AE-02 decoder unchanged. Its point prediction is probed by
re-scoring the same episodes against alternative reference sets.
"""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parents[1]
AE02 = HERE.parent / "alpine-ettin-ae-02-geometry-of-meaning-v01"
sys.path.insert(0, str(AE02 / "python"))

from ae02.encoding import AE02Vocabulary  # noqa: E402
from ae02.functional_factorial import execute_ast_batch  # noqa: E402
from ae02.organs import SemanticMemoryOrgan  # noqa: E402
from r3_independent import solve  # noqa: E402


def main():
    eps = [json.loads(l) for l in open(r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations\ae02_select.jsonl", encoding="utf-8")]
    l2 = [e for e in eps if e["level"] == "L2"]
    model = SemanticMemoryOrgan("C6_EXACT_HYP", executor_mode="FX1", key_mode="episode_local")
    vocab = AE02Vocabulary()
    exact = [sorted(map(list, solve(e))) for e in l2]

    def score(reference):
        probe = copy.deepcopy(l2)
        for e, ref, base in zip(probe, reference, l2):
            if ref is not None:
                e["evaluator_only"]["expected_world_states"] = ref
        return execute_ast_batch(model, probe, vocab=vocab, device="cpu", factorial_mode="FX0")["per_ep_ok"]

    scored = [i for i, e in enumerate(l2) if e.get("query", {}).get("query_kind") == "EXECUTION"
              and e["evaluator_only"]["expected_world_states"] and not e["evaluator_only"].get("is_ambiguous_reference")]
    original = score([None] * len(l2))
    all_empty = score([[[0] * e["n_containers"]] for e in l2])
    in_exact = score([x or None for x in exact])
    assert len(original) == len(scored)
    rows = []
    for k, i in enumerate(scored):
        e = l2[i]
        lawful = all(s["source_authority"] == "LAWFUL_OBSERVED" for s in e["support_events"])
        rows.append({"episode_id": e["episode_id"], "all_support_lawful": lawful,
                     "authorities": sorted({s["source_authority"] for s in e["support_events"]}),
                     "exact_set_size": len(exact[i]), "fx0_ok_original": original[k],
                     "fx0_point_in_exact_set": in_exact[k] if exact[i] else None, "fx0_predicted_all_empty": all_empty[k]})

    def tally(pred):
        sel = [r for r in rows if pred(r)]
        return {"n": len(sel), "fx0_correct": sum(r["fx0_ok_original"] for r in sel),
                "fx0_predicted_all_empty": sum(r["fx0_predicted_all_empty"] for r in sel),
                "exact_set_sizes": sorted({r["exact_set_size"] for r in sel})}

    out = {"schema": "ae02r.r3_fx0/1", "l2_total": len(l2), "l2_scored": len(rows),
           "singleton_exact_set": tally(lambda r: r["exact_set_size"] == 1),
           "multi_member_exact_set": tally(lambda r: r["exact_set_size"] > 1),
           "empty_exact_set": tally(lambda r: r["exact_set_size"] == 0),
           "not_all_lawful": tally(lambda r: not r["all_support_lawful"]),
           "failures": [r for r in rows if not r["fx0_ok_original"]]}
    (HERE / "receipts" / "R3-FX0-RECONCILIATION-RECEIPT.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps({k: v for k, v in out.items() if k != "failures"}, indent=1))
    print(json.dumps(out["failures"][:3]))


if __name__ == "__main__":
    main()
