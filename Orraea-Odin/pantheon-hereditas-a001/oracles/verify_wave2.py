#!/usr/bin/env python3
"""Independent Python 3 verification oracle for PANTHEON · HEREDITAS Wave II (H03 + H04)."""
import hashlib, json, pathlib, sys

if len(sys.argv) < 3:
    print("usage: verify_wave2.py <run1.json> <run2.json>")
    sys.exit(2)

b1 = pathlib.Path(sys.argv[1]).read_bytes()
b2 = pathlib.Path(sys.argv[2]).read_bytes()
assert b1 == b2, "Wave II dual-pass determinism mismatch!"
sha = hashlib.sha256(b1).hexdigest()
d = json.loads(b1.decode("utf-8"))

assert d["campaign"] == "pantheon-hereditas-v01"
assert d["wave"] == "wave2"

h3 = d["h3"]
h3r = {r["arm"]: r for r in h3["rows"]}
assert h3["discovers_diamond"] is True
assert h3["beats_fixed_on_shift"] is True
assert h3["lower_energy_than_k4"] is True
assert h3r["T3_ADAPTIVE_GOO_SYN"]["jaccard_pm"] >= 800
assert h3r["T3_ADAPTIVE_GOO_SYN"]["env1_pm"] > h3r["T0_FIXED_DIAMOND"]["env1_pm"]
assert h3r["T3_ADAPTIVE_GOO_SYN"]["env2_pm"] > h3r["T0_FIXED_DIAMOND"]["env2_pm"]
assert all(r["lerr"] == 0 for r in h3["rows"])

h4 = d["h4"]
assert h4["frozen_w5_evap_pkts"] == 18, f"Expected exact 18/64 W5 reproduction, got {h4['frozen_w5_evap_pkts']}"
assert h4["frozen_w6_pore_pkts"] < 64, "Expected W6 stall < 64"
w5 = {r["policy"]: r for r in h4["w5_rows"]}
assert w5["P3_USEFUL_REINFORCED_HOMEO"]["quiet_ok"] is True
assert w5["P3_USEFUL_REINFORCED_HOMEO"]["junk_pruned"] is True
assert w5["P1_TRAFFIC_ONLY"]["junk_pruned"] is False
assert w5["P2_BLIND_DECAY_NO_SHELTER"]["quiet_ok"] is False
assert all(r["lerr"] == 0 for r in h4["w5_rows"])

w6 = h4["w6"]
assert w6["ok"] is True
assert w6["homeo_deliv"] == 64 and w6["noise_blk"] == 16 and w6["false_alarms"] == 0 and w6["det_loss"] == 8 and w6["lerr"] == 0

out = {
    "wave": "wave2",
    "oracle_pass": True,
    "dual_pass_sha256": sha,
    "h3_gate": h3["gate"],
    "h3_jaccard_pm": h3r["T3_ADAPTIVE_GOO_SYN"]["jaccard_pm"],
    "h4_gate": h4["gate"],
    "frozen_w5_evap_pkts": h4["frozen_w5_evap_pkts"],
    "frozen_w6_pore_pkts": h4["frozen_w6_pore_pkts"],
}
out_p = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001\oracles\ORACLE-WAVE2.json")
out_p.parent.mkdir(parents=True, exist_ok=True)
out_p.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print(f"WAVE2_ORACLE_PASS=True sha256={sha}")
