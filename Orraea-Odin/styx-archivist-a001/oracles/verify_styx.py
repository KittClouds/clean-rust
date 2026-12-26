import json
import sys

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "C:/orraea-odin-target/styx-archivist-a001/styx_results.json"
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)

    assert d["det_ok"] is True, "determinism failed"
    sa = d["scen_a"]
    assert sa["fm_exact"] == 8 and sa["fm_ambig"] == 0, f"Scen A failed: {sa}"
    assert sa["ent_prot"] == 4 and sa["ent_decoh"] == 4, f"Scen A Entropia split failed: {sa}"
    assert sa["ak_skip"] == 4 and sa["ak_rep"] == 4, f"Scen A AK gating failed: {sa}"
    assert sa["gated_ak_ops"] * 2 == sa["blind_ak_ops"], f"Scen A ops savings unexpected: {sa}"
    assert sa["fiber_uniq"] == 1 and sa["fiber_open"] == 1 and sa["minimax_d"] >= 1, f"Scen A fiber failed: {sa}"
    assert sa["hepar_tier"] == "Pin_Active", f"Scen A HEPAR tier != Pin_Active: {sa}"

    sb = d["scen_b"]
    assert sb["fm_exact"] == 6 and sb["fm_ambig"] == 0b11, f"Scen B ambiguity witness failed: {sb}"
    assert sb["blind_waste"] == 2 and sb["gated_waste"] == 0, f"Scen B waste check failed: {sb}"
    assert sb["hepar_tier"] == "Archive_Recipe", f"Scen B HEPAR tier != Archive_Recipe: {sb}"

    sc = d["scen_c"]
    assert sc["fm_exact"] == 0 and sc["hall_L"] == 0b111 and sc["hall_R"] == 0b11, f"Scen C Hall witness failed: {sc}"
    assert sc["blind_waste"] == 8 and sc["gated_waste"] == 0, f"Scen C waste check failed: {sc}"
    assert sc["hepar_tier"] == "Recycle", f"Scen C HEPAR tier != Recycle: {sc}"

    sw = d["sweep_64"]
    assert sw["exact_pairs"] == 32 * 8 + 16 * 6, f"Sweep exact pairs mismatch: {sw}"
    assert sw["ambig_caught"] == 16 and sw["hall_caught"] == 16, f"Sweep witness recall failed: {sw}"
    assert sw["ak_ops_saved"] > 0 and sw["gated_waste"] == 0 and sw["blind_waste"] == 16 * 2 + 16 * 8, f"Sweep economics failed: {sw}"

    print("STYX_ARCHIVIST_A001_ORACLE_OK=True")

if __name__ == "__main__":
    main()
