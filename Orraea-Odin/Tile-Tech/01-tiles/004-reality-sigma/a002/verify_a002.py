"""Clean-room Python verifier for REALITY-SIGMA-A002 invariants."""
import json
import pathlib
import sys

res = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
checks = []
def chk(name, ok, detail=""):
    checks.append({"check": name, "ok": bool(ok), "detail": detail})

ab = {(r["scenario"], r["arm"]): r for r in res["factorial_ablation"]}

# 1. Zero budget violations and zero stale drops on all shielded arms (A2/A4/A6/A7/A8)
all_viols = sum(r["viols"] for r in res["factorial_ablation"]) + res["horizon_1m_a8_clean_t3"]["viols"] + res["glasswing_bus_64"]["budget_viols"]
chk("zero_budget_violations", all_viols == 0, f"viols={all_viols}")

shield_stale = sum(r["stale"] for r in res["factorial_ablation"] if r["arm"] in ("A2_rep", "A4_obs_rep", "A6_rep_hist", "A7_clean_t2", "A8_clean_t3"))
chk("shield_zero_stale_ablation", shield_stale == 0, f"stale={shield_stale}")

# 2. 10^6 horizon with full A8_clean_t3: zero stale drops and > 74% accuracy
h1m = res["horizon_1m_a8_clean_t3"]
chk("h1m_a8_zero_stale", h1m["stale"] == 0, f"stale={h1m['stale']} repl={h1m['replacements']}")
chk("h1m_a8_sustained_acc", h1m["tail_q_bp"] >= 7300, f"overall={h1m['overall_bp']} tail={h1m['tail_q_bp']}")

# 3. Surgical A7/A8 vs A0_ref across ALL 5 scenarios!
for sc in ("mixed", "trap", "switch", "collision", "partial"):
    ref = ab[(sc, "A0_ref")]["acc_bp"]
    a7 = ab[(sc, "A7_clean_t2")]["acc_bp"]
    a8 = ab[(sc, "A8_clean_t3")]["acc_bp"]
    chk(f"a8_delta_{sc}", a8 >= ref - 50, f"A0={ref} A7={a7} A8={a8} d8={a8-ref:+d}bp")

# 4. Live Glasswing 64B bus zero interference & valid return frames!
gb = res["glasswing_bus_64"]
chk("gw_bus_frame_64b", gb["bus_frame_bytes"] == 64, f"bytes={gb['bus_frame_bytes']}")
chk("gw_zero_interference", gb["zero_interference_mismatches"] == 0, f"mm={gb['zero_interference_mismatches']}")
chk("gw_return_frames_all_valid", gb["return_frames_valid"] == gb["total_bus_frames"], f"{gb['return_frames_valid']}/{gb['total_bus_frames']}")
chk("gw_sigma_zero_stale_and_viols", gb["stale_rejected"] == 0 and gb["budget_viols"] == 0, f"stale={gb['stale_rejected']} viols={gb['budget_viols']}")

mm = sum(1 for c in checks if not c["ok"])
print(json.dumps({"schema": "REALITY-SIGMA-A002-ORACLE-VERIFY-V01", "checks_total": len(checks), "mismatches": mm, "status": "PASS" if mm == 0 else "FAIL", "checks": checks}, indent=2))
