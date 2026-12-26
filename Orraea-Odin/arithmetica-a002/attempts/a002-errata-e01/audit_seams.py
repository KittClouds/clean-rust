"""READ-ONLY scientific-seam audit of sealed ARITHMETICA-a002 (run1). Mutates nothing.
Run: python -I -B audit_seams.py
"""
import json, math, pathlib, re, struct
from collections import defaultdict

RUN = pathlib.Path(r"C:\orraea-odin-target\arithmetica-a002\run1")
FIX = pathlib.Path(r"C:\orraea-odin-target\arithmetica-a002\fixture\ar2_wave2_q16.bin")
SRC = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\arithmetica-a002\src")
OUT = pathlib.Path(__file__).with_name("AUDIT-SEAMS-E01.json")
REC = "<BBBBBBHIIIiiiiiQQQ"

def load(bn):
    return list(struct.iter_unpack(REC, (RUN / f"ar2_{bn}.bin").read_bytes()))

def cell(rs, f):
    xs = [f(r) for r in rs]
    n = len(xs); m = sum(xs) / n
    sd = math.sqrt(sum((x - m) ** 2 for x in xs) / (n - 1))
    return m, sd / math.sqrt(n)

res = {}

# ---------------- B5 ----------------
b5 = load("b5")
ARMS = ["A x/None", "B x/invsqrt", "C logx/None", "D logx/invsqrt"]
EVS = ["Lag1", "AR4", "GEMINI_K2", "Synth", "ActualCheb"]
cells = defaultdict(list)
for r in b5:
    cells[(r[1], r[2])].append(r)
b5r = {}
for e, en in enumerate(EVS):
    row = {}
    for a, an in enumerate(ARMS):
        m1, s1 = cell(cells[(a, e)], lambda r: r[10])   # metric_a = 1-step MAE Q10
        ma, sa = cell(cells[(a, e)], lambda r: r[11])   # metric_b = autonomous MAE Q10
        row[an] = {"onestep": round(m1, 1), "onestep_se": round(s1, 1), "auton": round(ma, 1), "auton_se": round(sa, 1)}
    b5r[en] = row
res["b5_table_columns"] = "metric_a=1-step MAE (Q10 physical units), metric_b=autonomous MAE; each cell independent random windows"
res["b5_table"] = b5r
# D vs C and D vs A/B significance (independent cells -> unpaired z)
z = {}
for en in EVS[:3] + EVS[4:]:
    d = b5r[en]["D logx/invsqrt"]; c = b5r[en]["C logx/None"]; a = b5r[en]["A x/None"]; b = b5r[en]["B x/invsqrt"]
    def zz(x, y, k): return round((x[k] - y[k]) / math.hypot(x[k + "_se"], y[k + "_se"]), 2)
    z[en] = {"D-C onestep z": zz(d, c, "onestep"), "D-C auton z": zz(d, c, "auton"),
             "B-A onestep z": zz(b, a, "onestep"), "B-A auton z": zz(b, a, "auton"),
             "D_minus_C_pct_onestep": round(100 * (d["onestep"] - c["onestep"]) / c["onestep"], 2),
             "C_minus_A_pct_onestep": round(100 * (c["onestep"] - a["onestep"]) / a["onestep"], 2)}
res["b5_unpaired_z"] = z
# ActualCheb vs Lag1 identity (same seeds -> same windows)
ident = {}
for a in range(4):
    l = {r[7]: r for r in cells[(a, 0)]}; c = {r[7]: r for r in cells[(a, 4)]}
    ident[ARMS[a]] = {"records": len(l), "onestep_identical": sum(1 for s in l if l[s][10] == c[s][10]),
                      "auton_identical": sum(1 for s in l if l[s][11] == c[s][11])}
res["b5_actualcheb_vs_lag1_per_record"] = ident
# GEMINI gate is data-independent?
res["b5_off_circle_rejects_distinct_values_all_evals"] = sorted({r[13] for r in b5})
res["b5_gemini_gate_inputs_in_source"] = [m.group(0) for m in re.finditer(r"ar2_gemini_unit_circle_(?:q10|cert)\([^)]*\)", (SRC / "ar2_b4_b5_wave2.odin").read_text())]
res["b5_gemini_auton_lt_onestep_cells"] = [f"{an}:{en}" for en in ["GEMINI_K2"] for an in ARMS if b5r[en][an]["auton"] < b5r[en][an]["onestep"]]

# Domain confound from fixture
raw = FIX.read_bytes()
nl, ng = struct.unpack_from("<II", raw, 8)
off = 32 + nl * 4 * 2
psi_lin = struct.unpack_from(f"<{nl}i", raw, off)
off += nl * 4 * 2
psi_log = struct.unpack_from(f"<{ng}i", raw, off)
u0 = math.log(2.0); du = (math.log(1601.0) - u0) / (ng - 1)
xs_log = [min(1601, max(2, int(round(math.exp(u0 + i * du))))) for i in range(ng)]
def lag1(series, lo=24, hi=48):
    out = []
    for s in range(len(series) - 48):
        w = series[s:s + 48]
        out.append(sum(abs(w[t] - w[t - 1]) for t in range(lo, hi)) / (hi - lo) / 64.0)  # Q16->Q10
    return out
