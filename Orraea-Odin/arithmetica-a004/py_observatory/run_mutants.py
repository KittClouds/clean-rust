#!/usr/bin/env python
"""ARITHMETICA-a003 mutation campaign: break each operator on purpose in a scratch copy and record
which checks catch it (oracle, MARTYRIA verifiers, unit tests, hygiene). Scratch copies live under
C:/orraea-odin-target/arithmetica-a004/mutants; the real source is never touched."""
import os, sys, shutil, subprocess, json, re, struct
from concurrent.futures import ThreadPoolExecutor

PKG = r"C:\code land\clean-rust\Orraea-Odin\arithmetica-a004"
TGT = r"C:\orraea-odin-target\arithmetica-a004"
MUT = os.path.join(TGT, "mutants")
ORR = r"C:\code land\clean-rust\Orraea-Odin"
KITS = r"C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src"
FIX = os.path.join(TGT, "fixture", "a3_wave2_q16.bin")

MUTANTS = [
    ("M0_unmodified_control", "a3_test.odin", "package arithmetica_a004\n", "package arithmetica_a004\n", "no-op patch: the harness itself must not flag anything"),
    ("P1_bm_sign_flip", "a3_p_polyphase.odin",
     "				d = a3_gf257_add(d, a3_gf257_mul(C[j], s[i - j]))\n				steps^ += 1",
     "				d = a3_gf257_sub(d, a3_gf257_mul(C[j], s[i - j]))\n				steps^ += 1",
     "Berlekamp-Massey discrepancy sign flipped"),
    ("P2_lcm_last_fiber_only", "a3_p_polyphase.odin",
     "			acc = a3_poly_lcm(acc, res.fib_poly[f], lut)",
     "			acc = res.fib_poly[f]",
     "polynomial LCM replaced by the last fiber's polynomial"),
    ("P3_lcm_product_not_lcm", "a3_p_polyphase.odin",
     "			acc = a3_poly_lcm(acc, res.fib_poly[f], lut)",
     "			acc = a3_poly_mul(acc, res.fib_poly[f])",
     "polynomial LCM replaced by the plain product (degree inflation when fibers share factors)"),
    ("P4_no_training_check_refusal", "a3_p_polyphase.odin",
     "		if acc2 != 0 { res.code = P_VD_TRAIN_CHECK_FAIL; return }",
     "		if acc2 != 0 { res.code = P_VD_TRAIN_CHECK_FAIL }",
     "annihilator training check no longer refuses (claims a failed annihilator)"),
    ("P5_wrong_partition", "a3_p_polyphase.odin",
     "	return p_mod_small(i + a, m)",
     "	return p_mod_small((i >> 1) + a, m)",
     "fibers built from pairs of positions instead of residues mod m"),
    ("S1_sampler_never_base_1", "a3_s_sampling.odin",
     "			case S_C_U: var_a = u32(t.units[a3_rng_range(&rng, u32(t.phi))])",
     "			case S_C_U: var_a = u32(t.units[1 + a3_rng_range(&rng, u32(t.phi - 1))])",
     "uniform contract silently excludes base 1 (the a002 defect, reintroduced)"),
    ("S2_lcm_replaced_by_max", "a3_s_sampling.odin",
     "			nl := a3_lcm_u32(res.lcm_fail, r)",
     "			nl := res.lcm_fail if res.lcm_fail > r else r",
     "order LCM replaced by running maximum"),
    ("S3_failing_rule_wrong", "a3_s_sampling.odin",
     "	return half == N - 1",
     "	return half != 1",
     "failing-base test replaced by a^(r/2) != 1"),
    ("S4_authorize_on_stable_lcm", "a3_s_sampling.odin",
     "	guard_auth := n_distinct_units == t.phi",
     "	guard_auth := naive_claim",
     "saturation authorized because the finite-sample LCM stopped changing"),
    ("L1_gate_inequality_flipped", "a3_l_logospectra.odin",
     "	g[1] = 4 * one + 2 * c1w + d >= 0",
     "	g[1] = 4 * one + 2 * c1w + d <= 0",
     "one of the four unit-circle inequalities flipped"),
    ("L2_ar_coefficients_reversed", "a3_l_logospectra.odin",
     "			fit.ar_c[c] = l_frac_q24(l_det4(mm), D)",
     "			fit.ar_c[3 - c] = l_frac_q24(l_det4(mm), D)",
     "AR4 coefficient order reversed"),
    ("L3_denormalization_off_by_half", "a3_l_logospectra.odin",
     "	return (y * l_sq16(x_t) + 32768) >> 16",
     "	return (y * l_sq16(x_t)) >> 16",
     "rounding of the amplitude de-normalization removed"),
    ("D1_verification_is_authorization", "a3_d_dependency.odin",
     "		res.verified = ver\n		res.out_dig = d_seq_digest(res.pred[tr:64])",
     "		res.verified = res.authorized\n		res.out_dig = d_seq_digest(res.pred[tr:64])",
     "verification replaced by the faculty's own authorization (no independent check)"),
]


