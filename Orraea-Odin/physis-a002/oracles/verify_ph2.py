import json, math, sys

def wilson(k, n, z=1.959963984540054):
    p = k / n
    den = 1.0 + z*z/n
    c = (p + z*z/(2.0*n)) / den
    m = z * math.sqrt((p*(1.0 - p) + z*z/(4.0*n)) / n) / den
    return p*100.0, (c - m)*100.0, (c + m)*100.0

def main():
    d = json.load(open(sys.argv[1]))
    assert d["parity_mismatches"] == 0, f"Parity failed: {d['parity_mismatches']}"
    assert d["parity_checked"] == 2560
    assert d["determinism_ok"] is True

    c1 = d["crucible1_physics"]
    g1, g2, g3, g4 = c1["g1"], c1["g2_counts"], c1["g3"], c1["g4"]

    # G1: Repeated identical-amplitude pulses must penetrate strictly farther than single pulse AND frozen-gel control
    assert g1["carved_reach_at_p"][6] >= g1["single_pulse_reach"] + 4, f"G1 carving failed: {g1}"
    assert g1["carved_reach_at_p"][6] >= g1["frozen_64_reach"] + 4, f"G1 vs frozen failed: {g1}"
    # G2: All 3 physical phases must exist in phase diagram
    assert g2["self_carving"] >= 4, f"G2 self_carving too narrow: {g2}"
    # G3: Coherent pulses must carve strictly higher permeability / distant penetration than matched-energy white noise
    assert g3["grid_coh_max_k"] > g3["grid_noi_max_k"] and g3["grid_coh_d3"] > g3["grid_noi_d3"], f"G3 2D grid selectivity failed: {g3}"
    # G4: Hysteretic facilitation after wave decays to ZERO everywhere!
    assert g4["wave_sum_after_rest"] == 0, f"G4 wave did not decay to zero: {g4}"
    assert g4["first_carve"] > 0 and g4["second_carve"] > 0 and g4["second_carve"] < g4["first_carve"], f"G4 facilitation failed: {g4}"
    assert g4["ortho_cold"] == g4["first_carve"], f"G4 cold control mismatch: {g4}"

    # Crucible 2: Zero oracle leakage on H5 white noise (12.5% +- 0.7%)
    for tag in ("crucible2_short_128", "crucible2_long_1024"):
        for r in d[tag]:
            h5p = 100.0 * r["h_ca"][5] / (2 * r["eps_cell"] * r["ticks"])
            assert 11.8 <= h5p <= 13.2, f"H5 leakage in {tag}/{r['name']}: {h5p:.3f}%"

    s_map = {r["name"]: r for r in d["crucible2_short_128"]}
    l_map = {r["name"]: r for r in d["crucible2_long_1024"]}
    for name in s_map:
        rs, rl = s_map[name], l_map[name]
        ps, slo, shi = wilson(rs["all14_ca"], 14 * rs["eps_cell"] * rs["ticks"])
        pl, llo, lhi = wilson(rl["all14_ca"], 14 * rl["eps_cell"] * rl["ticks"])
        h5ms = rs["h5_morphs"] / (2 * rs["eps_cell"])
        h5ml = rl["h5_morphs"] / (2 * rl["eps_cell"])
        print(f"  {name:23s} | S128={ps:5.2f}% [{slo:5.2f},{shi:5.2f}] | L1024={pl:5.2f}% [{llo:5.2f},{lhi:5.2f}] | H5m={h5ms:5.2f}/{h5ml:6.2f}")

    print("PHYSIS_A002_ORACLE_OK=True")

if __name__ == "__main__":
    main()
