import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
d = json.loads((out_dir / "sf6_results.json").read_text(encoding="utf-8"))
assert d["num_cells"] == 512 and d["parity_mm"] == 0
cells = d["cells"]

C_NAMES = ["C0_R2_S1_CTRL", "C1_R1_S2_CTRL", "C2_EXTRAP_SYMP_S12", "C3_EXTRAP_TWIN_S12C"]
G_NAMES = ["G0_OUROBOROS_Y", "G1_SEM_CHORD_RING", "G2_STAR_TWIN_HUB", "G3_FANO_BI28"]
P_NAMES = ["P0_STD_WIRES", "P1_COUPLED_PAIRS"]

def acc(sub): return 100.0 * sum(c["ca"] for c in sub) / (len(sub) * 4096 * 128)
def mean_k(sub, k): return sum(c[k] for c in sub) / (len(sub) * 4096.0)

print("=== 1. GEOMETRY MAIN EFFECTS (across optimal extrapolated configs) ===")
for g in range(4):
    c7  = [c for c in cells if c["g"]==g and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["g"]==g and c["e"]==1 and c["h"]!=5]
    hops = mean_k([c for c in cells if c["g"]==g and c["h"]!=5], "hops")
    print(f"  {G_NAMES[g]:18s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | hops={hops:5.0f}")

print("\n=== 2. PAIR-COUPLING MAIN EFFECTS ===")
for p in range(2):
    c7  = [c for c in cells if c["p"]==p and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["p"]==p and c["e"]==1 and c["h"]!=5]
    h6c = acc([c for c in c7 if c["h"]==6])
    h7n = acc([c for c in n20 if c["h"]==7])
    print(f"  {P_NAMES[p]:18s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H6c={h6c:4.1f} H7n={h7n:4.1f}")

print("\n=== 3. EXTRAPOLATED CONFIG MAIN EFFECTS ===")
for c_i in range(4):
    c7  = [c for c in cells if c["c"]==c_i and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["c"]==c_i and c["e"]==1 and c["h"]!=5]
    h5o = mean_k([c for c in cells if c["c"]==c_i and c["h"]==5], "ops")
    print(f"  {C_NAMES[c_i]:20s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H5ops={h5o:6.0f}")

print("\n=== 4. TOP 12 GRAND FINALE CONFIGS OVERALL ===")
rows = []
for c_i in range(4):
    for g in range(4):
        for p in range(2):
            c7  = [c for c in cells if c["c"]==c_i and c["g"]==g and c["p"]==p and c["e"]==0 and c["h"]!=5]
            n20 = [c for c in cells if c["c"]==c_i and c["g"]==g and c["p"]==p and c["e"]==1 and c["h"]!=5]
            h0c = acc([c for c in c7 if c["h"]==0])
            h1c = acc([c for c in c7 if c["h"]==1])
            h3c = acc([c for c in c7 if c["h"]==3])
            h4c = acc([c for c in c7 if c["h"]==4])
            h6c = acc([c for c in c7 if c["h"]==6])
            h7n = acc([c for c in n20 if c["h"]==7])
            h5o = mean_k([c for c in cells if c["c"]==c_i and c["g"]==g and c["p"]==p and c["h"]==5], "ops")
            hops = mean_k(c7+n20, "hops")
            rows.append((acc(c7+n20), C_NAMES[c_i], G_NAMES[g], P_NAMES[p], acc(c7), acc(n20), h0c, h1c, h4c, h6c, h7n, h5o, hops))
rows.sort(reverse=True)
for x in rows[:12]:
    print(f"  {x[1]:19s} | {x[2]:17s} | {x[3]:16s} | all14={x[0]:5.2f}% (c7={x[4]:5.2f}%, n20={x[5]:5.2f}%) | H0={x[6]:4.1f} H1={x[7]:4.1f} H4={x[8]:4.1f} H6={x[9]:4.1f} H7n={x[10]:4.1f} | H5ops={x[11]:5.0f}")

print("\n=== 5. DOES OPTIMAL GEOMETRY CHANGE BY CONFIG? (Best Geom per Config) ===")
for c_i in range(4):
    sub = [r for r in rows if r[1] == C_NAMES[c_i]]
    b = sub[0]; w = sub[-1]
    print(f"  {C_NAMES[c_i]:20s}: BEST={b[2]}|{b[3]} ({b[0]:.2f}%) vs WORST={w[2]}|{w[3]} ({w[0]:.2f}%) [spread={b[0]-w[0]:+.2f} pp]")

assert rows[0][0] > 89.0, f"Expected > 89.0%, got {rows[0][0]}"
print("SF6_ORACLE_OK=True")
