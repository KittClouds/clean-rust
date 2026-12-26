import json
import sys

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "C:/orraea-odin-target/heph-mycelium-spaghetti-a001/hms1_results.json"
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)

    assert d["neg_clamps"] == 0, f"neg_clamps={d['neg_clamps']}"
    assert d["det_ok"] is True, "determinism failed"
    assert len(d["rows"]) == 20

    by_key = {(r["cfg"], r["arch"]): r for r in d["rows"]}

    for cfg in ("C0_CRYSTAL", "C1_STORM"):
        # Zero oracle leakage on H5 white noise (~12.5%)
        for r in d["rows"]:
            if r["cfg"] == cfg:
                assert 10.5 <= r["h5"] <= 14.5, f"H5 leakage: {r}"

        # Negative control: Frozen cold gel (K=4) must produce 0 mycelial deliveries and 0 carving, matching A1_ISOLATED_0W!
        a1 = by_key[(cfg, "A1_ISOLATED_0W")]
        a4 = by_key[(cfg, "A4_0W_FROZEN_GEL")]
        assert a4["myc_deliv_ep"] == 0.0 and a4["myc_carve_ep"] == 0.0, f"Frozen gel leaked: {a4}"
        assert abs(a4["all14"] - a1["all14"]) < 1e-4, f"Frozen gel != isolated: {a4['all14']} vs {a1['all14']}"

        # Living mycelium MUST actually carve conduits and deliver waves between non-touching islands!
        a5 = by_key[(cfg, "A5_0W_PURE_MYCELIUM")]
        assert a5["wire_hops_ep"] == 0.0
        assert a5["myc_carve_ep"] > 100.0, f"Living mycelium did not carve: {a5}"
        assert a5["myc_deliv_ep"] > 10.0, f"Living mycelium did not deliver waves: {a5}"

        # Wire hop accounting exactness
        assert by_key[(cfg, "A2_SPARSE_1W_ONLY")]["wire_hops_ep"] == 128.0
        assert by_key[(cfg, "A3_SPARSE_2W_ONLY")]["wire_hops_ep"] == 256.0
        assert by_key[(cfg, "A6_1W_PLUS_MYCELIUM")]["wire_hops_ep"] == 128.0
        assert by_key[(cfg, "A7_2W_PLUS_MYCELIUM")]["wire_hops_ep"] == 256.0
        assert by_key[(cfg, "A8_RAND_1W_SPAG_MYC")]["wire_hops_ep"] == 128.0
        assert by_key[(cfg, "A9_RAND_2W_SPAG_MYC")]["wire_hops_ep"] == 256.0

    print("HMS1_ORACLE_OK=True")

if __name__ == "__main__":
    main()
