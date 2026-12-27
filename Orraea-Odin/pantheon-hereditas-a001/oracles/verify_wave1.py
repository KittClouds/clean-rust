#!/usr/bin/env python3
"""Independent Python 3 verification oracle for PANTHEON · HEREDITAS Wave I (H01 + H02)."""
import hashlib, json, pathlib, sys

if len(sys.argv) < 3:
    print("usage: verify_wave1.py <run1.json> <run2.json>")
    sys.exit(2)

p1 = pathlib.Path(sys.argv[1])
p2 = pathlib.Path(sys.argv[2])
b1 = p1.read_bytes()
b2 = p2.read_bytes()
assert b1 == b2, "Wave I dual-pass determinism mismatch!"
sha = hashlib.sha256(b1).hexdigest()
d = json.loads(b1.decode("utf-8"))

assert d["campaign"] == "pantheon-hereditas-v01"
assert d["wave"] == "wave1"
assert d["standing"] == "proposed"
assert d["qualification"] == "HOLD"

h1 = d["h1"]
assert h1["abs_beats_distill_comp"] is True
assert h1["rev_beats_raw_false"] is True
assert h1["het_xfer_no_ckpt"] is True
assert h1["random_wall_honest"] is True

# Verify every checkpoint vs inherited byte accounting and honest negative wall
rows = {(r["regime"], r["arm"]): r for r in h1["rows"]}
assert rows[("REG0_STATIONARY_DENOISE", "I5_COMPLETE_CHECKPOINT")]["wt_copy"] is True
assert rows[("REG0_STATIONARY_DENOISE", "I4_CERT_REV_ABST")]["wt_copy"] is False
assert rows[("REG3_HETEROLOGOUS_XFER", "I5_COMPLETE_CHECKPOINT")]["xfer_pm"] == 0
assert rows[("REG3_HETEROLOGOUS_XFER", "I4_CERT_REV_ABST")]["xfer_pm"] >= 900
assert rows[("REG2_NOVEL_COMPOSITION", "I4_CERT_REV_ABST")]["comp_pm"] > rows[("REG2_NOVEL_COMPOSITION", "I1_TEACHER_OUTPUTS")]["comp_pm"]
assert rows[("REG1_FALSE_ANCESTRAL_LAW", "I4_CERT_REV_ABST")]["acq_pm"] > rows[("REG1_FALSE_ANCESTRAL_LAW", "I1_TEACHER_OUTPUTS")]["acq_pm"]
assert rows[("REG4_RANDOM_LOOKUP_WALL", "I4_CERT_REV_ABST")]["abst_pm"] >= 900

h2 = d["h2"]
assert h2["g6_cert_beats_dist"] is True
assert h2["g32_accumulates"] is True
assert h2["misinfo_resisted"] is True
assert h2["noise_amp_delta_pm"] > 0

g6 = {r["arm"]: r for r in h2["six_gen"]}
g32 = {r["arm"]: r for r in h2["g32"]}
assert g6["I4_CERT_REV_ABST"]["mis_pm"] == 0
assert g6["I1_TEACHER_OUTPUTS"]["mis_pm"] == 1000
assert g32["I4_CERT_REV_ABST"]["valid_pm"] >= 900
assert g32["I4_CERT_REV_ABST"]["valid_pm"] > g32["I1_TEACHER_OUTPUTS"]["valid_pm"]

out = {
    "wave": "wave1",
    "oracle_pass": True,
    "dual_pass_sha256": sha,
    "h1_gate": h1["gate"],
    "h2_gate": h2["gate"],
    "g6_cert_valid_pm": g6["I4_CERT_REV_ABST"]["valid_pm"],
    "g6_dist_valid_pm": g6["I1_TEACHER_OUTPUTS"]["valid_pm"],
    "g32_cert_valid_pm": g32["I4_CERT_REV_ABST"]["valid_pm"],
    "g32_dist_valid_pm": g32["I1_TEACHER_OUTPUTS"]["valid_pm"],
    "h2_noise_amp_delta_pm": h2["noise_amp_delta_pm"],
}
out_p = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001\oracles\ORACLE-WAVE1.json")
out_p.parent.mkdir(parents=True, exist_ok=True)
out_p.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print(f"WAVE1_ORACLE_PASS=True sha256={sha}")
