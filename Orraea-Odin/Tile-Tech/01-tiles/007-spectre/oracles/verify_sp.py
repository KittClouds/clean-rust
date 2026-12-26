"""Clean-room independent Python exact-Fraction oracle verifier for spectre-a001."""
from fractions import Fraction
import csv, json, pathlib, sys

out_dir = pathlib.Path(sys.argv[1])
rec = json.loads((out_dir / "GATE-RECEIPT.json").read_text(encoding="utf-8"))
forge_rows = list(csv.DictReader((out_dir / "SP-A001-FORGE.csv").open(encoding="utf-8")))
deph_rows = list(csv.DictReader((out_dir / "SP-A001-DEPHASE.csv").open(encoding="utf-8")))
base_rows = list(csv.DictReader((out_dir / "SP-A001-BASELINES.csv").open(encoding="utf-8")))

# Clean-room Grover exact rational oracle
def grover_exact(n, n_iters):
    N = 1 << n
    amps = [Fraction(1, 1)] * N
    p2 = n
    out = []
    for _ in range(n_iters):
        amps[N - 1] = -amps[N - 1]
        S = sum(amps)
        amps = [S * 2 / N - a for a in amps]
        p2_sq = Fraction(1, 1 << p2)
        out.append((amps[N - 1] * amps[N - 1]) * p2_sq)
    return out

g3 = grover_exact(3, 3)
g4 = grover_exact(4, 4)

checks = {}
checks["abi_zero_padding_sizes"] = (
    rec["state_64_bytes"] == 64 and rec["op_16_bytes"] == 16 and
    rec["receipt_64_bytes"] == 64 and rec["core_bytes"] <= 16384 and
    rec["ocellus_slots_allocated"] == 0
)
checks["sp_g1_clifford_1000_i8_exact"] = (
    rec["sp_g1_clifford_1000"]["norm_viols"] == 0 and
    rec["sp_g1_clifford_1000"]["max_p2"] <= 4 and
    rec["sp_g1_clifford_1000"]["max_abs_amp"] <= 1
)
b = rec["sp_g2_baselines"]
checks["sp_g2_bell_4of4_and_z_blind"] = (b["bell_ok"] == 4 and b["bell_z_only"] == 2 and b["norm_viols"] == 0)
checks["sp_g2_grover_n3_exact"] = (Fraction(b["g3_it2_num"], b["g3_it2_den"]) == g3[1] == Fraction(121, 128))
checks["sp_g2_grover_n4_exact"] = (
    Fraction(b["g4_it3_num"], b["g4_it3_den"]) == g4[2] == Fraction(63001, 65536) and
    Fraction(b["g4_it4_num"], b["g4_it4_den"]) == g4[3] == Fraction(609961, 1048576)
)
f = rec["sp_g3_forge"]
checks["sp_g3_n2_24_and_n3_240"] = (f["n2_states"] == 24 and f["n3_states"] == 240 and f["n2_r1_admit"] is True and f["n2_r1_max"] == 4)
# Independent integer cross-multiplication check on SP-A001-FORGE.csv!
cgate_ok = True
for r in forge_rows:
    pairs = int(r["manifold_size"]) ** 2
    gl = int(r["gate_len"])
    d = int(r["delta_all"])
    exp_admit = (d * 20) > (gl * pairs)
    if (r["admitted"].lower() == "true") != exp_admit:
        cgate_ok = False
checks["sp_g3_cgate_1_20_exact_crossmul"] = cgate_ok
checks["sp_g3_saturation_admit_admit_halt"] = (f["n3_r1_admit"] is True and f["n3_r2_admit"] is True and f["n3_r3_admit"] is False)

dp = rec["sp_g4_dephase"]
nums = dp["it3_prime_nums"]
checks["sp_g4_zero_norm_viols_and_horizon"] = (dp["norm_viols"] == 0 and dp["horizon_collapsed"] is True and dp["horizon_norm_ok"] is True)
checks["sp_g4_strict_monotonic_decay_it3"] = all(nums[i] > nums[i + 1] for i in range(4))
checks["neg_controls_actually_violate_norm"] = (
    rec["neg_controls"]["naive_shift_norm_ok"] is False and
    rec["neg_controls"]["stoch_expected_norm"] > rec["neg_controls"]["stoch_exact_norm"]
)
checks["baseline_rows_exact_13"] = (len(base_rows) == 13)
checks["dephase_rows_exact_7"] = (len(deph_rows) == 7)

# Verify every baseline row matches clean-room oracle
for r in base_rows:
    q = Fraction(int(r["num"]), int(r["den"]))
    if r["task"] == "grover_n3_it1": assert q == g3[0]
    if r["task"] == "grover_n3_it2" and r["system"] == "spectre": assert q == g3[1]
    if r["task"] == "grover_n3_it3": assert q == g3[2]
    if r["task"] == "grover_n4_it1": assert q == g4[0]
    if r["task"] == "grover_n4_it2": assert q == g4[1]
    if r["task"] == "grover_n4_it3" and r["system"] == "spectre": assert q == g4[2]
    if r["task"] == "grover_n4_it4": assert q == g4[3]

out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
    "n4_it4_true_exact": f"{g4[3].numerator}/{g4[3].denominator}",
    "it3_prime_decay_pct": [round(100.0 * x / (256 * 65536), 4) for x in nums],
    "pow2_alias_64_vs_128_it3_pct": [
        round(100.0 * dp["pow2_alias_64_it3"] / (256 * 65536), 4),
        round(100.0 * dp["pow2_alias_128_it3"] / (256 * 65536), 4),
    ],
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
