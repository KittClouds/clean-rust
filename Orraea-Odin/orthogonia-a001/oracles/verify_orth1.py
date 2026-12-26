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
assert d["determinism_ok"] is True, "Determinism failed!"

# Branch O1 assertions (APORIA E0..E4 + Noncommutative Perception)
o1 = {e["name"]: e for e in d["branch_o1_aporia"]}
assert o1["E0_INHERITED"]["delta_ba_sum"] == 0
assert o1["E1_DUPLICATE"]["delta_ba_sum"] == 0, "E1 duplicate must have Delta(B|A) == 0!"
assert o1["E4_NULLSPACE_COMPLEMENT"]["delta_ba_sum"] == 128 * 8, "E4 must achieve exact 8/8 full complementary rank!"
assert o1["E4_NULLSPACE_COMPLEMENT"]["weight_b_sum"] == 128 * 8, "E4 must achieve minimum possible weight = 1 bit/row!"
assert o1["E4_NULLSPACE_COMPLEMENT"]["clean_ok"] == 128
for name, e in o1.items():
    assert e["nc_static_diff"] == 0, f"Static nondestructive perception must commute for {name}"
assert o1["E4_NULLSPACE_COMPLEMENT"]["nc_ba_ok"] == 128 and o1["E4_NULLSPACE_COMPLEMENT"]["nc_ab_ok"] < 128, \
    "State-disturbing perception must be strictly noncommutative (B->A beats A->B)!"

# Branch O2 assertions (Conjugation, Omega, Unmarked Cross-Plane)
conj = {c["name"]: c for c in d["branch_o2_conjugation"]}
assert conj["F0_IDENTITY"]["mds_after_f"] == 24
assert conj["F2_ROT90_SPATIAL"]["mds_after_f"] == 24
assert conj["F5_FEISTEL2X2_4R"]["mds_before_f"] == 24
assert conj["F5_FEISTEL2X2_4R"]["mds_after_f"] <= 4, f"Feistel above MDS should collapse locality, got {conj['F5_FEISTEL2X2_4R']['mds_after_f']}"
assert conj["F4_BBM_MIX"]["mds_after_f"] == 0 and conj["F3_COPRIME_STRIDE13"]["mds_after_f"] == 0
unm = {u["side"]: u for u in d["branch_o2_unmarked"]}
assert unm[22]["single_0deg"] == 0 and unm[22]["perp_cross"] == 8, "Perp cross-plane must shatter unmarked 22x22!"
assert unm[23]["single_0deg"] == 0 and unm[23]["perp_cross"] == 8, "Perp cross-plane must shatter unmarked 23x23!"

# Branch O4-A assertions (Self-Rotating Metacuriosity beats Try-Harder & Random!)
sr = {r["name"]: r for r in d["branch_o4a_self_rotate"]}
assert sr["SR3_AUTONOMOUS_SELF_ROTATE"]["rec"] == 40, f"Self-rotate expected 40/40, got {sr['SR3_AUTONOMOUS_SELF_ROTATE']['rec']}"
assert sr["SR3_AUTONOMOUS_SELF_ROTATE"]["rec"] > sr["SR1_TRY_HARDER_SAME_ORIENT"]["rec"]
assert sr["SR3_AUTONOMOUS_SELF_ROTATE"]["rec"] > sr["SR2_RANDOM_ORIENT"]["rec"]

# Branch O3 assertions: verify EXACT matched hop counts & print 95% Wilson CIs!
by_k = {}
for row in d["branch_o3_transport"]:
    by_k.setdefault(row["k"], []).append(row)

print("\n=== BRANCH O3/O4-B EXACT 95% WILSON CONFIDENCE INTERVALS (524,288 eps/pass) ===")
for k in sorted(by_k):
    rows = by_k[k]
    name = rows[0]["name"]
    hops_per_ep = sum(r["hops"] for r in rows) // (16 * 4096)
    expected_hops = 1792 if k in (0, 1, 2, 6) else 1920
    assert hops_per_ep == expected_hops, f"{name}: hops mismatch {hops_per_ep} != {expected_hops}"
    ca_14 = sum(r["ca"] for r in rows if r["h"] != 5)
    n_14 = 14 * 4096 * 128
    lo, hi = wilson_ci_95(ca_14, n_14)
    pct = 100.0 * ca_14 / n_14
    print(f"  {name:36s} | hops={hops_per_ep:4d} | All14={pct:5.2f}%  95% CI [{lo:5.2f}%, {hi:5.2f}%]")

# Static hygiene on src/*.odin
src_dir = pathlib.Path(__file__).resolve().parents[1] / "src"
for fp in src_dir.glob("*.odin"):
    txt = fp.read_text(encoding="utf-8")
    code = "\n".join(re.sub(r'"[^"]*"', '""', ln.split("//")[0]) for ln in txt.splitlines())
    assert not re.search(r"\b(f32|f64|f16)\b", code), f"float hit in {fp}"
    assert not re.search(r"\bdo\b", code), f"do hit in {fp}"
    assert "/" not in code and "%" not in code, f"div/mod hit in {fp}"

print("ORTHOGONIA_A001_ORACLE_OK=True")
