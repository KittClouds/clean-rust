import json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
d = json.loads((out_dir / "pms_results.json").read_text(encoding="utf-8"))
assert d["num_cells"] == 64 and d["parity_mm"] == 0
cells = d["cells"]

S_NAMES = ["S0_LIQUITSUGI_A002", "S1_QUANTSUGI_A002", "S2_HOLO_TRIPLE", "S3_PLAIN_MEM"]
P_NAMES = ["P0_NO_PAL", "P1_PAL_T1_GUARD", "P2_PAL_T2_REWIND", "P3_MULTI_PAL_96B"]

print("=== PALINDROMIA-ON-MEMORY MATRIX (Exact Heal % across A1+A2+A3 | Silent Wrong | Bytes OH | Mean Ops) ===")
rows = []
for s in range(4):
    for p in range(4):
        sub = [c for c in cells if c["s"]==s and c["p"]==p]
        a1 = [c for c in sub if c["a"]==1][0]
        a2 = [c for c in sub if c["a"]==2][0]
        a3 = [c for c in sub if c["a"]==3][0]
        a0 = [c for c in sub if c["a"]==0][0]
        ex_all = 100.0 * (a1["ex"] + a2["ex"] + a3["ex"]) / (3 * 4096)
        sw_all = a1["sw"] + a2["sw"] + a3["sw"]
        ca_all = a1["ca"] + a2["ca"] + a3["ca"]
        ops = sum(c["ops"] for c in sub) / (4 * 4096.0)
        bo = a0["bo"] / 4096
        rows.append((ex_all, -sw_all, -bo, S_NAMES[s], P_NAMES[p],
                     100*a1["ex"]/4096, 100*a2["ex"]/4096, 100*a3["ex"]/4096,
                     sw_all, ca_all, a0["fm"], bo, ops))
rows.sort(reverse=True)
for r in rows:
    print(f"  {r[3]:19s} | {r[4]:17s} | heal={r[0]:5.1f}% (A1={r[5]:5.1f} A2={r[6]:5.1f} A3={r[7]:5.1f}) | silent={r[8]:5d} | fm={r[10]} | +{r[11]:2.0f}B | ops={r[12]:5.0f}")

# Assert zero silent wrong for all PAL-protected configs and 100% heal on P3_MULTI_PAL_96B
for r in rows:
    if r[4] != "P0_NO_PAL":
        assert r[8] == 0, f"Silent wrong on {r[3]}|{r[4]}: {r[8]}"
        assert r[10] == 0, f"False melt on {r[3]}|{r[4]}: {r[10]}"
    if r[4] == "P3_MULTI_PAL_96B":
        assert r[0] == 100.0, f"P3 should heal 100%, got {r[0]}"
print("PMS_ORACLE_OK=True")
