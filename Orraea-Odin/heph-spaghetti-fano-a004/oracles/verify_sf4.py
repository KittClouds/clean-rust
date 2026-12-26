import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
d = json.loads((out_dir / "sf4_results.json").read_text(encoding="utf-8"))
assert d["num_cells"] == 512, f"bad num_cells: {d['num_cells']}"
assert d["parity_mm"] == 0, f"parity_mm={d['parity_mm']}"
cells = d["cells"]
assert len(cells) == 512

O_NAMES = ["O0_RAW_A001", "O1_WV_HEAD_SNAKE", "O2_MEM_HEAD_SNAKE", "O3_TWIN_HEAD_Y"]
G_NAMES = ["G0_SEM_CHORD_RING", "G1_OUROBOROS_Y"]
F_NAMES = ["F0_BASE", "F1_COLD_LIQ", "F2_RAW_WV_VETO", "F3_ALL_V4"]
H_NAMES = ["H0_BASE", "H1_PER", "H2_SWIT", "H3_CTX", "H4_OOD", "H5_NOIS", "H6_LAG", "H7_PAR"]

def acc(sub): return 100.0 * sum(c["ca"] for c in sub) / (len(sub) * 4096 * 128)
def mean_k(sub, k): return sum(c[k] for c in sub) / (len(sub) * 4096.0)

print("=== 1. SURGICAL FIX STACK MAIN EFFECTS (Mean across 4 Orders x 2 Semantic Geoms) ===")
for f in range(4):
    c7  = [c for c in cells if c["f"]==f and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["f"]==f and c["e"]==1 and c["h"]!=5]
    h3c = acc([c for c in c7 if c["h"]==3])
    h7n = acc([c for c in n20 if c["h"]==7])
    h4c = acc([c for c in c7 if c["h"]==4])
    h6c = acc([c for c in c7 if c["h"]==6])
    h5o = mean_k([c for c in cells if c["f"]==f and c["h"]==5], "ops")
    print(f"  {F_NAMES[f]:15s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H3c={h3c:5.1f} H4c={h4c:5.1f} H6c={h6c:5.1f} H7n={h7n:5.1f} | H5ops={h5o:6.0f}")

print("\n=== 2. SNAKE ORDER RANKING (Mean across F3_ALL_V4 x Both Semantic Geoms) ===")
orows = []
for o in range(4):
    c7  = [c for c in cells if c["o"]==o and c["f"]==3 and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["o"]==o and c["f"]==3 and c["e"]==1 and c["h"]!=5]
    h5o = mean_k([c for c in cells if c["o"]==o and c["f"]==3 and c["h"]==5], "ops")
    orows.append((acc(c7+n20), O_NAMES[o], acc(c7), acc(n20), h5o))
orows.sort(reverse=True)
for r in orows:
    print(f"  {r[1]:20s} | all14={r[0]:5.2f}% (c7={r[2]:5.2f}%, n20={r[3]:5.2f}%) | H5ops={r[4]:6.0f}")

print("\n=== 3. TOP 12 CONFIGS OVERALL ===")
rows = []
for o in range(4):
    for g in range(2):
        for f in range(4):
            c7  = [c for c in cells if c["o"]==o and c["g"]==g and c["f"]==f and c["e"]==0 and c["h"]!=5]
            n20 = [c for c in cells if c["o"]==o and c["g"]==g and c["f"]==f and c["e"]==1 and c["h"]!=5]
            h3c = acc([c for c in c7 if c["h"]==3])
            h4c = acc([c for c in c7 if c["h"]==4])
            h6c = acc([c for c in c7 if c["h"]==6])
            h7c = acc([c for c in c7 if c["h"]==7])
            h7n = acc([c for c in n20 if c["h"]==7])
            h5o = mean_k([c for c in cells if c["o"]==o and c["g"]==g and c["f"]==f and c["h"]==5], "ops")
            rows.append((acc(c7+n20), O_NAMES[o], G_NAMES[g], F_NAMES[f], acc(c7), acc(n20), h3c, h4c, h6c, h7c, h7n, h5o))
rows.sort(reverse=True)
for r in rows[:12]:
    print(f"  {r[1]:18s} | {r[2]:17s} | {r[3]:14s} | all14={r[0]:5.2f}% (c7={r[4]:5.2f}%, n20={r[5]:5.2f}%) | H3c={r[6]:4.1f} H4={r[7]:4.1f} H6={r[8]:4.1f} H7={r[9]:4.1f}(n20={r[10]:4.1f}) | H5ops={r[11]:5.0f}")

# Mechanistic assertions
f0_a14 = acc([c for c in cells if c["f"]==0 and c["h"]!=5])
f1_a14 = acc([c for c in cells if c["f"]==1 and c["h"]!=5])
h3c_f0 = acc([c for c in cells if c["f"]==0 and c["e"]==0 and c["h"]==3])
h3c_f1 = acc([c for c in cells if c["f"]==1 and c["e"]==0 and c["h"]==3])
h6c_f0 = acc([c for c in cells if c["f"]==0 and c["e"]==0 and c["h"]==6])
h6c_f2 = acc([c for c in cells if c["f"]==2 and c["e"]==0 and c["h"]==6])
h7n_f0 = acc([c for c in cells if c["f"]==0 and c["e"]==1 and c["h"]==7])
h7n_f1 = acc([c for c in cells if c["f"]==1 and c["e"]==1 and c["h"]==7])
wv_h5_f2 = mean_k([c for c in cells if c["f"]==2 and c["h"]==5], "wv")
wv_h6_f2 = mean_k([c for c in cells if c["f"]==2 and c["e"]==0 and c["h"]==6], "wv")
assert f1_a14 > f0_a14, f"Expected F1_COLD_LIQ > F0_BASE ({f1_a14} vs {f0_a14})"
assert abs(h3c_f1 - h3c_f0) < 0.25, f"Cold-start tax not eliminated ({h3c_f1} vs {h3c_f0})"
assert h7n_f1 > h7n_f0 + 4.0, f"Expected F1_COLD_LIQ H7_n20 +4 pp ({h7n_f1} vs {h7n_f0})"
assert abs(h6c_f2 - h6c_f0) < 0.5, f"Expected F2_RAW_WV_VETO zero H6_LAG damage ({h6c_f2} vs {h6c_f0})"
assert wv_h5_f2 > wv_h6_f2 * 10.0, f"Expected H5_NOIS vetoes >> Clean H6_LAG vetoes ({wv_h5_f2} vs {wv_h6_f2})"
print(f"VETO_SELECTIVITY: H5_NOIS={wv_h5_f2:.1f} vetoes/ep vs Clean H6_LAG={wv_h6_f2:.2f} vetoes/ep ({wv_h5_f2/max(wv_h6_f2,0.001):.1f}x)")
assert rows[0][0] > 88.0, f"Top All-14 below 88%: {rows[0][0]}"
print("SF4_ORACLE_OK=True")
