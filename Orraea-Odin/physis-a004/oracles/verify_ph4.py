import json, sys

def main():
    d = json.load(open(sys.argv[1]))
    assert d["determinism_ok"] is True
    assert d["neg_clamps"] == 0, f"Non-monotone clamp: {d['neg_clamps']}"
    assert d["mirror_exact_ok"] is True, "Transpose mirror A->B vs B->A failed!"

    # Enforce wave_sum == 0 at EVERY handoff (between A and B, and before probing)
    for k in ("cold", "a_only_fresh", "a_only_aged", "b_only", "a_then_b", "b_then_a"):
        assert d[k]["wmid"] == 0 and d[k]["wend"] == 0, f"Active wave leak in {k}: {d[k]}"

    inter = d["interactions"]
    ab, aa, bo, co = d["a_then_b"], d["a_only_aged"], d["b_only"], d["cold"]

    # 1. Super-additive diagonal arrival unlock (strictly fewer pulses than COLD, A_aged, AND B_only!)
    assert ab["diag_p"] < co["diag_p"] and ab["diag_p"] < aa["diag_p"] and ab["diag_p"] < bo["diag_p"], \
        f"Diagonal arrival unlock failed: AB={ab['diag_p']} COLD={co['diag_p']} A_aged={aa['diag_p']} B={bo['diag_p']}"
    diag_lat_iab = (co["diag_p"] - ab["diag_p"]) - (co["diag_p"] - aa["diag_p"]) - (co["diag_p"] - bo["diag_p"])
    assert diag_lat_iab > 0 and inter["diag_iab"] > 0

    # 2. Ghost-relay L-turn arrival unlock (strictly fewer pulses than COLD, A_aged, AND B_only!)
    assert ab["lt_ab_p"] < co["lt_ab_p"] and ab["lt_ab_p"] < aa["lt_ab_p"] and ab["lt_ab_p"] < bo["lt_ab_p"], \
        f"L-turn arrival unlock failed: AB={ab['lt_ab_p']} COLD={co['lt_ab_p']} A_aged={aa['lt_ab_p']} B={bo['lt_ab_p']}"
    lturn_lat_iab = (co["lt_ab_p"] - ab["lt_ab_p"]) - (co["lt_ab_p"] - aa["lt_ab_p"]) - (co["lt_ab_p"] - bo["lt_ab_p"])
    assert lturn_lat_iab > 0 and inter["lturn_iab"] > 0

    # 3. Intersection power-splitting tax confirmed (opening B taxes straight-H peak & straight-V latency 2p->3p!)
    assert inter["straight_split"] < 0 and ab["sv_p"] > bo["sv_p"]

    # 4. Order non-commutativity & Ghost Refraction (B's wave physically refreshes A's dead horizontal scar!)
    assert inter["order_l1"] > 0 and inter["refract_l1"] > 0 and inter["refract_excess_kh"] > 0

    print("PHYSIS_A004_COLLISIO_VERIFIED!")
    print(f"  [1] Diagonal (2,2)->(4,4) latency: COLD={co['diag_p']}p A_aged={aa['diag_p']}p B_only={bo['diag_p']}p -> A->B={ab['diag_p']}p (super-additive I_AB={diag_lat_iab:+d}p, peak I_AB={inter['diag_iab']:+d})")
    print(f"  [2] L-Turn   (2,1)->(4,3) latency: COLD={co['lt_ab_p']}p A_aged={aa['lt_ab_p']}p B_only={bo['lt_ab_p']}p -> A->B={ab['lt_ab_p']}p (super-additive I_AB={lturn_lat_iab:+d}p, peak I_AB={inter['lturn_iab']:+d})")
    print(f"  [3] Power-Splitting Tax:           STR_V B_only={bo['sv_p']}p -> A->B={ab['sv_p']}p | STR_H peak A_aged={aa['sh_u']} -> A->B={ab['sh_u']} (delta={inter['straight_split']:+d})")
    print(f"  [4] Non-Commutativity & Refrac:    ||K(AB)-K(BA)||_1={inter['order_l1']} | Refract L1={inter['refract_l1']} | Ghost Refresh excess_kh={inter['refract_excess_kh']:+d}")
    print("PHYSIS_A004_ORACLE_OK=True")

if __name__ == "__main__":
    main()
