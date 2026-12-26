"""Spaghetti-at-the-Wall Geometry & Layout Analyzer for HEPH-SPAGHETTI-FANO-A001."""
import json
import os
import sys

G = ["G0_CHAIN_7", "G1_RING_7", "G2_STAR_HUB", "G3_FANO_CYC", "G4_FANO_BI28", "G5_FANO_PR10", "G6_SERPENT_7", "G7_BUS_K7"]
P = ["P0_SYMBIO_HOM", "P1_GW+CHRONO", "P2_PHANT+SPEC", "P3_PRISM+NTT", "P4_PAL+CBWA", "P5_FULL_SOUP"]
M = ["M0_UNWT", "M1_QUORUM"]

def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\heph-spaghetti-fano-a001"
    d = json.load(open(os.path.join(out_dir, "spaghetti_fano_results.json"), encoding="utf-8"))
    assert d["num_cells"] == 1536 and d["parity_mm"] == 0
    denom = 2048.0 * 128.0
    eps = 2048.0
    g = {(r["g"], r["p"], r["m"], r["e"], r["h"]): r for r in d["cells"]}
    avg = lambda xs: sum(xs) / len(xs)
    nn = [0, 1, 2, 3, 4, 6, 7]

    prof = {}
    for gi in range(8):
        for pi in range(6):
            for mi in range(2):
                hc = [100.0 * g[(gi, pi, mi, 0, h)]["ca"] / denom for h in range(8)]
                hn = [100.0 * g[(gi, pi, mi, 1, h)]["ca"] / denom for h in range(8)]
                c7 = avg([hc[h] for h in nn]); n7 = avg([hn[h] for h in nn])
                a14 = 0.5 * (c7 + n7)
                ops = sum(g[(gi, pi, mi, e, h)]["ops"] for e in range(2) for h in nn) / (14.0 * eps)
                hops = g[(gi, pi, mi, 0, 0)]["hops"] / eps
                h5sw = g[(gi, pi, mi, 0, 5)]["sw"] / eps
                prof[(gi, pi, mi)] = {"a14": a14, "c7": c7, "n7": n7, "hc": hc, "ops": ops, "hops": hops, "h5sw": h5sw}

    print("=== GEOMETRY RANKING (Mean All-14 across all 6 Pantheon Loadouts x M1 Quorum) ===")
    for gi in sorted(range(8), key=lambda x: -avg([prof[(x, pi, 1)]["a14"] for pi in range(6)])):
        a14 = avg([prof[(gi, pi, 1)]["a14"] for pi in range(6)])
        soup = prof[(gi, 5, 1)]["a14"]
        hops = prof[(gi, 5, 1)]["hops"]
        print(f"  {G[gi]:13s} | mean_all14={a14:5.2f}% | P5_FULL_SOUP={soup:5.2f}% | hops/ep={hops:6.0f}")

    print("\n=== LOADOUT RANKING (Mean All-14 across all 8 Geometries x M1 Quorum) ===")
    for pi in sorted(range(6), key=lambda x: -avg([prof[(gi, x, 1)]["a14"] for gi in range(8)])):
        a14 = avg([prof[(gi, pi, 1)]["a14"] for gi in range(8)])
        h3 = avg([prof[(gi, pi, 1)]["hc"][3] for gi in range(8)])
        h4 = avg([prof[(gi, pi, 1)]["hc"][4] for gi in range(8)])
        h6 = avg([prof[(gi, pi, 1)]["hc"][6] for gi in range(8)])
        h7 = avg([prof[(gi, pi, 1)]["hc"][7] for gi in range(8)])
        print(f"  {P[pi]:14s} | mean_all14={a14:5.2f}% | H3={h3:5.1f} H4={h4:5.1f} H6={h6:5.1f} H7={h7:5.1f}")

    print("\n=== TOP 10 SPAGHETTI THAT STUCK TO THE WALL (All-14) ===")
    top = sorted(prof.items(), key=lambda kv: -kv[1]["a14"])
    for (gi, pi, mi), m in top[:10]:
        print(f"  {G[gi]:13s} | {P[pi]:14s} | {M[mi]:9s} | all14={m['a14']:5.2f}% (c7={m['c7']:5.2f}%, n7={m['n7']:5.2f}%) | H3={m['hc'][3]:5.1f} H4={m['hc'][4]:5.1f} H6={m['hc'][6]:5.1f} H7={m['hc'][7]:5.1f} | ops={m['ops']:7.0f} hops={m['hops']:5.0f}")

    print("\nSPAGHETTI_ORACLE_OK=True")

if __name__ == "__main__":
    main()
