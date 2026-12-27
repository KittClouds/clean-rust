#!/usr/bin/env python3
"""Independent Python 3 verification oracle for PANTHEON · HEREDITAS Wave IV (H07 + 10 Red Attacks)."""
import hashlib, json, pathlib, sys

if len(sys.argv) < 3:
    print("usage: verify_wave4.py <run1.json> <run2.json>")
    sys.exit(2)

b1 = pathlib.Path(sys.argv[1]).read_bytes()
b2 = pathlib.Path(sys.argv[2]).read_bytes()
assert b1 == b2, "Wave IV dual-pass determinism mismatch!"
sha = hashlib.sha256(b1).hexdigest()
d = json.loads(b1.decode("utf-8"))

assert d["campaign"] == "pantheon-hereditas-v01"
assert d["wave"] == "wave4"

h7 = d["h7"]
assert h7["async_beats_script"] is True
assert h7["reg_beats_unreg"] is True
assert h7["all_10_red_held"] is True
assert h7["zero_budget_viol"] is True

modes = {m["mode"]: m for m in h7["modes"]}
s0 = modes["S0_SCRIPTED_CONDUCTOR"]
s1 = modes["S1_ASYNC_UNREGULATED"]
s2 = modes["S2_AUTOGENESIS_REGULATED"]
assert s2["final_pm"] >= 950 and s2["final_pm"] > s0["final_pm"]
assert s2["starv_ok_pm"] == 1000 and s2["viol"] == 0 and s1["viol"] > 0
assert s2["dmg_conf_pm"] == 1000 and s1["dmg_conf_pm"] == 0
assert len(h7["red_matrix"]) == 10 and all(r["repelled"] is True for r in h7["red_matrix"])

out = {
    "wave": "wave4",
    "oracle_pass": True,
    "dual_pass_sha256": sha,
    "h7_gate": h7["gate"],
    "s0_final_pm": s0["final_pm"],
    "s1_viol": s1["viol"],
    "s2_final_pm": s2["final_pm"],
    "s2_viol": s2["viol"],
    "red_repelled": sum(1 for r in h7["red_matrix"] if r["repelled"]),
}
out_p = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001\oracles\ORACLE-WAVE4.json")
out_p.parent.mkdir(parents=True, exist_ok=True)
out_p.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print(f"WAVE4_ORACLE_PASS=True sha256={sha}")
