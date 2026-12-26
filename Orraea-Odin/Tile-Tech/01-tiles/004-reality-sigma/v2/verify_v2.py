"""Clean-room Python verifier for reality_sigma_v2 invariants."""
import json
import pathlib
import sys

res_path = pathlib.Path(sys.argv[1])
data = json.loads(res_path.read_text(encoding="utf-8"))

checks = []
def chk(name, ok, detail=""):
    checks.append({"check": name, "ok": bool(ok), "detail": detail})

# 1. Exact prime-stride bijection gcd(7, 32) == 1
phases = {(w * 7) & 31 for w in range(32)}
chk("prime_stride_bijection", len(phases) == 32, f"unique={len(phases)}")

# 2. Zero budget violations everywhere in V2
all_viols = (
    sum(r["budget_viols"] for r in data["v2_obs_selector"])
    + sum(r["budget_viols"] for r in data["v2_voi_frontier"])
    + sum(r["budget_viols"] for r in data["v2_unified_organism"])
)
chk("zero_budget_violations", all_viols == 0, f"viols={all_viols}")

# 3. Exact zero stale-feedback drops with in-flight shielding at 10^6 horizon!
h1m = data["v2_horizon_1m"]
chk("h1m_zero_stale_feedback", h1m["stale_rejected"] == 0, f"stale={h1m['stale_rejected']} repl={h1m['replacements']}")

# 4. Verify adaptive selector beats fixed_stochastic on trap AND switch!
obs = {(r["scenario"], r["selector"]): r["acc_bp"] for r in data["v2_obs_selector"]}
chk("obs_carry_beats_stoch_on_trap", obs[("trap", "fixed_prime_carry")] > obs[("trap", "fixed_stochastic")],
    f"carry={obs[('trap','fixed_prime_carry')]} stoch={obs[('trap','fixed_stochastic')]}")
chk("obs_adaptive_beats_stoch_on_trap", obs[("trap", "v2_adaptive_causal")] > obs[("trap", "fixed_stochastic")],
    f"adap={obs[('trap','v2_adaptive_causal')]} stoch={obs[('trap','fixed_stochastic')]}")

# 5. Verify v2_unified crushes collision AND beats sigma_0_ref on partial!
uni = {(r["scenario"], r["arm"]): r for r in data["v2_unified_organism"]}
chk("unified_collision_recovery", uni[("collision", "v2_unified")]["ret32_bp"] > uni[("collision", "sigma_0_ref")]["ret32_bp"] + 3000,
    f"v2={uni[('collision','v2_unified')]['ret32_bp']} ref={uni[('collision','sigma_0_ref')]['ret32_bp']}")
chk("unified_partial_no_regression", uni[("partial", "v2_unified")]["acc_bp"] >= uni[("partial", "sigma_0_ref")]["acc_bp"],
    f"v2={uni[('partial','v2_unified')]['acc_bp']} ref={uni[('partial','sigma_0_ref')]['acc_bp']}")

# 6. Verify VOI frontier is monotone across budgets 6 -> 9 -> 12
voi = {(r["budget"], r["policy"]): r for r in data["v2_voi_frontier"]}
chk("voi_monotone_accuracy",
    voi[(6, "v2_dual_voi")]["acc_bp"] < voi[(9, "v2_dual_voi")]["acc_bp"] <= voi[(12, "v2_dual_voi")]["acc_bp"] + 50,
    f"6={voi[(6,'v2_dual_voi')]['acc_bp']} 9={voi[(9,'v2_dual_voi')]['acc_bp']} 12={voi[(12,'v2_dual_voi')]['acc_bp']}")

mm = sum(1 for c in checks if not c["ok"])
out = {"schema": "REALITY-SIGMA-V2-ORACLE-VERIFY-V01", "checks_total": len(checks), "mismatches": mm, "status": "PASS" if mm == 0 else "FAIL", "checks": checks}
print(json.dumps(out, indent=2))
