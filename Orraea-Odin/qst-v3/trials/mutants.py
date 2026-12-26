"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker (in quick mode) notice, cheapest first. A fault that does not compile does not count as noticed; one
that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
P, O, T, R, S, W, D = "src/parity.odin src/one_hot.odin src/types.odin src/rivals.odin src/tournaments.odin src/walsh.odin cold/cold.odin".split()
FAULTS = [
    ("walsh_row", W, "0xFFFF_FFFF_0000_0000}", "0xFFFF_FFFF_0001_0000}"),
    ("sign_dropped_at_start", P, "sign == .EITHER && score[best] < 0", "false"),
    ("start_ignores_size", P, "abs(v) if sign == .EITHER else v", "v"),
    ("skip_too_eager", P, "i32(K) - 4 * d {", "i32(K) - 4 * d + 2 {"),
    ("skip_leaves_evidence", P, "if s.top != 0 { s.as_is, s.turned, s.top = 0, 0, 0 }", "s.top = 0"),
    ("skip_ignores_level", P, "	follow(&s.level, &s.seen, d * SHARE, window_of(K))\n	if !eager && i32(s.top) <= i32(K) - 4 * d {\n", "	if !eager && i32(s.top) <= i32(K) - 4 * d {\n		follow(&s.level, &s.seen, 0, window_of(K))\n"),
    ("no_floor", P, "e = simd.max(Row(0), e + rows[i] - Row(own))", "e = e + rows[i] - Row(own)"),
    ("turned_scored_as_is", P, "e - rows[i] - Row(own)", "e + rows[i] - Row(own)"),
    ("known_sign_ignored", P, "	if sign == .EITHER {\n		for &e, i in b", "	if sign <= .KNOWN {\n		for &e, i in b"),
    ("change_one_too_early", P, "	if top > need {", "	if top >= need {"),
    ("change_forgets_all", P, "over := top - need\n", "over := top\n"),
    ("old_answer_forgotten", P, "s.turned[old] = max(0, need - over) } else { s.as_is[old] = max(0, need - over) }", "s.turned[old] = 0 } else { s.as_is[old] = 0 }"),
    ("new_answer_keeps_evidence", P, "if new_turned { s.turned[new] = 0 } else { s.as_is[new] = 0 }", ""),
    ("top_not_renewed", P, "		s.top = simd.reduce_max(high)\n		return s.key, 1", "		s.top = 0\n		return s.key, 1"),
    ("turned_code_lost", P, "for &c in s.code { c = ~c }", ""),
    ("slow_window", P, "24 if K == 16 else 8 }", "24 if K == 16 else 64 }"),
    ("start_not_a_mean", P, "w = min(seen^ + 3, window)", "w = window"),
    ("need_table", P, "NEED := [65]i16{2, 3, ", "NEED := [65]i16{2, 4, "),
    ("need_uncapped", P, "return min(need, 40) when K == 16 else need", "return need"),
    ("level_index", P, "level >> 9, 0, 64", "level >> 8, 0, 64"),
    ("hit_takes_nothing", O, "e = max(0, e - gain)", "e = max(0, e)"),
    ("hot_change_forgets", O, "for &e in s.evidence { e = max(0, e - over) }", "s.evidence = 0"),
    ("hot_old_answer_forgotten", O, "s.evidence[s.answer & 15] = max(0, HIT_NEED - over)", ""),
    ("hot_level_before_change", O, "(0 if k == s.answer else 65536)", "(65536 if k == s.answer else 0)"),
    ("hot_window", O, "MISS_SHIFT :: 7", "MISS_SHIFT :: 6"),
    ("gain_table", O, "GAIN := [65]i32{", "GAIN := [65]i32{1 + "),
    ("root_skips_level", T, "	h = mix(h, u64(r.level))\n", ""),
    ("root_skips_status", T, "u64(r.status) << 8 | ", ""),
    ("input_unchecked", T, "input > (15 if t.mode == .ONE_HOT else 65535)", "input > (15 if t.mode == .ONE_HOT else 1 << 50)"),
    ("answer_hides_turn", T, "u64(key) | u64(p.is_turned) << 8", "u64(key)"),
    ("change_misses_turn", T, "(key != before || turned != p.is_turned)", "key != before"),
    ("refusal_not_counted", T, "	chain.epoch += 1\n", "	chain.epoch += u64(r.status != .REFUSED)\n"),
    ("v2_need_table", R, "18, 22, 26, 34", "18, 22, 30, 34"),
    ("v2_keeps_evidence", R, "	s.evidence = 0\n	s.top = 0\n}", "	s.top = 0\n}"),
    ("v2_signed_is_plain", R, "return v if signed else abs(v)", "return abs(v)"),
    ("one_strike", R, "case s.suspects & bit != 0:", "case (s.suspects | bit) & bit != 0:"),
    ("tie_is_an_answer", R, "if many == 1 else CLIPPED_NONE", "if many >= 1 else CLIPPED_NONE"),
    ("clipped_ceiling", R, "min(16, v + (8", "min(12, v + (8"),
    ("noise_off_by_one", S, "* 100 >> 64) < pct", "* 100 >> 64) <= pct"),
    ("turning_never", S, "turned = turning && below(&rng, 2) == 1", "turned = turning && below(&rng, 2) == 2"),
    ("noise_does_not_change", S, "if chance(&rng, pct if t < TICKS / 2 else late) { mask", "if chance(&rng, pct) { mask"),
    ("score_of_another_rule", S, "count(&out.v3_known, e, got == key, n)", "count(&out.v3_known, e, s.key == key, n)"),
    ("two_standard_errors", S, "sum * sum > 9 * squares", "sum * sum > 4 * squares"),
    ("loser_can_be_clear", S, "return sum > 0 && sum", "return sum"),
    ("nemesis_other_streams", S, "u64(pct) << 8, u64(n)", "u64(pct) << 8, u64(n + 1)"),
    ("digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, {}, .DIGEST }", ""),
    ("replay_unchecked", D, "if mem.compare_ptrs(&again, &r, 64) != 0 { return {}, {}, .REPLAY }", ""),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, {}, .HEADER }", ""),
    ("mode_unchecked", D, "if mode > u32(max(q3.Mode)) { return {}, {}, .HEADER }", ""),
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
    exe, out, tests = str(home / "qst-v3.exe"), str(home / "out"), str(home / "tests.exe")
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", "-out:" + tests) != 0:
        return name, "does not compile", False
    if run(tests) != 0:
        return name, "unit tests", True
    if run(ODIN, "build", str(home / "cli"), "-o:speed", "-microarch:native", "-out:" + exe) != 0:
        return name, "does not compile", False
    if run(exe, out, "--tamper-sweep") != 0:
        return name, "tamper sweep", True
    if run(exe, out) != 0:
        return name, "gates", True
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_qst_v3.py"), out, "quick") != 0 else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(6) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
