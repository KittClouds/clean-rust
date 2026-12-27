#!/usr/bin/env python3
"""Independent Python 3 verification oracle for PANTHEON · HEREDITAS Wave III (H05 + H06)."""
import hashlib, json, pathlib, sys

if len(sys.argv) < 5:
    print("usage: verify_wave3.py <b1.json> <b2.json> <n1.json> <n2.json>")
    sys.exit(2)

bb1 = pathlib.Path(sys.argv[1]).read_bytes()
bb2 = pathlib.Path(sys.argv[2]).read_bytes()
bn1 = pathlib.Path(sys.argv[3]).read_bytes()
bn2 = pathlib.Path(sys.argv[4]).read_bytes()
assert bb1 == bb2, "Wave III Blastema dual-pass mismatch!"
assert bn1 == bn2, "Wave III NOMOS dual-pass mismatch!"
sha_b = hashlib.sha256(bb1).hexdigest()
sha_n = hashlib.sha256(bn1).hexdigest()

db = json.loads(bb1.decode("utf-8"))
dn = json.loads(bn1.decode("utf-8"))

h5 = db["h5"]
h5r = {r["cond"]: r for r in h5["rows"]}
assert h5["k_drives_noniso"] is True
assert h5["k_beats_no_k"] is True
assert h5["repeated_holds_3gen"] is True
assert h5r["C3_BLASTEMA_NONISO_REGEN"]["canon_ovl_pm"] == 0
assert h5r["C3_BLASTEMA_NONISO_REGEN"]["alt_pm"] >= 950
assert h5r["C3_BLASTEMA_NONISO_REGEN"]["alt_pm"] > h5r["C1_NO_K_VIRGIN_CONTROL"]["alt_pm"]
assert h5r["C3_BLASTEMA_NONISO_REGEN"]["alt_pm"] > h5r["C0_FULL_CHECKPOINT_COPY"]["alt_pm"]
assert h5r["C2_BLASTEMA_ISO_REGEN"]["lerr"] == 0

h6 = dn["h6"]
assert h6["n_useful_laws"] == 7
assert h6["credit_identifies_k"] is True
assert h6["forage_saves_probes"] is True
assert h6["attn_selects_anc"] is True
assert h6["holo_liar_caught"] is True
assert all(l["useful"] is True and l["delta_pm"] > 0 for l in h6["laws"])

out = {
    "wave": "wave3",
    "oracle_pass": True,
    "blastema_sha256": sha_b,
    "nomos_sha256": sha_n,
    "h5_gate": h5["gate"],
    "h5_c3_alt_pm": h5r["C3_BLASTEMA_NONISO_REGEN"]["alt_pm"],
    "h5_c1_alt_pm": h5r["C1_NO_K_VIRGIN_CONTROL"]["alt_pm"],
    "h6_gate": h6["gate"],
    "h6_useful_laws": h6["n_useful_laws"],
    "h6_forage_probes_saved": next(l["probes_saved"] for l in h6["laws"] if l["law"] == "L6_FORAGE_LAW"),
}
out_p = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon-hereditas-a001\oracles\ORACLE-WAVE3.json")
out_p.parent.mkdir(parents=True, exist_ok=True)
out_p.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
print(f"WAVE3_ORACLE_PASS=True blastema={sha_b[:16]} nomos={sha_n[:16]}")
