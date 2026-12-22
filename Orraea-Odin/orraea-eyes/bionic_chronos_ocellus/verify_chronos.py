"""Clean-room Python verifier for bionic-chronos-ocellus-a001."""
import json
import pathlib
import sys

rcpt = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
checks = []
def chk(name, ok, detail=""):
    checks.append({"check": name, "ok": bool(ok), "detail": detail})

# CR-G0 sizes
sz = rcpt["sizes"]
chk("sizes_exact_16_32_64", sz["event_16"] == 16 and sz["motion_32"] == 32 and sz["ocellus_receipt_64"] == 64, str(sz))

# CR-G1 HDR scaling + stasis
g1 = rcpt["g1_dvs_ttfs"]
chk("g1_hdr_5_of_5", g1["hdr_scale_matches"] == 5, str(g1))
chk("g1_stasis_zero_spikes", g1["stasis_spikes"] == 0 and g1["stasis_skips"] == 10000, str(g1))

# CR-G2 Jeffress exact recovery of tau_true = 2 ticks/ch = 512 Q8
g2 = rcpt["g2_jeffress"]
chk("g2_jeffress_exact_512", g2["tau_q8"] == 512 and g2["belnap"] == 1 and g2["motion_kind"] == 1, str(g2))

# CR-G3 Micro-saccade exact static edge recovery (x=3 -> 4 across 8 rows = 8 edges, plus border? check >0 and 0 false exo)
g3 = rcpt["g3_microsaccade"]
chk("g3_troxler_and_exo", g3["troxler_spikes"] == 0 and g3["static_edges"] == 8 and g3["static_exo"] == 0 and g3["exo_detected"] == 1, str(g3))

# CR-G4 Looming projective TTC exact match: 40 * 10 / (50 - 40) = 40
r1 = 40 + 40
r2 = 50 + 50
ttc_py = (r1 * (20 - 10)) // (r2 - r1)
g4 = rcpt["g4_looming_cold_h"]
chk("g4_ttc_exact", g4["ttc_ticks"] == ttc_py and g4["motion_kind"] == 2, f"py={ttc_py} odin={g4['ttc_ticks']}")
chk("g4_cold_h_selective_tamper", g4["cold_opened"] and g4["reopen_payload_bytes"] == 0 and g4["chunks_read"] == 1 and g4["exact_match"] and g4["lossy_refused"] and g4["tamper_refused"], str(g4))

# CR-G5 governance + ABI v2 (.Bionic_Chronos = 7)
g5 = rcpt["g5_governance"]
chk("g5_cbwa_and_abi_v2", all([
    g5["contingent_sandbox_allowed"], g5["contingent_commit_blocked"],
    g5["proven_commit_allowed"], g5["secret_blocked"], g5["exceeded_blocked"],
    g5["abi_v2_ok"], g5["ocellus_kind"] == 7, g5["belnap"] == "True",
]), str(g5))

mm = sum(1 for c in checks if not c["ok"])
print(json.dumps({
    "schema": "BIONIC-CHRONOS-OCELLUS-A001-ORACLE-VERIFY-V01",
    "checks_total": len(checks),
    "mismatches": mm,
    "status": "PASS" if mm == 0 else "FAIL",
    "checks": checks,
}, indent=2))
if mm != 0:
    sys.exit(1)
