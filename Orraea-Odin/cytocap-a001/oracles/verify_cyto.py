import json
import sys

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "C:/orraea-odin-target/cytocap-a001/cyto_results.json"
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)

    assert d["neg_clamps"] == 0, f"neg_clamps={d['neg_clamps']}"
    assert d["det_ok"] is True, "determinism failed"
    assert len(d["arms"]) == 7

    by_a = {r["arm"]: r for r in d["arms"]}
    for r in d["arms"]:
        assert 10.0 <= r["h5"] <= 15.0, f"H5 oracle leakage: {r}"
        # Honest total_comm accounting check
        assert abs(r["total_comm_ep"] - (r["wire_ep"] + r["myc_ep"] + r["cap_comm_ep"])) < 1.0

    # Verify M2 static ON_TOP actually bills CAP comm (fixing Green One's audit point!)
    assert by_a["M2_STATIC_ON_TOP_2CAP"]["cap_comm_ep"] > 1000.0
    # Verify M4 adaptive C_t uses LESS CAP comm than static M2 (prunes unneeded members!)
    assert by_a["M4_ADAPTIVE_CT_1CAP"]["cap_comm_ep"] < by_a["M2_STATIC_ON_TOP_2CAP"]["cap_comm_ep"]
    # Verify M6 actually performs autonomous mitosis when tissue conflicts!
    assert by_a["M6_LUZ_MITOSIS_CAP"]["mitosis_pct"] > 0.0, "M6 never divided!"

    print("CYTOCAP_A001_ORACLE_OK=True")

if __name__ == "__main__":
    main()
