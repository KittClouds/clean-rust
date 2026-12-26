import json
import sys

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "C:/orraea-odin-target/mycelium-ncap-symbio-a001/mns1_results.json"
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)

    assert d["neg_clamps"] == 0, f"neg_clamps={d['neg_clamps']}"
    assert d["det_ok"] is True, "determinism failed"
    assert len(d["rows"]) == 18

    for r in d["rows"]:
        assert 10.0 <= r["h5"] <= 15.0, f"H5 oracle leakage: {r}"

    by_c = {r["cfg"]: r for r in d["rows"]}
    # Verify CAP hubs actually absorbed and Symbio actually fused
    assert by_c["C02_HUB_1CAP_1W"]["cap_ep"] > 10.0
    assert by_c["C14_HUB_1CAP_1W_SYMBIO"]["sym_ep"] > 10.0
    assert by_c["C17_PERP_2CAP_2W_SYMBIO"]["cap_ep"] > 10.0 and by_c["C17_PERP_2CAP_2W_SYMBIO"]["sym_ep"] > 10.0

    # Verify Perpendicular CAP actually fixes the H6 variable-lag penalty vs C01_CTRL_MYC_ONLY_1W!
    assert by_c["C11_PERP_1CAP_1W"]["h6"] > by_c["C01_CTRL_MYC_ONLY_1W"]["h6"], "Perpendicular CAP did not lift H6!"

    print("MNS1_ORACLE_OK=True")

if __name__ == "__main__":
    main()
