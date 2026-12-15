import json, os

RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-mdf-1/raw"
KEYS = ["snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count", "inventory_fnv64", "inventory_len", "certificate_fnv64", "menu_fnv64"]


def load(name):
    return json.load(open(os.path.join(RAW, name)))


def rows(d):
    return {a["arm"]: a["counting_pass_rows"] for a in d["timing"]["arms"]}


def parity(base_name, other_name):
    A = rows(load(base_name))
    B = rows(load(other_name))
    n = 0
    mm = 0
    for arm in A:
        for x, y in zip(A[arm], B[arm]):
            for k in KEYS:
                n += 1
                mm += x[k] != y[k]
    return n, mm


def sum_mdf(name):
    d = load(name)
    tot = {}
    queries = 0
    for a in d["timing"]["arms"]:
        for r in a["counting_pass_rows"]:
            queries += 1
            m = r.get("mdf")
            if not m:
                continue
            for k, v in m.items():
                if isinstance(v, (int, float)) and k.endswith("_high"):
                    tot[k] = max(tot.get(k, 0), v)
                elif isinstance(v, (int, float)):
                    tot[k] = tot.get(k, 0) + v
                elif isinstance(v, list) and k == "shadow_examples":
                    tot.setdefault("shadow_examples", [])
                    if len(tot["shadow_examples"]) < 16:
                        tot["shadow_examples"] += v[: 16 - len(tot["shadow_examples"])]
    return tot, queries


def main():
    out = {}
    cases = [("continuous", "moderate"), ("continuous", "ubiquitous"), ("continuous", "mixed"), ("continuous", "rare"),
             ("tiered", "moderate"), ("tiered", "ubiquitous"), ("tiered", "mixed"), ("tiered", "rare"),
             ("continuous", "100k")]
    for adm, reg in cases:
        if reg == "100k":
            base = f"par_100k_mixed_{adm}_mdf0.json"
            suffix = {"mdf1": "mdf1", "mdfs": "mdfs", "mdfdef": "mdfdef", "cnt0": "mdfcnt0", "cnt1": "mdfcnt1"}
            prefix = "par_100k_mixed_" + adm
        else:
            base = f"par_{reg}_{adm}_mdf0.json"
            suffix = {"mdf1": "mdf1", "mdfs": "mdfs", "mdfdef": "mdfdef", "cnt0": "mdfcnt0", "cnt1": "mdfcnt1"}
            prefix = f"par_{reg}_{adm}"
        entry = {"admission": adm, "population": reg, "parity": {}}
        for tag in ["mdf1", "mdfs", "mdfdef"]:
            n, mm = parity(base, f"{prefix}_{suffix[tag]}.json")
            entry["parity"][tag] = {"fields": n, "mismatches": mm}
        shadow, q = sum_mdf(f"{prefix}_mdfs.json")
        entry["shadow_mdfs"] = {k: shadow.get(k, 0) for k in ["shadow_docs_checked", "shadow_no_winner_docs", "shadow_int_mismatch", "shadow_ratio_mismatch"]}
        dfd, _ = sum_mdf(f"{prefix}_mdfdef.json")
        entry["shadow_defect_control"] = {k: dfd.get(k, 0) for k in ["shadow_docs_checked", "shadow_int_mismatch", "shadow_ratio_mismatch"]}
        ex = dfd.get("shadow_examples", [])
        entry["shadow_defect_control"]["examples_folded_below_historical"] = sum(1 for _, h, f in ex if f < h)
        entry["shadow_defect_control"]["examples_folded_above_historical"] = sum(1 for _, h, f in ex if f > h)
        hist, _ = sum_mdf(f"{prefix}_mdfcnt0.json")
        fold, _ = sum_mdf(f"{prefix}_mdfcnt1.json")
        entry["historical_work_mdfcnt0"] = {k: hist.get(k, 0) for k in ["hist_calls", "hist_slots_examined", "hist_nonnone_slots", "hist_df_lookups", "elig_historical_calls"]}
        entry["fold_work_mdfcnt1"] = {k: fold.get(k, 0) for k in ["fold_group_insertions", "fold_df_lookups", "fold_min_updates", "fold_doc_inits", "elig_authoritative_calls", "fold_winners_on_docs_without_mindf_test", "mindf_test_docs", "fold_group_list_high"]}
        out[f"{adm}_{reg}"] = entry
    json.dump(out, open(os.path.join(RAW, "..", "mdf_parity_work_summary.json"), "w"), indent=1)
    for k, e in out.items():
        print(k, e["parity"], e["shadow_mdfs"])
        print("   defect", e["shadow_defect_control"])
        print("   hist", e["historical_work_mdfcnt0"])
        print("   fold", e["fold_work_mdfcnt1"])


if __name__ == "__main__":
    main()
