import json, os

RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-dfg-1/raw"
KEYS = ["snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count", "inventory_fnv64", "inventory_len", "certificate_fnv64", "menu_fnv64"]
POPS = ["r23", "s01", "longprose", "scale10k_moderate", "scale10k_ubiquitous", "scale10k_mixed", "scale10k_rare"]


def load(name):
    p = os.path.join(RAW, name)
    return json.load(open(p)) if os.path.exists(p) else None


def rows(d):
    return {a["arm"]: a["counting_pass_rows"] for a in d["timing"]["arms"]}


def parity(a_name, b_name):
    A = load(a_name)
    B = load(b_name)
    if A is None or B is None:
        return None
    RA, RB = rows(A), rows(B)
    n = 0
    mm = 0
    for arm in RA:
        for x, y in zip(RA[arm], RB[arm]):
            for k in KEYS:
                n += 1
                mm += x[k] != y[k]
    return {"fields": n, "mismatches": mm}


def sum_counter(d, key):
    tot = 0
    for a in d["timing"]["arms"]:
        for r in a["counting_pass_rows"]:
            m = r.get("dfg")
            if m:
                tot += m.get(key, 0)
    return tot


def examples(d):
    ex = []
    for a in d["timing"]["arms"]:
        for r in a["counting_pass_rows"]:
            m = r.get("dfg")
            if m:
                ex += m.get("shadow_examples", [])
    return ex


def main():
    out = {"shadow_gate": {}, "defect_controls": {}, "authoritative_parity": {}, "work_counters": {}}
    pops_all = []
    for adm in ["continuous", "tiered"]:
        for pop in POPS:
            pops_all.append((adm, pop))
    pops_all.append(("continuous", "scale100k_mixed"))
    for adm, pop in pops_all:
        key = f"{adm}_{pop}"
        s = load(f"d_{pop}_{adm}_dfgs.json")
        if s is None:
            continue
        ks = {
            "docs_checked": sum_counter(s, "shadow_docs_checked"),
            "nowinner_docs": sum_counter(s, "shadow_nowinner_docs"),
            "hist_pass_docs": sum_counter(s, "shadow_hist_pass_docs"),
            "dfg1a_mismatch": sum_counter(s, "shadow_a1_mismatch"),
            "dfg1b_mismatch": sum_counter(s, "shadow_b1_mismatch"),
            "callsite_checked": sum_counter(s, "shadow_callsite_checked"),
            "callsite_mismatch": sum_counter(s, "shadow_callsite_mismatch"),
            "nonfinite_docs": sum_counter(s, "shadow_nonfinite_docs"),
        }
        out["shadow_gate"][key] = ks
        # defect controls
        ds = load(f"d_{pop}_{adm}_dfgdstrict.json")
        dm = load(f"d_{pop}_{adm}_dfgdmixed.json")
        out["defect_controls"][key] = {
            "strict_dfg1a_mismatch": sum_counter(ds, "shadow_a1_mismatch") if ds else None,
            "strict_dfg1b_mismatch": sum_counter(ds, "shadow_b1_mismatch") if ds else None,
            "strict_callsite_mismatch": sum_counter(ds, "shadow_callsite_mismatch") if ds else None,
            "mixed_dfg1a_mismatch": sum_counter(dm, "shadow_a1_mismatch") if dm else None,
            "mixed_dfg1b_mismatch": sum_counter(dm, "shadow_b1_mismatch") if dm else None,
            "mixed_callsite_mismatch": sum_counter(dm, "shadow_callsite_mismatch") if dm else None,
            "strict_examples": examples(ds)[:4] if ds else [],
            "mixed_examples": examples(dm)[:4] if dm else [],
        }
        # authoritative parity against DFG-0
        out["authoritative_parity"][key] = {
            "dfg1a_vs_dfg0": parity(f"d_{pop}_{adm}_dfg0.json", f"d_{pop}_{adm}_dfg1a.json"),
            "dfg1b_vs_dfg0": parity(f"d_{pop}_{adm}_dfg0.json", f"d_{pop}_{adm}_dfg1b.json"),
            "shadow_vs_dfg0": parity(f"d_{pop}_{adm}_dfg0.json", f"d_{pop}_{adm}_dfgs.json"),
        }
        if adm == "continuous":
            ch = {}
            for b in ["dfg0cnt", "dfg1acnt", "dfg1bcnt"]:
                d = load(f"d_{pop}_{adm}_{b}.json")
                if d is None:
                    continue
                ch[b] = {k: sum_counter(d, k) for k in [
                    "hist_calls", "hist_slots_examined", "hist_nonnone_slots", "hist_df_lookups",
                    "a1_calls", "a1_slots_examined", "a1_nonnone_slots", "a1_df_lookups", "a1_early_exits", "a1_full_scans",
                    "prep_queries", "prep_df_lookups", "prep_allrare_groups", "prep_nonerare_groups", "prep_mixed_groups",
                    "b1_calls", "b1_allrare_slots_examined", "b1_allrare_occupied", "b1_mixed_slots_examined",
                    "b1_mixed_nonnone", "b1_mixed_df_lookups", "b1_nonerare_slots_avoided", "b1_early_exits", "b1_full_scans",
                    "fallback_calls"]}
            out["work_counters"][key] = ch
    json.dump(out, open(os.path.join(RAW, "..", "dfg_analysis.json"), "w"), indent=1)
    # console summary
    for k, v in out["shadow_gate"].items():
        print(k, v)
    print("--- defect")
    for k, v in out["defect_controls"].items():
        print(k, {x: y for x, y in v.items() if not x.endswith("examples")})
    print("--- authoritative parity")
    for k, v in out["authoritative_parity"].items():
        print(k, {a: (b["mismatches"], b["fields"]) if b else None for a, b in v.items()})


if __name__ == "__main__":
    main()
