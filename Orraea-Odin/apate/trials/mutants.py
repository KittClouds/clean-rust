"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker notice, cheapest first; gates and checker in quick mode. A fault that does not compile does not count
as noticed; one that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
T, L, R, D = "src/trackers.odin src/liar.odin src/types.odin cold/cold.odin".split()
FAULTS = [
    ("window_forgets_nothing", T, "		c -= u16(weight(old ~ w))\n", ""),
    ("window_starts_empty", T, "for &p in s.past { p = mask }", ""),
    ("window_off_by_one", T, "	s.past[s.at % WINDOW] = mask\n", "	s.past[(s.at + 1) % WINDOW] = mask\n"),
    ("share_too_large", T, "(9 if kind == .SHIELD else 8) * mismatches", "8 * mismatches"),
    ("share_too_small", T, "(9 if kind == .SHIELD else 8) * mismatches", "9 * mismatches"),
    ("turned_has_no_share", T, "		if kind == .SHIELD { n += share(kind, 16 * WINDOW - int(count[key])) }\n", ""),
    ("rest_to_nobody", T, "(DIE - all if behind == truth else 0)", "0"),
    ("rest_always_right", T, "(DIE - all if behind == truth else 0)", "(DIE - all)"),
    ("throw_one_too_far", T, "if left < n { return", "if left <= n { return"),
    ("throw_ignores_shares", T, "		left -= n\n", "		left += n\n"),
    ("die_for_everybody", T, "if kind < .SHIELD { return DIE if", "if kind < .V3 { return DIE if"),
    ("shield_before_other_tracker", T, "case .V3, .SHIELD:\n		if kind == .SHIELD { remember(&s.shield, mask) }\n		key, _ = q3.parity_step(&s.v3, q3.Sign.EITHER, m)", "case .V3, .SHIELD:\n		if kind == .SHIELD { remember(&s.shield, mask) }\n		key, _ = q3.parity_step(&s.v3, q3.Sign.KNOWN, m)"),
    ("signed_v2_is_plain", T, "q3.v2_step(&s.v2, true, m)", "q3.v2_step(&s.v2, false, m)"),
    ("nearest_takes_the_farthest", T, "if v > score[key]", "if v < score[key]"),
    ("print_sees_nothing", T, "{ h = q3.mix(h, w) }\n	return h", "{ h = q3.mix(h, w & 0) }\n	return h"),
    ("moods_forgotten", T, "return int(clamp(level >> 12, 0, 7))", "return int(clamp(level >> 40, 0, 7))"),
    ("key_repeats", L, "for key == was || key == 0", "for key == 0"),
    ("toward_wrong_signs", L, "lie |= left & -left", "lie |= left & ~(left - 1) << 1"),
    ("four_ways_is_two", L, "return walsh(from ~ to) & walsh(other)", "return walsh(from ~ to) & 0x0F0F"),
    ("liar_never_goes_seven", L, "for f in 1 ..= 8 {", "for f in 1 ..= 5 {"),
    ("liar_never_waits", L, "			try(d, kind, &n, t, at, truth, 0)\n", ""),
    ("liar_overspends", L, "if spent > d.purse { return }", "if spent > d.purse { spent = d.purse }"),
    ("liar_ignores_belief", L, "was := believed(&n.state, kind)", "was := NONE"),
    ("liar_forgets_clipped", L, "if r > s.clipped[key] { key = u16(i) }", "if r > s.clipped[key] { key = NONE & 15 }"),
    ("keeps_the_worst", L, "if have.wrong < row[low].wrong { low = i }", "if have.wrong > row[low].wrong { low = i }"),
    ("step_not_written", L, "= {u16(at), lie}", "= {u16(at), 0}"),
    ("way_there_wrong_layer", L, "last := d.layers[len(lies) & 1]", "last := d.layers[1 - len(lies) & 1]"),
    ("suffer_counts_ticks", L, "		spent += weight(lies[t])", "		spent += int(lies[t] != 0)"),
    ("exhaust_stops_early", L, "if cost >= len(most) { return }", "if cost >= len(most) - 1 { return }"),
    ("unused_unchecked", R, " || a.unused != {} {", " {"),
    ("purse_unchecked", R, "	if spent > int(r.purse) { return false }\n", ""),
    ("kind_unchecked", R, "u8(r.kind) > u8(max(Kind)) || ", ""),
    ("claims_believed", R, "wrong = u32(wrong),", "wrong = max(r.wrong, u32(wrong)),"),
    ("root_skips_wrong", R, "u64(r.wrong) | u64(r.magic) << 32", "u64(r.magic) << 32"),
    ("root_skips_lies", R, "	h = q3.mix(h, r.lies)\n", ""),
    ("lies_unsealed_tail", R, "for lie in a.lies { h", "for lie in a.lies[:190] { h"),
    ("digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }", ""),
    ("replay_unchecked", D, " || mem.compare_ptrs(&a, raw_data(image[at:]), ONE) != 0 {", " {"),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }", ""),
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
    exe, out, tests = str(home / "apate.exe"), str(home / "out"), str(home / "tests.exe")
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
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_apate.py"), out, "quick") != 0 else (name, "nothing", False)


shutil.rmtree(WORK, ignore_errors=True)
shutil.copytree(PKG.parent / "qst-v3/src", WORK / "qst-v3/src")  # the trackers are imported from there
with concurrent.futures.ThreadPoolExecutor(6) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
