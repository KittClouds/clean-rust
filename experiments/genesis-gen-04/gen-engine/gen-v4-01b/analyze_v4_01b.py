"""GEN-V4-01B analysis: bound checks, scalar parity, historical preservation and work accounting.

Usage: python -I analyze_v4_01b.py <raw_verify.json> <reference_verify.json> <out_dir>
Writes V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json, V4_01B_SCALAR_PARITY_V01.json and
V4_01B_COMPETITIVE_RESULTS_V01.json into out_dir.

Reference file layout (fob-v4 verify_reference.json): batteries -> arm -> list of rows, where a row has
"scores" = [[external_id, f64_bits], ...] in pool order and "refusal".
"""
import json
import os
import sys
from collections import Counter, defaultdict


def fresh_bound():
    return {"evaluated": 0, "violations": 0, "unsupported": 0, "zero_key": 0,
            "max_final_over_key": 0.0, "max_final_over_bound": 0.0, "min_slack": None}


def main():
    raw_path, ref_path, out_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    raw = json.load(open(raw_path, encoding="utf-8"))
    ref = json.load(open(ref_path, encoding="utf-8"))
    refer = ref["batteries"]
    os.makedirs(out_dir, exist_ok=True)

    bound = {arm: fresh_bound() for arm in ("A2", "A3", "A4")}
    parity = defaultdict(lambda: Counter())
    fixed_vs_exh = defaultdict(lambda: Counter())
    work = defaultdict(lambda: Counter())
    term = {arm: Counter() for arm in ("A3", "A4")}
    status = {arm: Counter() for arm in ("A3", "A4")}
    per_query = []
    hist = Counter()

    for battery, rows in raw["batteries"].items():
        ref_v3a = refer[battery]["V3-A"]
        ref_v3ab = refer[battery]["V3-AB"]
        for i, row in enumerate(rows):
            parity[battery]["queries"] += 1
            if row.get("refusal") is not None:
                parity[battery]["refused"] += 1
                continue
            inv = row["inventory"]
            w = work[battery]
            w["queries"] += 1
            w["admitted"] += inv["admitted"]
            w["eligible"] += inv["eligible"]
            w["touched"] += inv["touched"]

            a0 = [tuple(x) for x in row["A0"]["snapshot"]]
            a1 = [tuple(x) for x in row["A1"]["snapshot"]]
            a2 = [tuple(x) for x in row["A2"]["snapshot"]]
            a3 = [tuple(x) for x in row["A3"]["snapshot"]]
            a4 = [tuple(x) for x in row["A4"]["snapshot"]]
            w["A0_evaluated"] += len(a0)
            w["A1_evaluated"] += len(a1)
            w["A2_evaluated"] += len(a2)

            # historical preservation against the registered reference run
            rr_a = ref_v3a[i]
            rr_ab = ref_v3ab[i]
            if rr_a.get("refusal") is None:
                hist["compared"] += 1
                ref_a = [(int(x[0]), int(x[1])) for x in rr_a["scores"]]
                ref_ab = [(int(x[0]), int(x[1])) for x in rr_ab["scores"]]
                hist["A0_snapshot_equal_reference_V3A"] += int(a0 == ref_a)
                hist["A1_snapshot_equal_reference_V3AB"] += int(a1 == ref_ab)

            # scalar parity: competitive prefixes against exhaustive prefixes on the same inventory
            for label, arm_list, k in (("k10", a3, 10), ("k24", a4, 24)):
                if len(a2) < k:
                    parity[battery][f"{label}_below_k"] += 1
                parity[battery][f"{label}_compared"] += 1
                if arm_list[:k] == a2[:k]:
                    parity[battery][f"{label}_identical"] += 1
            fixed_vs_exh[battery]["compared"] += 1
            fixed_vs_exh[battery]["A0_top10_identical_to_A2"] += int(a0[:10] == a2[:10])
            fixed_vs_exh[battery]["A1_top24_identical_to_A2"] += int(a1[:24] == a2[:24])

            # bound audit on every structurally scored candidate
            for arm in ("A2", "A3", "A4"):
                au = row[arm]["audit"]
                b = bound[arm]
                b["evaluated"] += au["evaluated"]
                b["violations"] += au["violations"]
                b["unsupported"] += au["unsupported"]
                b["zero_key"] += au["zero_key"]
                b["max_final_over_key"] = max(b["max_final_over_key"], au["max_final_over_key"])
                b["max_final_over_bound"] = max(b["max_final_over_bound"], au["max_final_over_bound"])
                if au["min_slack"] is not None:
                    b["min_slack"] = au["min_slack"] if b["min_slack"] is None else min(b["min_slack"], au["min_slack"])

            w["A2_inventory_below_10"] += int(len(a2) < 10)
            w["A2_inventory_below_24"] += int(len(a2) < 24)
            for arm, k in (("A3", 10), ("A4", 24)):
                c = row[arm]["cert"]
                term[arm][c["termination"]] += 1
                status[arm][c["exact_scalar_topk"]] += 1
                w[f"{arm}_evaluated"] += c["evaluated"]
                w[f"{arm}_pruned"] += c["pruned"]
                w[f"{arm}_excluded"] += c["excluded"]
                per_query.append({"battery": battery, "query_id": row["query_id"], "arm": arm,
                                  "inventory": c["inventory_size"], "evaluated": c["evaluated"],
                                  "pruned": c["pruned"], "excluded": c["excluded"],
                                  "termination": c["termination"],
                                  "kth_exact_bits": c["kth_exact_bits"],
                                  "tie_boundary_evaluated": c["tie_boundary_evaluated"]})

    bound_out = {
        "schema": "fob_v4_01b.exhaustive_bound_checks/v1",
        "contract": "V4-01B-BC-02",
        "rule": "every structurally scored candidate satisfies final_score <= K * cs (zero violations permitted)",
        "arms": bound,
        "min_slack_definition": "min over audited candidates of K*cs - final_score (f64)",
    }
    parity_out = {
        "schema": "fob_v4_01b.scalar_parity/v1",
        "endpoint": "ordered exact scalar top-k identity (external id and f64 score bits) against A2 on the same admitted inventory",
        "per_battery": {b: dict(v) for b, v in parity.items()},
        "fixed_depth_vs_exhaustive": {b: dict(v) for b, v in fixed_vs_exh.items()},
        "historical_preservation": dict(hist),
        "reference_run": ref_path,
    }
    work_out = {
        "schema": "fob_v4_01b.competitive_results/v1",
        "per_battery_work": {b: dict(v) for b, v in work.items()},
        "terminations": {arm: dict(c) for arm, c in term.items()},
        "exact_scalar_topk_status": {arm: dict(c) for arm, c in status.items()},
        "per_query": per_query,
    }
    for name, obj in (("V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json", bound_out),
                      ("V4_01B_SCALAR_PARITY_V01.json", parity_out),
                      ("V4_01B_COMPETITIVE_RESULTS_V01.json", work_out)):
        with open(os.path.join(out_dir, name), "w", encoding="utf-8") as f:
            json.dump(obj, f, indent=1)
    print(json.dumps({"bound": bound, "parity": parity_out["per_battery"],
                      "fixed_vs_exh": parity_out["fixed_depth_vs_exhaustive"], "historical": dict(hist),
                      "terminations": work_out["terminations"], "status": work_out["exact_scalar_topk_status"],
                      "work": work_out["per_battery_work"]}, indent=1, default=str))


if __name__ == "__main__":
    main()
