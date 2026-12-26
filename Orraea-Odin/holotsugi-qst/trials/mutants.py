"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker (in quick mode) notice, cheapest first. A fault that does not compile does not count as noticed; one
that never ends does.
Two at a time, because each one runs a compiler.
Usage: python -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
H, B, T, R, S, D = "src/sheet.odin src/body.odin src/types.odin src/rivals.odin src/tournaments.odin cold/cold.odin".split()
FAULTS = [
    ("another_law", H, "{{-1, 0}, {0, 0}, {1, 0}, {0, 1}}", "{{-1, 0}, {0, 0}, {1, 0}, {0, 2}}"),
    ("shape_of_no_law", H, "{{-3, 1}, {0, 0}, {0, 3}, {3, 1}}", "{{-3, 1}, {0, 0}, {0, 3}, {3, 2}}"),
    ("law_heard_twice", H, "SEATS := [4]int{4, 4, 4, 1}", "SEATS := [4]int{4, 4, 4, 2}"),
    ("open_edge", H, "return v >> n & low | v << (8 - n) &~ low", "return v >> n & low"),
    ("carry_lost", H, "plane ~ carry, plane & carry", "plane ~ carry, 0"),
    ("comparison_reversed", H, "more = plane &~ b[i]", "more = b[i] &~ plane"),
    ("rows_do_not_turn", H, "row << 1 | row >> 7", "row << 1"),
    ("follow_when_worse", B, "follow := at_most(q, p)", "follow := at_most(p, q)"),
    ("never_curious", B, "calm & at_most(q, all_cells(4))", "calm & at_most(q, all_cells(0))"),
    ("too_curious", B, "calm & at_most(q, all_cells(4))", "calm & at_most(q, all_cells(5))"),
    ("one_as_calm", B, "one & at_most(q, all_cells(3))", "one & at_most(q, all_cells(4))"),
    ("near_tie_follows", B, "		follow &~= p[0] &~ (p[1] | p[2]) & q[0] // one against one: stay\n", ""),
    ("heals_too_late", B, "u32(LAWS[family] >> 1 + 1)", "u32(LAWS[family] >> 1 + 2)"),
    ("heals_too_early", B, "u32(LAWS[family] >> 1 + 1)", "u32(LAWS[family] >> 1)"),
    ("regrow_from_holes", B, "hole |= look(still, x, y)", "hole |= look(still, x, y) & look(still, x + 1, y)"),
    ("regrow_stops_early", B, "for still != 0 {", "for still != 0 && beats < 1 {"),
    ("regrow_trusts_lost", B, "w := u32(body) &~ lost", "w := u32(body)"),
    ("regrow_last_law_wins", B, "value |= sum & still &~ (hole | found)", "value = value &~ (still &~ hole) | sum & still &~ hole"),
    ("tie_is_an_answer", B, "else if n == misses { byte = NOBODY }", "else if n == misses { byte = u16(code) }"),
    ("bits_table", B, "0x6B2A_1C08", "0x6B2A_1C0C"),
    ("root_skips_still", T, " | u64(r.still) << 32", ""),
    ("root_skips_status", T, " | u64(r.status) << 8", ""),
    ("part_not_told", T, "			if r.still != 0 { r.status = .PART }\n", ""),
    ("bad_byte_accepted", T, "case .ADD: limit = 255", "case .ADD: limit = 1 << 50"),
    ("refusal_not_counted", T, "	chain.epoch += 1\n", "	chain.epoch += u64(r.status != .REFUSED)\n"),
    ("copies_tie_counts", R, "if n == 2 { return NOBODY }", "if n == 2 { continue }"),
    ("copies_rule", R, "0x6_B18C_2040_008", "0x6_B18C_2040_009"),
    ("packed_threshold", R, "PACKED_TUNING :: Packed_Tuning{7, 6}", "PACKED_TUNING :: Packed_Tuning{8, 6}"),
    ("packed_forgets_rival", R, "s.answer, s.challenger = s.challenger, s.answer", "s.answer = s.challenger"),
    ("packed_evidence_overflows", R, "u8(min(evidence, 255))", "u8(evidence & 31)"),
    ("all_forgets_old_answer", R, "s.evidence[s.answer] = max(0, need - over)", "s.evidence[s.answer] = 0"),
    ("all_window", R, "ALL_TUNING :: All_Tuning{4, 3}", "ALL_TUNING :: All_Tuning{4, 4}"),
    ("need_table", R, "NEED := [65]i32{2, 3, 3, 3, 4", "NEED := [65]i32{2, 3, 3, 4, 4"),
    ("sure_never", R, "s.sure = s.sure | bit if", "s.sure = s.sure if"),
    ("sure_weight", R, "FIRM_TUNING :: Firm_Tuning{7, 1, 5, 8}", "FIRM_TUNING :: Firm_Tuning{7, 1, 4, 8}"),
    ("noise_off_by_one", S, "below(r, 100) < pct", "below(r, 100) <= pct"),
    ("noise_does_not_change", S, "pct if t < TICKS >> 1 else late", "pct"),
    ("byte_does_not_change", S, "byte ~= u8(1 + below(&rng, 255))", "byte ~= u8(below(&rng, 256))"),
    ("near_plays_kin", S, "see(near, s, .NEAR)", "see(near, s)"),
    ("copies_see_our_code", S, "copies_see(copies, c)", "copies_see(copies, s)"),
    ("two_standard_errors", S, "sum * sum > 9 * squares", "sum * sum > 4 * squares"),
    ("loser_can_be_clear", S, "return sum > 0 && sum", "return sum"),
    ("digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return 0, {}, .DIGEST }", ""),
    ("replay_unchecked", D, "if mem.compare_ptrs(&again, &r, 64) != 0 { return 0, {}, .REPLAY }", ""),
    ("act_unchecked", D, "if r.act > max(hq.Act) { return 0, {}, .REPLAY }", ""),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return 0, {}, .HEADER }", ""),
]

def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=90).returncode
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
    exe, out, tests = str(home / "holotsugi-qst.exe"), str(home / "out"), str(home / "tests.exe")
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
    return (name, "independent checker", True) if run(sys.executable, "-B", str(PKG / "oracles/verify_holotsugi_qst.py"), out, "quick") != 0 else (name, "nothing", False)


shutil.copytree(PKG.parent / "qst-v3/src", WORK / "qst-v3/src", dirs_exist_ok=True) # a rival comes from there
with concurrent.futures.ThreadPoolExecutor(2) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