def sh(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def hygiene(src_dir):
    hits = 0
    for fn in os.listdir(src_dir):
        if not fn.endswith(".odin"):
            continue
        hot = re.match(r"a3_(p|s|l|d|m)_", fn) is not None
        for ln in open(os.path.join(src_dir, fn), encoding="utf-8"):
            code = re.sub(r"//.*$", "", ln)
            if re.search(r"\b(f16|f32|f64|float|complex32|complex64|complex128)\b", code, re.I): hits += 1
            if re.search(r"\bdo\b", code, re.I): hits += 1
            if hot and not re.match(r"\s*import\b", code) and ("/" in code or "%" in code): hits += 1
    return hits


def run_one(m):
    mid, fn, old, new, desc = m
    d = os.path.join(MUT, mid)
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    for sub in ("src", "cli_a004"):
        shutil.copytree(os.path.join(PKG, sub), os.path.join(d, sub))
    # scratch copies live outside the package: make the sibling-package imports absolute
    for f2 in os.listdir(os.path.join(d, "src")):
        q = os.path.join(d, "src", f2)
        if f2.endswith(".odin"):
            t = open(q, encoding="utf-8").read()
            t2 = t.replace('"../../', '"orr:')
            if t2 != t:
                open(q, "w", encoding="utf-8", newline="\n").write(t2)
    p = os.path.join(d, "src", fn)
    s = open(p, encoding="utf-8").read()
    n = s.count(old)
    res = dict(id=mid, file=fn, description=desc, patch_occurrences=n)
    if n != 1:
        res["error"] = "patch did not apply exactly once"
        return res
    open(p, "w", encoding="utf-8", newline="\n").write(s.replace(old, new))
    exe = os.path.join(d, "mut.exe")
    b = sh(["odin", "build", os.path.join(d, "cli_a004"), "-out:" + exe, "-o:minimal", "-define:A3_SRC_SHA=mutant_" + mid, "-collection:kitsune=" + KITS, "-collection:orr=" + ORR])
    res["build_rc"] = b.returncode
    if b.returncode != 0:
        res["build_err"] = (b.stdout + b.stderr)[-400:]
        return res
    run = os.path.join(d, "run1")
    r = sh([exe, "--all", "--threads", "6", "--fixture-dir", os.path.join(TGT, "fixture"), "--out", run])
    res["run_rc"] = r.returncode
    # hygiene
    res["caught_by_hygiene"] = hygiene(os.path.join(d, "src")) != 0
    # unit tests
    t = sh(["odin", "test", os.path.join(d, "src"), "-out:" + os.path.join(d, "t.exe"), "-o:minimal", "-collection:kitsune=" + KITS, "-collection:orr=" + ORR])
    res["caught_by_unit_tests"] = t.returncode != 0
    # MARTYRIA: any false-positive flag on the REAL-mode records means the semantic verifier noticed the broken operator
    mp = os.path.join(run, "a3_m.bin")
    if os.path.exists(mp):
        data = open(mp, "rb").read()
        flagged = {}
        for off in range(0, len(data), 64):
            rec = struct.unpack_from("<BBBBBBHIIIiiiiiQQQ", data, off)
            if rec[2] == 0 and (rec[10] | rec[11]) != 0:
                flagged[rec[1]] = flagged.get(rec[1], 0) + 1
        res["martyria_real_mode_flags_by_family"] = {["POLY", "S_LCM", "L_AR", "D_RESOLVE"][k]: v for k, v in flagged.items()}
        res["martyria_raw_flags_any"] = len(flagged) > 0
    # oracle
    rep = os.path.join(d, "oracle.json")
    env = dict(os.environ, AR3_FIXTURE=FIX)
    o = subprocess.run([sys.executable, "-I", "-B", os.path.join(PKG, "py_oracle", "verify_ar3.py"), run, rep], capture_output=True, text=True, env=env)
    res["oracle_rc"] = o.returncode
    if os.path.exists(rep):
        j = json.load(open(rep))
        res["oracle_failed_checks"] = [c["name"][:90] for c in j["checks"] if not c["pass"]]
        res["caught_by_oracle"] = len(res["oracle_failed_checks"]) > 0
        res["caught_by_martyria_verifier"] = any(c.startswith("M ") for c in res["oracle_failed_checks"])
    else:
        res["caught_by_oracle"] = True
        res["oracle_crash"] = (o.stderr or o.stdout)[-300:]
    return res


def main():
    os.makedirs(MUT, exist_ok=True)
    only = sys.argv[1:] 
    ms = [m for m in MUTANTS if not only or m[0] in only]
    with ThreadPoolExecutor(max_workers=3) as ex:
        out = list(ex.map(run_one, ms))
    json.dump(out, open(os.path.join(MUT, "MUTATION-RESULTS.json"), "w"), indent=1)
    for r in out:
        print(r["id"], {k: r.get(k) for k in ("build_rc", "run_rc", "caught_by_oracle", "caught_by_martyria_verifier", "caught_by_unit_tests", "caught_by_hygiene")})


main()
