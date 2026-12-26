"""Seed-vs-Reinforced Analyzer for HEPH-SPAGHETTI-FANO-A002."""
import json, os, sys

S = ["S0_STAR_HUB", "S1_RING_7", "S2_FANO_BI28", "S3_SERPENT_7", "S4_CHAIN_7", "S5_BUS_K7"]
R = ["R0_RAW_SEED", "R1_WIRE_PATCH", "R2_ORG+FUSE+TR", "R3_FULL_REINF"]

def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\heph-spaghetti-fano-a002"
    d = json.load(open(os.path.join(out_dir, "sf2_results.json"), encoding="utf-8"))
    assert d["num_cells"] == 384 and d["parity_mm"] == 0
    denom = 4096.0 * 128.0; eps = 4096.0; nn = [0,1,2,3,4,6,7]
    g = {(x["s"], x["r"], x["e"], x["h"]): x for x in d["cells"]}
    avg = lambda xs: sum(xs) / len(xs)

    def stat(si, ri):
        hc = [100.0 * g[(si, ri, 0, h)]["ca"] / denom for h in range(8)]
        hn = [100.0 * g[(si, ri, 1, h)]["ca"] / denom for h in range(8)]
        c7 = avg([hc[h] for h in nn]); n7 = avg([hn[h] for h in nn])
        ops = sum(g[(si, ri, e, h)]["ops"] for e in range(2) for h in nn) / (14.0 * eps)
        hops = g[(si, ri, 0, 0)]["hops"] / eps
        return {"a14": 0.5*(c7+n7), "c7": c7, "n7": n7, "hc": hc, "ops": ops, "hops": hops}

    print("=== SEED vs BEST REINFORCED (All 6 Seeds Head-to-Head!) ===")
    all_rows = []
    for si in range(6):
        raw = stat(si, 0)
        best_ri = max(range(4), key=lambda ri: stat(si, ri)["a14"])
        best = stat(si, best_ri)
        delta = best["a14"] - raw["a14"]
        print(f"  {S[si]:13s}: RAW {raw['a14']:5.2f}% (H4={raw['hc'][4]:4.1f} H6={raw['hc'][6]:4.1f} H7={raw['hc'][7]:4.1f} n20={raw['n7']:5.2f}%)  -->  {R[best_ri]:14s} {best['a14']:5.2f}% ({delta:+.2f} pp | H4={best['hc'][4]:4.1f} H6={best['hc'][6]:4.1f} H7={best['hc'][7]:4.1f} n20={best['n7']:5.2f}% hops={best['hops']:.0f})")
        for ri in range(4):
            all_rows.append((stat(si, ri)["a14"], si, ri, stat(si, ri)))

    print("\n=== TOP 8 OVERALL REINFORCED LAYOUTS ===")
    for a14, si, ri, m in sorted(all_rows, reverse=True)[:8]:
        print(f"  {S[si]:13s} | {R[ri]:14s} | all14={m['a14']:5.2f}% (c7={m['c7']:5.2f}%, n20={m['n7']:5.2f}%) | H3={m['hc'][3]:4.1f} H4={m['hc'][4]:4.1f} H6={m['hc'][6]:4.1f} H7={m['hc'][7]:4.1f} | ops={m['ops']:6.0f} hops={m['hops']:5.0f}")
    print("SF2_ORACLE_OK=True")

if __name__ == "__main__":
    main()
