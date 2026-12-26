"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker notice, cheapest first. The gates run in quick mode, with programs of up to three steps. A fault that
does not compile does not count as noticed; one that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
M, A, G, T, D, H = "src/machine.odin src/arena.odin src/targets.odin src/types.odin cold/cold.odin cli/hunt.odin".split()
FAULTS = [
    ("add_wraps", M, "return simd.saturating_add(a, b)", "return a + b"),
    ("shift_without_sign", M, "return transmute(Row)((u ~ SIGN) - SIGN)", "return transmute(Row)(u ~ (SIGN & u))"),
    ("encode_drops_operand", M, "u64(s.a) << 4 | u64(s.b)", "u64(s.a) << 4"),
    ("decode_reads_ahead", M, "int(a) >= LEAVES + i ||", "int(a) > LEAVES + i ||"),
    ("decode_ignores_tail", M, "if w != 0 { return {}, false }", ""),
    ("constant_missing", M, "CONSTANTS := [8]i8{0, 1, 2, 4, 8, 16, 32, 64}", "CONSTANTS := [8]i8{0, 1, 2, 4, 8, 16, 32, 32}"),
    ("print_ignores_half", M, "a ~ b ~ h2, c ~ d + h1", "a ~ b, h2 + h1"),
    ("census_keeps_the_largest", M, "for old == 0 || code < old {", "for old == 0 || code > old {"),
    ("census_forgets_when_crowded", M, "		at = (at + 1) & mask\n	}\n	return false", "		return true\n	}\n	return false"),
    ("walk_no_doubling", M, "return s.a <= s.b", "return s.a < s.b"),
    ("walk_no_reverse_difference", M, "return s.a != s.b", "return s.a < s.b"),
    ("walk_loses_loose_results", M, "> left { return }", ">= left && open != 0 { return }"),
    ("walk_wrong_order", M, "if step_number(next) <= step_number(s) { continue }", "if step_number(next) != step_number(s) { continue }"),
    ("walk_skips_an_operand", M, "for a in u8(0) ..= u8(at) {", "for a in u8(1) ..= u8(at) {"),
    ("machine_forgets_start", M, "h := mix(u64(states), u64(rank[128]))", "h := mix(u64(states), 0)"),
    ("machine_forgets_word_end", M, "return mix(h, word) | 1, states", "return h | 1, states"),
    ("machine_one_input", M, "		for i in 0 ..< d.n {\n			to :=", "		for i in 0 ..< 1 {\n			to :="),
    ("tie_counts", A, "simd.lanes_gt(right, others)", "simd.lanes_ge(right, others)"),
    ("register_carries_over", A, "		b.v[R] = Row(0)\n", ""),
    ("bar_too_eager", A, "if spare < 0 { return -1 }", "if spare < SIDE { return -1 }"),
    ("noise_off_by_one", A, "* 100 >> 64) < pct", "* 100 >> 64) <= pct"),
    ("wrong_lane_can_be_right", A, "(key + 1 + u8(below(rng, 15))) & 15", "(key + u8(below(rng, 15))) & 15"),
    ("walsh_row", A, "0xAAAA, 0xCCCC, 0xF0F0, 0xFF00", "0xAAAA, 0xCCCC, 0xF0F0, 0xFF10"),
    ("sign_leaks_into_parity", A, "if g == .PARITY { v = abs(v) }", ""),
    ("v2_level_fades", G, "(t.level + 8) >> 4", "(t.level + 8) >> 3"),
    ("v2_need_table", G, "18, 22, 26, 34", "18, 22, 30, 34"),
    ("v2_keeps_evidence", G, "t.key, t.evidence = u8(at), 0", "t.key = u8(at)"),
    ("signed_target_is_plain", G, "t.kind == .QST_V2_SIGNED", "false"),
    ("fading_faster", G, "* 16 - (p >> 2)", "* 16 - (p >> 1)"),
    ("one_strike", G, "case t.suspects & mask != 0:", "case (t.suspects | mask) & mask != 0:"),
    ("reservoir_fades_faster", G, "{ p -= p >> 2 }", "{ p -= p >> 1 }"),
    ("root_skips_bar", T, " | u64(r.search_bar) << 32", ""),
    ("root_skips_machines", T, "	h = mix(h, r.machines)\n", ""),
    ("parts_share_streams", T, "u64(part) << 32 | ", ""),
    ("levels_repeat", T, "u64(level) << 8, u64(i % each)", "u64(level) << 8, 0"),
    ("two_standard_errors", T, "sum * sum > 9 * squares", "sum * sum > 4 * squares"),
    ("loser_can_be_clear", T, "return sum > 0 && sum", "return sum"),
    ("mixed_games_allowed", T, " && paired &&", " &&"),
    ("digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }", ""),
    ("chain_unchecked", D, "if again != r { return {}, .CHAIN }", ""),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }", ""),
    ("replay_skipped", D, "if !replay(receipt_at(image, i)) { return {}, .REPLAY }", "_ = replay(receipt_at(image, i))"),
    ("replay_ignores_target", D, "if int(r.search_bar) != nm.play_target(q.target, search) || int(r.final_bar) != nm.play_target(q.target, final, theirs) { return false }", "nm.play_target(q.target, final, theirs)"),
    ("replay_ignores_verdict", D, "return r.verdict == want &&", "return want <= .REFUSED &&"),
    ("last_place_lost", H, "			sync.lock(&j.m)\n			for s in own { if s.hits > 0", "			sync.lock(&j.m)\n			for s in own[:KEEP - 8] { if s.hits > 0"),
    ("threads_skip_a_program", H, "codes[u:min(u + CHUNK, len(j.codes))]", "codes[u:min(u + CHUNK, len(j.codes)) - 1]"),
    ("champion_seen_finals", H, "nm.play(b, p, choice, 0), t.code}", "nm.play(b, p, choice, 0) % 100, t.code}"),
    ("undefeated_reads_finals", H, "case r.search_hits < r.search_bar:", "case r.final_hits < r.final_bar:"),
]


def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=60).returncode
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
    exe, out, tests = str(home / "nemesis.exe"), str(home / "out"), str(home / "tests.exe")
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", "-out:" + tests) != 0:
        return name, "does not compile", False
    if run(tests) != 0:
        return name, "unit tests", True
    if run(ODIN, "build", str(home / "cli"), "-o:speed", "-microarch:native", "-out:" + exe) != 0:
        return name, "does not compile", False
    if run(exe, out, "--tamper-sweep") != 0:
        return name, "tamper sweep", True
    if run(exe, out, "--quick") != 0:
        return name, "gates", True
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_nemesis.py"), out, "quick") != 0 else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(6) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
