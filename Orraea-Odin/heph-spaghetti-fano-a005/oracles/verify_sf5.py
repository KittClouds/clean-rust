import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
d = json.loads((out_dir / "sf5_results.json").read_text(encoding="utf-8"))
assert d["num_cells"] == 384 and d["parity_mm"] == 0
cells = d["cells"]

R_NAMES = ["R0_A004_CHAMP", "R1_DUAL_GW_TWIN", "R2_SYMP_SWAP", "R3_DOUBLE_SYMP", "R4_TRIPLE_GW_FURN", "R5_DUAL_PAL_SYNTH"]
S_NAMES = ["S0_FLAT_V4", "S1_NEST_LIQ_THERM", "S2_STACK_ECHO_SYMP", "S3_FULL_MATRYOSHKA"]
H_NAMES = ["H0_BASE", "H1_PER", "H2_SWIT", "H3_CTX", "H4_OOD", "H5_NOIS", "H6_LAG", "H7_PAR"]

def acc(sub): return 100.0 * sum(c["ca"] for c in sub) / (len(sub) * 4096 * 128)
def mean_k(sub, k): return sum(c[k] for c in sub) / (len(sub) * 4096.0)

print("=== 1. STACKING / NESTING MAIN EFFECTS (Mean across all 6 Rosters) ===")
for s in range(4):
    c7  = [c for c in cells if c["s"]==s and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["s"]==s and c["e"]==1 and c["h"]!=5]
    h0c = acc([c for c in c7 if c["h"]==0])
    h1c = acc([c for c in c7 if c["h"]==1])
    h3c = acc([c for c in c7 if c["h"]==3])
    h7n = acc([c for c in n20 if c["h"]==7])
    h5o = mean_k([c for c in cells if c["s"]==s and c["h"]==5], "ops")
    print(f"  {S_NAMES[s]:19s} | all14={acc(c7+n20):5.2f}% (c7={acc(c7):5.2f}%, n20={acc(n20):5.2f}%) | H0c={h0c:4.1f} H1c={h1c:4.1f} H3c={h3c:4.1f} H7n={h7n:4.1f} | H5ops={h5o:6.0f}")

print("\n=== 2. N-TILE ROSTER RANKING (Mean across all 4 Stacks) ===")
rrows = []
for r in range(6):
    c7  = [c for c in cells if c["r"]==r and c["e"]==0 and c["h"]!=5]
    n20 = [c for c in cells if c["r"]==r and c["e"]==1 and c["h"]!=5]
    h5o = mean_k([c for c in cells if c["r"]==r and c["h"]==5], "ops")
    rrows.append((acc(c7+n20), R_NAMES[r], acc(c7), acc(n20), h5o))
rrows.sort(reverse=True)
for x in rrows:
    print(f"  {x[1]:19s} | all14={x[0]:5.2f}% (c7={x[2]:5.2f}%, n20={x[3]:5.2f}%) | H5ops={x[4]:6.0f}")

print("\n=== 3. TOP 12 FURNACE CONFIGS OVERALL ===")
rows = []
for r in range(6):
    for s in range(4):
        c7  = [c for c in cells if c["r"]==r and c["s"]==s and c["e"]==0 and c["h"]!=5]
        n20 = [c for c in cells if c["r"]==r and c["s"]==s and c["e"]==1 and c["h"]!=5]
        h0c = acc([c for c in c7 if c["h"]==0])
        h1c = acc([c for c in c7 if c["h"]==1])
        h3c = acc([c for c in c7 if c["h"]==3])
        h4c = acc([c for c in c7 if c["h"]==4])
        h6c = acc([c for c in c7 if c["h"]==6])
        h7n = acc([c for c in n20 if c["h"]==7])
        h5o = mean_k([c for c in cells if c["r"]==r and c["s"]==s and c["h"]==5], "ops")
        rows.append((acc(c7+n20), R_NAMES[r], S_NAMES[s], acc(c7), acc(n20), h0c, h1c, h3c, h4c, h6c, h7n, h5o))
rows.sort(reverse=True)
for x in rows[:12]:
    print(f"  {x[1]:18s} | {x[2]:18s} | all14={x[0]:5.2f}% (c7={x[3]:5.2f}%, n20={x[4]:5.2f}%) | H0={x[5]:4.1f} H1={x[6]:4.1f} H3={x[7]:4.1f} H4={x[8]:4.1f} H6={x[9]:4.1f} H7n={x[10]:4.1f} | H5ops={x[11]:5.0f}")

h5_s2 = mean_k([c for c in cells if c["s"]==2 and c["h"]==5], "ops")
h5_s3 = mean_k([c for c in cells if c["s"]==3 and c["h"]==5], "ops")
print(f"LAZY_WV_OPS_SAVED: S2={h5_s2:.0f} -> S3={h5_s3:.0f} ({h5_s3 - h5_s2:+.0f} ops/ep on H5_NOIS)")
assert rows[0][0] > 88.5, f"Expected new record > 88.5%, got {rows[0][0]}"
print("SF5_ORACLE_OK=True")