lin = lag1(psi_lin); log = lag1(psi_log)
dups = sum(1 for i in range(1, ng) if xs_log[i] == xs_log[i - 1])
win_x = [sum(xs_log[s:s + 48]) / 48 for s in range(ng - 48)]
dx = [(xs_log[s + 47] - xs_log[s]) / 47 for s in range(ng - 48)]
res["b5_domain"] = {
    "lag1_onestep_all_linear_windows_Q10": round(sum(lin) / len(lin), 1),
    "lag1_onestep_all_log_windows_Q10": round(sum(log) / len(log), 1),
    "log_grid_duplicate_integer_x_fraction": round(dups / (ng - 1), 3),
    "mean_window_x_linear": round(sum(2 + (s + 24) for s in range(nl - 48)) / (nl - 48), 1),
    "mean_window_x_log": round(sum(win_x) / len(win_x), 1),
    "mean_dx_per_step_linear": 1.0,
    "mean_dx_per_step_log": round(sum(dx) / len(dx), 2),
}

# ---------------- B3 ----------------
NS = {15: 1, 21: 1, 51: 1, 85: 2, 291: 1}
def analyse(N):
    units = [g for g in range(1, N) if math.gcd(g, N) == 1]
    def order(g):
        r, c = 1, g % N
        while c != 1: c = c * g % N; r += 1
        return r
    fails = {g: order(g) for g in units if (order(g) % 2 == 1) or pow(g, order(g) // 2, N) == N - 1}
    lam_fail = 1
    for o in fails.values(): lam_fail = math.lcm(lam_fail, o)
    # exact sampler distribution (Odin: a0 uniform [2,N-2]; bump to next coprime, wrap to 2 at a>=N)
    mass = defaultdict(float)
    for a0 in range(2, N - 1):
        a = a0
        while math.gcd(a, N) != 1:
            a += 1
            if a >= N: a = 2
        mass[a] += 1.0 / (N - 3)
    F = list(fails)
    def p_full(k, dist):
        q = 1.0 - sum(dist.get(g, 0.0) for g in F)
        tot = 0.0
        n = len(F)
        for mask in range(1 << n):
            H = [F[i] for i in range(n) if mask >> i & 1]
            l = 1
            for g in H: l = math.lcm(l, fails[g])
            if l != lam_fail: continue
            pe = 0.0
            for sub in range(1 << len(H)):
                T = [H[i] for i in range(len(H)) if sub >> i & 1]
                pe += (-1) ** (len(H) - len(T)) * (q + sum(dist.get(g, 0.0) for g in T)) ** k
            tot += pe
        return tot
    uni = {g: 1.0 / len(units) for g in units}
    return {"N": N, "phi": len(units), "fail_bases": sorted(fails), "lambda_fail": lam_fail,
            "support_excludes_fail_bases": sorted(g for g in F if mass.get(g, 0.0) == 0.0),
            "sampler_mass_on_fail_bases": round(sum(mass.get(g, 0.0) for g in F), 5),
            "uniform_mass_on_fail_bases": round(len(F) / len(units), 5),
            "P_exact_k16_biased": round(p_full(16, mass), 4), "P_exact_k64_biased": round(p_full(64, mass), 4),
            "P_exact_k16_uniform_unit_group": round(p_full(16, uni), 4), "P_exact_k64_uniform_unit_group": round(p_full(64, uni), 4),
            "P_exact_k1000_biased": round(p_full(1000, mass), 4)}
b3 = load("b3")
emp = {}
cb = defaultdict(list)
for r in b3: cb[(r[1], r[2])].append(r)
Nlist = [21, 15, 85, 51, 291]
b3r = {}
for w, N in enumerate(Nlist):
    d = analyse(N)
    d["empirical_exact_k16"] = round(sum(1 for r in cb[(w, 1)] if r[4] == 1) / 1024, 4)
    d["empirical_exact_k64"] = round(sum(1 for r in cb[(w, 2)] if r[4] == 1) / 1024, 4)
    b3r[str(N)] = d
res["b3"] = b3r

# ---------------- B6 ----------------
b6 = load("b6")
c6 = defaultdict(list)
for r in b6: c6[(r[1], r[2])].append(r)
dw_eq = {}
for a in range(7):
    rs = c6[(a, 0)]
    dw_eq[a] = sum(1 for r in rs if r[11] == min(r[10], 6))
res["b6_depwoken_awakened_equals_min_reachable_budget"] = {str(a): f"{v}/1024" for a, v in dw_eq.items()}
src6 = (SRC / "ar2_b6_wave3.odin").read_text()
res["b6_seed_deps_hardcoded_16_slot_table"] = "seed_deps := [16]u8{" in src6
res["b6_src_references_AR2_DEPENDENCY_INDEX"] = any("DEPENDENCY-INDEX" in p.read_text() or "dependency_index" in p.read_text().lower()
                                                  for p in SRC.glob("*.odin"))
res["b6_awakened_definition"] = "awakened += 1 iff (seed_deps[slot] & cap_mask) != 0 -- a bitmask intersection, not a solved question"
res["b6_capmask_assigned_by_arm_in_source"] = True

# ---------------- B2 ----------------
b2 = load("b2")
c2 = defaultdict(dict)
for r in b2: c2[(r[1], r[3] if False else r[7])][r[2]] = r
same = sum(1 for k, v in c2.items() if k[0] < 3 and v[1][10] == v[2][10] and v[1][4] == v[2][4])
tot = sum(1 for k in c2 if k[0] < 3)
res["b2_polyphase_vs_intervaleye_identical_records"] = f"{same}/{tot}"

OUT.write_text(json.dumps(res, indent=2) + "\n", encoding="utf-8")
print(json.dumps(res, indent=2))
