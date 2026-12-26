import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
d = json.loads((out_dir / "te1_results.json").read_text(encoding="utf-8"))
assert d["num_cells"] == 768 and d["parity_mm"] == 0
cells = d["cells"]

W_NAMES = ["W0_SOVEREIGN", "W1_LEAN_CW15", "W2_CLEAN_SYNTH"]
B_NAMES = ["B0_NONE", "B1_SYMPHONIA", "B2_JESTER_ECHO", "B3_PRISMATIC"]
M_NAMES = ["M0_BANK", "M1_LIQUITSUGI", "M2_HOLO_ASSOC", "M3_PAL_REWIND"]

def acc(sub): return 100.0 * sum(c["ca"] for c in sub) / (len(sub) * 4096 * 128)
def mean_k(sub, k): return sum(c[k] for c in sub) / (len(sub) * 4096.0)

print("=== 1. IRIS COMPANION CONTROLS (Q=7 Matched Budget, Real 64-Entry Truth Table) ===")
for rep in d["iris_controls"]:
    print(f"  {rep['name']:20s} | exact_65={rep['exact_65']:2d}/65 (abs={rep['exact_abs']}, 1n={rep['exact_64']:2d}/64) | col2_caught={rep['col2_caught']:3d}/256 | col3_silent_fp={rep['col3_silent_fp']:3d}/256 | reads={rep['mean_reads']} | corners={rep['mean_corners']:3d}")

print("\n=== 2. WHEEL MAIN EFFECTS (Mean across 4 Brains x 4 Memories) ===")
for w in range(3):
    c7  = [c for c in cells if c["w"]==w and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["w"]==w and c["e"]==1 and c["h"]!=5]
    ops = mean_k(c7+n20, "ops")
    print(f"  {W_NAMES[w]:16s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | mean_ops={ops:5.0f}")

print("\n=== 3. BRAIN MAIN EFFECTS (Mean across 3 Wheels x 4 Memories) ===")
for b in range(4):
    c7  = [c for c in cells if c["b"]==b and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["b"]==b and c["e"]==1 and c["h"]!=5]
    h4c = acc([c for c in c7 if c["h"]==4])
    h7n = acc([c for c in n20 if c["h"]==7])
    ops = mean_k(c7+n20, "ops")
    print(f"  {B_NAMES[b]:16s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H4c={h4c:4.1f} H7n={h7n:4.1f} | ops={ops:5.0f}")

print("\n=== 4. MEMORY MAIN EFFECTS (Mean across 3 Wheels x 4 Brains) ===")
for m in range(4):
    c7  = [c for c in cells if c["m"]==m and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["m"]==m and c["e"]==1 and c["h"]!=5]
    h0c = acc([c for c in c7 if c["h"]==0])
    h1c = acc([c for c in c7 if c["h"]==1])
    ops = mean_k(c7+n20, "ops")
    print(f"  {M_NAMES[m]:16s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H0c={h0c:4.1f} H1c={h1c:4.1f} | ops={ops:5.0f}")

print("\n=== 5. TOP 12 FLOATING THINKING EYES (Out of 48 Wheel x Brain x Memory Configs) ===")
rows = []
for w in range(3):
    for b in range(4):
        for m in range(4):
            c7  = [c for c in cells if c["w"]==w and c["b"]==b and c["m"]==m and c["e"]==0 and c["h"]!=5]
            n20 = [c for c in cells if c["w"]==w and c["b"]==b and c["m"]==m and c["e"]==1 and c["h"]!=5]
            h0c = acc([c for c in c7 if c["h"]==0])
            h1c = acc([c for c in c7 if c["h"]==1])
            h4c = acc([c for c in c7 if c["h"]==4])
            h6c = acc([c for c in c7 if c["h"]==6])
            h7n = acc([c for c in n20 if c["h"]==7])
            ops = mean_k(c7+n20, "ops")
            rows.append((acc(c7+n20), W_NAMES[w], B_NAMES[b], M_NAMES[m], acc(c7), acc(n20), h0c, h1c, h4c, h6c, h7n, ops))
rows.sort(reverse=True)
for x in rows[:12]:
    print(f"  {x[1]:15s} | {x[2]:14s} | {x[3]:14s} | all14={x[0]:5.2f}% (c7={x[4]:5.2f}%, n20={x[5]:5.2f}%) | H0={x[6]:4.1f} H1={x[7]:4.1f} H4={x[8]:4.1f} H6={x[9]:4.1f} H7n={x[10]:4.1f} | ops={x[11]:5.0f}")

assert d["iris_controls"][2]["exact_65"] == 65
assert d["iris_controls"][3]["exact_65"] == 65
assert d["iris_controls"][3]["mean_corners"] < d["iris_controls"][2]["mean_corners"]
print("TE1_ORACLE_OK=True")
