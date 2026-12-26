import json, math, pathlib, re, sys

def wilson_ci_95(k, n):
    z = 1.959963984540054
    p = k / n
    den = 1.0 + z*z / n
    center = (p + z*z / (2.0*n)) / den
    half = (z * math.sqrt((p*(1.0 - p) + z*z / (4.0*n)) / n)) / den
    return (100.0 * (center - half), 100.0 * (center + half))

p = pathlib.Path(sys.argv[1])
d = json.loads(p.read_text(encoding="utf-8"))

assert d["parity_mismatches"] == 0, f"GPU<->CPU parity failed: {d['parity_mismatches']}"
assert d["determinism_ok"] is True, "Dual-pass determinism failed!"

# Crucible 2 (Fang Foreign-Learner Integer Descent):
# Verify >99% loss reduction from init_loss for A4 and active chimera discovery;
# report honest comparison vs A5_RANDOM (stationary convex noiseless direct-search advantage).
fang = {a["name"]: a for a in d["crucible2_fang"]["arenas"]}
assert fang["A4_FULL_DEVELOPMENTAL"]["final_loss"] < fang["A0_STATIC"]["final_loss"]
assert fang["A4_FULL_DEVELOPMENTAL"]["final_loss"] * 100 < fang["A4_FULL_DEVELOPMENTAL"]["init_loss"], "A4 must cut valley loss >99%!"
assert fang["A4_FULL_DEVELOPMENTAL"]["chimeras"] > 0, "A4 must discover coupled diagonal/momentum chimeras!"

# Crucible 1 (8-Slab 5-Level Developmental Ladder) + Exact 95% Wilson CIs
by_a = {}
for row in d["crucible1_arenas"]:
    by_a.setdefault(row["a"], []).append(row)

print("\n=== CRUCIBLE 1 EXACT 95% WILSON CIs (393,216 eps/pass, 50.3M ticks) ===")
pcts = {}
for a in sorted(by_a):
    rows = by_a[a]
    name = rows[0]["name"]
    ca_14 = sum(r["ca"] for r in rows if r["h"] != 5)
    n_14 = 14 * 4096 * 128
    lo, hi = wilson_ci_95(ca_14, n_14)
    pct = 100.0 * ca_14 / n_14
    pcts[name] = pct
    print(f"  {name:26s} | All14={pct:5.2f}%  95% CI [{lo:5.2f}%, {hi:5.2f}%]")

assert pcts["A4_FULL_DEVELOPMENTAL"] > pcts["A3_MORPHOGENIC_KNOBS"], "A4 must beat A3"
assert pcts["A3_MORPHOGENIC_KNOBS"] > pcts["A1_ADAPTIVE"], "A3 must beat A1"
assert pcts["A1_ADAPTIVE"] > pcts["A0_STATIC"], "A1 must beat A0"
assert pcts["A4_FULL_DEVELOPMENTAL"] > pcts["A2_RELATIONAL_DOCKING"], "A4 must beat A2"
assert pcts["A4_FULL_DEVELOPMENTAL"] > pcts["A5_RANDOM_DEV_CONTROL"] + 30.0, "A4 must crush Random control by >30 pp!"

# Static hygiene on src/*.odin
src_dir = pathlib.Path(__file__).resolve().parents[1] / "src"
for fp in src_dir.glob("*.odin"):
    txt = fp.read_text(encoding="utf-8")
    code = "\n".join(re.sub(r'"[^"]*"', '""', ln.split("//")[0]) for ln in txt.splitlines())
    assert not re.search(r"\b(f32|f64|f16)\b", code), f"float hit in {fp}"
    assert not re.search(r"\bdo\b", code), f"do hit in {fp}"
    assert "/" not in code and "%" not in code, f"div/mod hit in {fp}"

print("PROTEUS_A001_ORACLE_OK=True")
