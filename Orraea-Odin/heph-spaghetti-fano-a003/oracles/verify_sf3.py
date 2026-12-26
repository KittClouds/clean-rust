"""Snake Order + Surgical Fix Analyzer for HEPH-SPAGHETTI-FANO-A003."""
import json, os, sys

O = ["O0_RAW_A001", "O1_PAL_HEAD", "O2_WV_HEAD_MEM_TAIL", "O3_MEM_HEAD_WV_TAIL", "O4_LAG_FIRST_SNAKE", "O5_TWIN_CHORD_OPT"]
G = ["G0_DUAL_CHORD", "G1_FDBK_CHAIN"]
F = ["F0_BASE", "F1_BR_LIQ", "F2_WV_BCAST", "F3_ALL_SURG"]

def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\heph-spaghetti-fano-a003"
    d = json.load(open(os.path.join(out_dir, "sf3_results.json"), encoding="utf-8"))
    assert d["num_cells"] == 768 and d["parity_mm"] == 0
    denom = 4096.0 * 128.0; eps = 4096.0; nn = [0,1,2,3,4,6,7]
    g = {(x["o"], x["g"], x["f"], x["e"], x["h"]): x for x in d["cells"]}
    avg = lambda xs: sum(xs) / len(xs)

    def stat(oi, gi, fi):
        hc = [100.0 * g[(oi, gi, fi, 0, h)]["ca"] / denom for h in range(8)]
        hn = [100.0 * g[(oi, gi, fi, 1, h)]["ca"] / denom for h in range(8)]
        c7 = avg([hc[h] for h in nn]); n7 = avg([hn[h] for h in nn])
        ops = sum(g[(oi, gi, fi, e, h)]["ops"] for e in range(2) for h in nn) / (14.0 * eps)
        h5ops = g[(oi, gi, fi, 0, 5)]["ops"] / eps
        hops = g[(oi, gi, fi, 0, 0)]["hops"] / eps
        return {"a14": 0.5*(c7+n7), "c7": c7, "n7": n7, "hc": hc, "hn": hn, "ops": ops, "h5ops": h5ops, "hops": hops}

    print("=== SNAKE ORDER RANKING (Mean All-14 across F3_ALL_SURG x Both Geometries) ===")
    for oi in sorted(range(6), key=lambda x: -avg([stat(x, gi, 3)["a14"] for gi in range(2)])):
        a14 = avg([stat(oi, gi, 3)["a14"] for gi in range(2)])
        n20 = avg([stat(oi, gi, 3)["n7"] for gi in range(2)])
        h5o = avg([stat(oi, gi, 3)["h5ops"] for gi in range(2)])
        h7n = avg([stat(oi, gi, 3)["hn"][7] for gi in range(2)])
        print(f"  {O[oi]:20s} | all14={a14:5.2f}% | n20={n20:5.2f}% | H7_n20={h7n:5.2f}% | H5_ops={h5o:6.0f}")

    print("\n=== SURGICAL FIX STACK MAIN EFFECTS (Mean across all 6 Orders x 2 Geoms) ===")
    for fi in range(4):
        a14 = avg([stat(oi, gi, fi)["a14"] for oi in range(6) for gi in range(2)])
        n20 = avg([stat(oi, gi, fi)["n7"] for oi in range(6) for gi in range(2)])
        h7n = avg([stat(oi, gi, fi)["hn"][7] for oi in range(6) for gi in range(2)])
        h5o = avg([stat(oi, gi, fi)["h5ops"] for oi in range(6) for gi in range(2)])
        print(f"  {F[fi]:12s} | all14={a14:5.2f}% | n20={n20:5.2f}% | H7_n20={h7n:5.2f}% | H5_ops={h5o:6.0f}")

    print("\n=== TOP 10 SNAKE CONFIGS OVERALL ===")
    rows = [(stat(oi,gi,fi)["a14"], oi, gi, fi, stat(oi,gi,fi)) for oi in range(6) for gi in range(2) for fi in range(4)]
    for a14, oi, gi, fi, m in sorted(rows, reverse=True)[:10]:
        print(f"  {O[oi]:20s} | {G[gi]:13s} | {F[fi]:11s} | all14={a14:5.2f}% (c7={m['c7']:5.2f}%, n20={m['n7']:5.2f}%) | H4={m['hc'][4]:4.1f} H6={m['hc'][6]:4.1f} H7={m['hc'][7]:4.1f}(n20={m['hn'][7]:4.1f}) | H5ops={m['h5ops']:5.0f}")
    print("SF3_ORACLE_OK=True")

if __name__ == "__main__":
    main()
