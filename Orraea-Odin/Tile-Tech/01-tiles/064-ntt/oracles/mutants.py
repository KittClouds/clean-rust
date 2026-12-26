"""Breaks a copy of the package in one place at a time and records which check notices.
Usage: python -I -B mutants.py [names...]    Results: C:/orraea-odin-target/ntt/mutants/MUTANTS.json"""
import json, os, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

PKG = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = "C:/orraea-odin-target/ntt/mutants"
FLAGS = ["-o:speed", "-microarch:native"]
T, F, C, S, P, B = (f"src/{n}.odin" for n in ("types", "field", "ntt_core", "conv_stream", "poly", "bigint"))
K = "cold/cold.odin"
MUTANTS = [
    ("control", F, "", ""),
    ("reduce_top_word_added", F, "p1_add(p1_sub(lo, top),", "p1_add(p1_add(lo, top),"),
    ("lanes_carry_lost", F, "+ simd.shr(u, HALF)", ""),
    ("lanes_borrow_edge", F, "simd.lanes_lt(a, b), Lanes(32", "simd.lanes_le(a, b), Lanes(32"),
    ("p1_add_edge", F, "((0 - u64(a < short)) >> 32)", "((0 - u64(a <= short)) >> 32)"),
    ("p2_sub_correction", F, "return a - b - ((0 - u64(a < b)) >> 30)", "return a - b - ((0 - u64(a < b)) >> 31)"),
    ("lanes_p2_low_word", F, "m - top + transmute(Lanes)simd.lanes_ne(lo, Lanes(0))", "m - top"),
    ("garner_edge", F, "if v > HALF_P1P2 else", "if v >= HALF_P1P2 else"),
    ("admission_edge", F, "if v >= i128(p) ||", "if v > i128(p) ||"),
    ("harvey_scale_off", F, "* Q_NINV16) }", "* Q_NINV16 + 1) }"),
    ("route_one_prime_edge", C, "if bound <= u128(HALF_P1) else", "if bound < u128(HALF_P1) else"),
    ("route_two_prime_edge", C, "|| bound > HALF_P1P2 {", "|| bound > HALF_P1P2 + 1 {"),
    ("bound_can_wrap", C, "> 128 { return max(u128), false }", "> 256 { return max(u128), false }"),
    ("inverse_roots", C, "p.zeta_inv[k] = P1 - p.zeta[m]", "p.zeta_inv[k] = p.zeta[m]"),
    ("harvey_not_folded", C, "u = min(u, u - TWO_Q)", "u = min(u, u - 1)"),
    ("size_check", C, "n & (n - 1) == 0 && n <=", "n <="),
    ("filter_forgets", S, "			copy(f.history, x[start:][:f.hop])\n			muls +=", "			muls +="),
    ("filter_bound_ignores_past", S, "l1_norm(f.history) + l1_norm(x)", "l1_norm(x)"),
    ("tie_not_flagged", S, "tied = true", "tied = false"),
    ("delay_last_of_ties", S, "if v > out[best]", "if v >= out[best]"),
    ("hankel_row", S, "logn, n - 1, .HANKEL", "logn, n, .HANKEL"),
    ("swifft_key_scaled_twice", S, "k = u16(q_mont_red(u32(k) * R2_Q16))", "k = u16(q_mont_red(q_mont_red(u32(k) * R2_Q16) * R2_Q16))"),
    ("newton_sign", P, "v = p1_sub(0, e[i])", "v = e[i]"),
    ("remainder_not_wrapped", P, "for v, i in a[n:] {", "for v, i in a[len(a):] {"),
    ("monic_wrap", P, "f[0] = p1_sub(f[0], 1)", "f[0] = p1_sub(f[0], 0)"),
    ("zero_constant_term", P, "p1_canon(b[0]) == 0 {", "b[0] == 0 {"),
    ("big_carry_lost", B, "carry1 + u64(t >> 64)", "carry1"),
    ("negative_zero", B, "&& len(product.words) > 0", ""),
    ("epoch_gap", T, "r.state_epoch != receipts[i - 1].state_epoch + 1", "r.state_epoch == receipts[i - 1].state_epoch"),
    ("receipt_field_uncovered", T, "if i != 5 { h", "if i != 5 && i != 6 { h"),
    ("checksum_ignored", K, "data[len(body):]) != 0 {", "data[len(body):]) != 0 && false {"),
    ("spare_bytes_ignored", K, "if b != 0 { return false }", "if b != 0 { }"),
]


def run(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=120).returncode
    except subprocess.TimeoutExpired:
        return -1


def trial(m):
    name, path, old, new = m
    d = f"{OUT}/{name}"
    for sub in ("src", "cold", "tests", "cli"):
        shutil.copytree(f"{PKG}/{sub}", f"{d}/{sub}")
    text = open(f"{d}/{path}", encoding="utf-8").read()
    assert old == "" or text.count(old) == 1, f"{name}: {text.count(old)} places"
    open(f"{d}/{path}", "w", encoding="utf-8", newline="\n").write(text.replace(old, new) if old else text)
    r = {"name": name, "tests": run(["odin", "test", f"{d}/tests", *FLAGS, f"-out:{d}/t.exe"]) != 0}
    if run(["odin", "build", f"{d}/cli", *FLAGS, f"-out:{d}/c.exe"]):
        return r | {"gates": "does not build", "oracle": "not run"}
    r["gates"] = run([f"{d}/c.exe", "--out-dir", f"{d}/run"]) != 0
    r["oracle"] = run([sys.executable, "-I", "-B", f"{PKG}/oracles/verify_ntt.py", f"{d}/run"]) != 0
    return r


if __name__ == "__main__":
    chosen = [m for m in MUTANTS if len(sys.argv) == 1 or m[0] in sys.argv[1:] or m[0] == "control"]
    shutil.rmtree(OUT, ignore_errors=True)
    with ThreadPoolExecutor(5) as pool:
        rows = list(pool.map(trial, chosen))
    broken = [r for r in rows if r["name"] != "control"]
    missed = [r["name"] for r in broken if not (r["tests"] or r["gates"] or r["oracle"])]
    unbuilt = [r["name"] for r in broken if r["gates"] == "does not build"]
    clean = not any(rows[0][k] for k in ("tests", "gates", "oracle"))
    json.dump(dict(rows=rows, complete=len(chosen) == len(MUTANTS), control_clean=clean, breakages=len(broken), caught=len(broken) - len(missed),
                   missed=missed, not_built=unbuilt), open(f"{OUT}/MUTANTS.json", "w"), indent=1)
    for r in rows:
        print(f"{r['name']:<27} tests={r['tests']!s:<6} gates={r['gates']!s:<6} oracle={r['oracle']}")
    print(f"NTT_MUTANTS control_clean={clean} caught={len(broken) - len(missed)}/{len(broken)} missed={missed} not_built={unbuilt}")
    sys.exit(0 if clean and not missed and not unbuilt else 1)
