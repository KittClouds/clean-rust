"""Breaks one line at a time in a private copy, rebuilds, and checks that the gates, the unit tests, the tamper sweep or
the independent checker notice. Built without optimisation, which takes a fifth of the time and
changes no result. A fault that does not compile does not count as noticed; one that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
T, O, K, W, L, R, Q, D = "src/types.odin src/octava.odin src/cat_core.odin src/wigner.odin src/leggett_garg.odin src/cat_codes_revival.odin src/requests.odin cold/cold.odin".split()
FAULTS = [
    ("root_skips_result", T, "	h := chain_mix(prev_root, r.result_u64)\n", "	h := prev_root\n"),
    ("root_skips_ops", T, " | u64(r.ops_u32) << 32", ""),
    ("root_skips_status", T, " | u64(r.status) << 8", ""),
    ("epoch_stands_still", T, "chain.epoch += 1", "chain.epoch += 0"),
    ("root_not_carried", T, "	chain.root = r.origin_root\n", ""),
    ("turn_loses_sign", O, "return {-x[3], x[0], x[1], x[2]}", "return {x[3], x[0], x[1], x[2]}"),
    ("quarter_turn_loses_sign", O, "y = {-y[2], -y[3], y[0], y[1]}", "y = {-y[2], y[3], y[0], y[1]}"),
    ("conjugate_sign", O, "return {x[0], -x[3], -x[2], -x[1]}", "return {x[0], -x[3], x[2], -x[1]}"),
    ("root_two_product", O, "x[1] + x[3], x[2] - x[0]}", "x[1] + x[3], x[0] - x[2]}"),
    ("divisible_too_often", O, "return ((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1 == 0", "return (x[0] ~ x[2]) & 1 == 0"),
    ("reduce_misses_odd_part", O, "odd |= (x[0] ~ x[2]) | (x[1] ~ x[3])", "odd |= x[0] ~ x[2]"),
    ("never_reduces", O, "	for s.sde > 0 {", "	for s.sde > 99 {"),
    ("norm_cross_term", O, "a * b - a * d + b * c + c * d", "a * b + a * d + b * c + c * d"),
    ("compare_without_doubling", O, "(dv * dv) << 1)", "(dv * dv))"),
    ("compare_wrong_side", O, "== (du > 0)", "== (du < 0)"),
    ("add_ignores_scale", O, "x.u << a + y.u << b", "x.u + y.u << b"),
    ("ceiling_one_too_high", O, "if s.sde >= SAFE_MAX_SDE &&", "if s.sde > SAFE_MAX_SDE &&"),
    ("coefficients_unchecked", O, "if c > SAFE_M_I128 || c < -SAFE_M_I128 {", "if c < -SAFE_M_I128 {"),
    ("norm_unchecked", O, "if u == i128(1) << uint(s.sde) && v == 0 else", "if v == 0 else"),
    ("stray_amplitudes_unchecked", O, "if c != 0 && i >= size_of_state(s) {", "if c != 0 && i >= SIZE {"),
    ("hadamard_adds_twice", O, "= a - b", "= a + b"),
    ("cnot_ignores_control", O, "if x >> control & 1 == 1 && x & bit == 0", "if x & bit == 0"),
    ("crz_ignores_target", O, "if (x >> control) & (x >> target) & 1 == 1", "if (x >> control) & 1 == 1"),
    ("qubits_unchecked", O, "if a >= s.n || b >= s.n {", "if a >= s.n {"),
    ("parity_ignores_mask", O, "uint(x) & mask) & 1)", "uint(x)) & 1)"),
    ("cat_misses_last_qubit", O, "for q in 1 ..< n_cat { apply_CNOT(s, 0, q) }", "for q in 1 ..< n_cat - 1 { apply_CNOT(s, 0, q) }"),
    ("coin_never_dies", K, "	if dead {\n", "	if dead && s.n == 9 {\n"),
    ("damping_eighth_turn", K, "o, e := overlap(&s, 2)", "o, e := overlap(&s, 1)"),
    ("overlap_scale", K, "2 * s.sde - 2", "2 * s.sde - 1"),
    ("purity_without_half", K, "{1 << uint(sde - 2) + m.u, m.v}", "{m.u, m.v}"),
    ("peek_never_looks", K, "if peek { apply_CNOT(&s, uint(min(from, 5)), 5) }", "if peek { apply_CNOT(&s, uint(min(from, 5)), 0) }"),
    ("sensor_skips_a_qubit", K, "for q in 0 ..< n { apply_Rz_octant(&s, q, 1) }", "for q in 1 ..< n { apply_Rz_octant(&s, q, 1) }"),
    ("syndrome_ignores_branches", K, "if !first && here != syndrome { return 0, false }", ""),
    ("repair_flips_the_majority", K, "if 2 * uint(bits_set(flip)) > n_cat { flip ~= all }", ""),
    ("repair_skips_a_qubit", K, "for q in 0 ..< n_cat {\n		if flip", "for q in 0 ..< n_cat - 1 {\n		if flip"),
    ("friend_forgets_cat", W, "	apply_CNOT(s, 1, 2)\n	if leak", "	if leak"),
    ("reversal_out_of_order", W, "	apply_CNOT(&s, 1, 2)\n	apply_CNOT(&s, 0, 1)\n", "	apply_CNOT(&s, 0, 1)\n	apply_CNOT(&s, 1, 2)\n"),
    ("reversal_taken_on_trust", W, "back := s.amp == start.amp && s.sde == 0", "back := true"),
    ("triplet_for_singlet", W, "	apply_X(s, 0)\n", ""),
    ("one_setting_off", W, "{6, 7}}", "{6, 1}}"),
    ("chsh_all_plus", W, "exact_neg(e) if i == 3 else e", "e"),
    ("leak_in_the_wrong_place", W, "	if leak { apply_CNOT(&box, 1, 4) }\n	a, b :=", "	if leak { apply_CNOT(&box, 4, 1) }\n	a, b :="),
    ("friend_not_undone", W, "			apply_CNOT(&s, 0, 1)\n			apply_rot_x", "			apply_rot_x"),
    ("asks_the_particle", W, "mask |= 1 << 3 // ask", "mask |= 1 << 4 // ask"),
    ("verdict_too_generous", W, "exact_cmp(total, 2) > 0", "exact_cmp(total, 1) > 0"),
    ("history_sign", L, "+ q[1] * q[2] - q[0] * q[2])", "+ q[1] * q[2] + q[0] * q[2])"),
    ("peek_after_the_end", L, "if peek && t < steps", "if peek && t < steps - 1"),
    ("bound_off_by_one", L, "bound := i64(terms - 2)", "bound := i64(terms - 1)"),
    ("phase_fault_as_bit_fault", R, "apply_Z(&s, uint(fault - 4))", "apply_X(&s, uint(fault - 4))"),
    ("cat5_coefficient", R, "10 * x * x", "5 * x * x"),
    ("perfect_ignores_phase", R, "(i + 5 * (x + z))", "(i + 5 * x)"),
    ("phase_pairs_do_not_cancel", R, "bits.count_ones(p.phases) & 1 == 0", "p.phases == 0"),
    ("cat_majority", R, "if 2 * uint(bits.count_ones(p.flips)) < n &&", "if uint(bits.count_ones(p.flips)) < 2 &&"),
    ("one_check_wrong", R, "0b00110 << g | 0b00110 >> (5 - g)", "0b00110 << g | 0b00010 >> (5 - g)"),
    ("logical_x_ignored", R, "return odd(flips) | odd(phases) << 1", "return odd(phases) << 1"),
    ("bias_unknown", R, "max(w[0], w[1], w[2], w[3])", "max(w[0], w[2], w[3])"),
    ("rates_unchecked", R, "	if i < 0 { return 0, .REFUSED_NON_UNITARY }\n", ""),
    ("revival_half_speed", R, "apply_CRz(&s, 0, 3, 2)", "apply_CRz(&s, 0, 3, 1)"),
    ("bath_one_way", R, "	for _ in 0 ..< ticks {\n		for r in ([2]u32{2, 6}) {", "	for _ in 0 ..< ticks {\n		for r in ([2]u32{2, 2}) {"),
    ("request_drops_a_rate", Q, " | u64(q.pz) << 48", ""),
    ("request_word_unchecked", Q, " || w >> 24 & 0xFF != 0", ""),
    ("snapshot_digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }", ""),
    ("snapshot_receipts_unchecked", D, "if string(mem.ptr_to_bytes(&again)) != string(kept) { return {}, .RECEIPT }", "_ = again"),
    ("snapshot_head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }", ""),
]


def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=20).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def attempt(fault):
    name, path, old, new = fault
    home = WORK / name
    shutil.rmtree(home, ignore_errors=True)
    for part in ("src", "cold", "cli", "tests"):
        shutil.copytree(PKG / part, home / part)
    if path:
        text = (home / path).read_text(encoding="utf8")
        if text.count(old) != 1:
            return name, f"the line to break was found {text.count(old)} times", False
        (home / path).write_text(text.replace(old, new), encoding="utf8", newline="\n")
    exe, out, tests = str(home / "catbox.exe"), str(home / "out"), str(home / "tests.exe")
    if run(ODIN, "build", str(home / "cli"), "-o:none", "-out:" + exe) != 0:
        return name, "does not compile", False
    if run(exe, out) != 0:
        return name, "gates", True
    if run(exe, out, "--tamper-sweep") != 0:
        return name, "tamper sweep", True
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", "-out:" + tests) != 0:
        return name, "tests do not compile", False
    if run(tests) != 0:
        return name, "unit tests", True
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_catbox.py"), out) != 0 else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(10) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
