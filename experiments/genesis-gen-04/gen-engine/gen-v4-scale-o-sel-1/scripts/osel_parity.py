import json, sys
def load_rows(path):
    d = json.load(open(path))
    out = {}
    for a in d["timing"]["arms"]:
        out[a["arm"]] = a["counting_pass_rows"]
    return d, out
def compare(ref_path, new_path):
    dr, r = load_rows(ref_path)
    dn, n = load_rows(new_path)
    keys = ["snapshot_fnv64","packed_fnv64","menu_len","candidate_count","inventory_fnv64","inventory_len","certificate_fnv64"]
    checked = 0; mism = []
    assert dr["input"]["passage_digest_fnv64"] == dn["input"]["passage_digest_fnv64"]
    for arm in r:
        assert len(r[arm]) == len(n[arm]), arm
        for qi, (x, y) in enumerate(zip(r[arm], n[arm])):
            for k in keys:
                checked += 1
                if x[k] != y[k]:
                    mism.append((arm, qi, k, x[k], y[k]))
    return checked, mism, dn["input"]["queries"], sorted(r)
if __name__ == "__main__":
    pops = sys.argv[1:]
    total = 0
    for p in pops:
        c, m, nq, arms = compare(f"{p}_sel0.json", f"{p}_sel1.json")
        total += c
        print(f"{p}: arms={len(arms)} queries={nq} fields_checked={c} mismatches={len(m)}")
        for x in m[:5]: print("   ", x)
    print("TOTAL checked", total)
