#!/usr/bin/env python3
"""Independent Python 3 Oracle for EPISTEME-A003 (`episteme-a003`)."""
import hashlib, json, pathlib, sys

if len(sys.argv) < 5:
    print("usage: verify_episteme.py <rep1.json> <rep2.json> <eye1.json> <eye2.json>")
    sys.exit(2)

rb1 = pathlib.Path(sys.argv[1]).read_bytes()
rb2 = pathlib.Path(sys.argv[2]).read_bytes()
eb1 = pathlib.Path(sys.argv[3]).read_bytes()
eb2 = pathlib.Path(sys.argv[4]).read_bytes()
assert rb1 == rb2, "Organism dual-pass determinism mismatch!"
assert eb1 == eb2, "Eye companion dual-pass determinism mismatch!"

sha_r = hashlib.sha256(rb1).hexdigest()
sha_e = hashlib.sha256(eb1).hexdigest()
rep = json.loads(rb1.decode("utf-8"))
eye = json.loads(eb1.decode("utf-8"))

assert rep["campaign"] == "seven-law-minds-episteme-v01"
assert rep["attempt"] == "a003"
assert rep["full_beats_baseline"] is True
assert rep["empty_court_proven"] is True
assert rep["mx_y_c_stratified"] is True
assert rep["zero_priv_credit_ok"] is True
assert rep["multi_cbwa_gain_ok"] is True

cfgs = {c["name"]: c for c in rep["configs"]}
c0 = cfgs["CFG_0_A002_BASELINE"]
c1 = cfgs["CFG_1_CBWA_PERCEPT_ONLY"]
c2 = cfgs["CFG_2_CBWA_COURT_ONLY"]
c3 = cfgs["CFG_3_DUAL_CBWA_PERCEPT_COURT"]
c4 = cfgs["CFG_4_ABLATE_FORAGE_QUAR"]
c5 = cfgs["CFG_5_ABLATE_EMPTY_COURT"]
c6 = cfgs["CFG_6_FULL_EPISTEME_ECOLOGY"]

assert c6["pass"] is True and c6["tiles"] == 15 and c6["cbwas"] == 3
assert not c0["pass"] and c0["empty_false_locks"] == 1 and not c0["anam_ok"]
assert c1["cbwa_percept"] and not c1["cbwa_court"] and c1["cbwa_a_6v"] == 0 and c1["cbwa_percept_w"] > 0
assert c2["cbwa_court"] and not c2["cbwa_percept"] and c2["cbwa_percept_w"] == 0 and c2["cbwa_a_6v"] == 8
assert c3["cbwa_percept"] and c3["cbwa_court"] and c3["cbwas"] == 2
assert c4["poison_leaked"] > 0 and c4["act_a1_l1"] > 0
assert c5["empty_false_locks"] == 1 and not c5["empty_abstain"]
assert c6["poison_leaked"] == 0 and c6["act_a1_l1"] == 0 and c6["act_a2_l1"] == 0
assert c6["gw_a2_pm"] >= 850 and c6["empty_abstain"] and c6["empty_false_locks"] == 0
assert c6["cbwa_a_6v"] == 8 and (not c6["cbwa_same_j_sat"]) and c6["cbwa_strat_12v"] == 64
assert c6["cbwa_cred_ok"] and c6["anam_ok"] and c6["anyonica_diff"] and c6["post_real_ok"] and c6["holo_found"]

# Eye Mx^y=c checks (n_vars = 6 bipartite)
assert eye["n_vars"] == 6
assert eye["reg_a_verdict"] == 0       # Classical_Consistent
assert eye["same_j_verdict"] == 5      # Impossible_Tapestry_Certified (same-jurisdiction conflict!)
assert eye["strat_verdict"] == 3       # Hidden_History_Stratified (with Anamnesis inferred histories!)

out = {
    "oracle_pass": True,
    "rep_sha256": sha_r,
    "eye_sha256": sha_e,
    "full_pass": c6["pass"],
    "c0_baseline_pass": c0["pass"],
    "c4_poison_leaked": c4["poison_leaked"],
    "c5_empty_false_locks": c5["empty_false_locks"],
    "eye_n_vars": eye["n_vars"],
    "eye_strat_verdict": eye["strat_verdict"],
}
out_p = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\episteme-a003\oracles\ORACLE-EPISTEME.json")
out_p.parent.mkdir(parents=True, exist_ok=True)
out_p.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print(f"EPISTEME_A003_ORACLE_PASS=True rep={sha_r[:16]} eye={sha_e[:16]}")
