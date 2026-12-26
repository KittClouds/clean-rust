import json, math, sys

def wilson(k, n, z=1.959963984540054):
    p = k / n
    den = 1.0 + z*z/n
    c = (p + z*z/(2.0*n)) / den
    m = z * math.sqrt((p*(1.0 - p) + z*z/(4.0*n)) / n) / den
    return p*100.0, (c - m)*100.0, (c + m)*100.0

def acc14(row):
    return wilson(row["all14_ca"], 14 * row["eps_cell"] * row["ticks"])

def main():
    d = json.load(open(sys.argv[1]))
    assert d["parity_mismatches"] == 0, f"Parity failed: {d['parity_mismatches']}"
    assert d["parity_checked"] == 5120, f"Unexpected parity count: {d['parity_checked']}"
    assert d["determinism_ok"] is True, "Dual-pass determinism failed!"

    s128 = {r["name"]: r for r in d["heldout_short_128"]}
    l1024 = {r["name"]: r for r in d["heldout_long_1024"]}

    # Verify zero ground-truth leakage on H5 white noise (~12.5% theoretical ceiling)
    for tag, tbl in [("S128", s128), ("L1024", l1024)]:
        for name, r in tbl.items():
            h5_p = 100.0 * r["h_ca"][5] / (2 * r["eps_cell"] * r["ticks"])
            assert 11.8 <= h5_p <= 13.2, f"H5 leakage suspected in {tag}/{name}: {h5_p:.3f}%"

    # Verify A001 anchor reproduction on held-out S128 (~79.97% +- 0.5%)
    a001_s, a001_lo, a001_hi = acc14(s128["A001_EXACT_A4"])
    assert 79.3 <= a001_s <= 80.7, f"A001 anchor drift: {a001_s:.2f}%"

    # Track A (strictly matched-brick brick=0) best vs A001 anchor
    trk_a_s = max((acc14(s128[f"CHAMP_A{k}_BRK0"])[0], f"CHAMP_A{k}_BRK0") for k in range(1, 6))
    trk_b_s = max((acc14(s128[f"CHAMP_B{k}_FULL"])[0], f"CHAMP_B{k}_FULL") for k in range(1, 6))
    trk_a_l = max((acc14(l1024[f"CHAMP_A{k}_BRK0"])[0], f"CHAMP_A{k}_BRK0") for k in range(1, 6))
    trk_b_l = max((acc14(l1024[f"CHAMP_B{k}_FULL"])[0], f"CHAMP_B{k}_FULL") for k in range(1, 6))
    a001_l, _, _ = acc14(l1024["A001_EXACT_A4"])

    print(f"PARITY: 0 / {d['parity_checked']} | DETERMINISM: {d['determinism_ok']} (S={d['short_root']} L={d['long_root']})")
    print(f"A001_INCUMBENT: S128={a001_s:.2f}% [{a001_lo:.2f},{a001_hi:.2f}] | L1024={a001_l:.2f}%")
    print(f"TRACK_A (MATCHED BRICK=0): S128={trk_a_s[0]:.2f}% ({trk_a_s[1]}, {trk_a_s[0]-a001_s:+.2f} pp) | L1024={trk_a_l[0]:.2f}% ({trk_a_l[1]}, {trk_a_l[0]-a001_l:+.2f} pp)")
    print(f"TRACK_B (FULL SPAGHETTI):  S128={trk_b_s[0]:.2f}% ({trk_b_s[1]}, {trk_b_s[0]-a001_s:+.2f} pp) | L1024={trk_b_l[0]:.2f}% ({trk_b_l[1]}, {trk_b_l[0]-a001_l:+.2f} pp)")

    # Verify Track A beats A001 incumbent on held-out test seeds
    assert trk_a_s[0] > a001_s + 0.5, f"Track A did not clearly beat A001 on S128: {trk_a_s[0]:.2f}% vs {a001_s:.2f}%"
    assert trk_b_s[0] >= trk_a_s[0] - 0.5, f"Track B sanity failed: {trk_b_s[0]:.2f}%"

    print("PROTEUS_A002_ORACLE_OK=True")

if __name__ == "__main__":
    main()
