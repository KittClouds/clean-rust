"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker notice, cheapest first; gates and checker in quick mode. A fault that does not compile does not count
as noticed; one that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
L, S, H, X, D = "src/law.odin src/sheet.odin src/heal.odin src/harm.odin cold/cold.odin".split()
FAULTS = [
    ("point_wrong", L, "{1, 2, 4, 3, 6, 7, 5}", "{1, 2, 4, 3, 6, 5, 7}"),
    ("seat_one_off", L, "{14, 30}", "{14, 31}"),
    ("seats_mirrored", L, "{26, 22}", "{22, 26}"),
    ("sheet_not_closed", L, "f / SIDE + int(SEAT[i].y)\n	return y % SIDE * SIDE + x % SIDE", "f / SIDE + int(SEAT[i].y)\n	return y % SIDE * SIDE + min(x, SIDE - 1)"),
    ("touched_forgets_a_member", L, "l | turn(l, 1) | turn(l, 3)", "l | turn(l, 1)"),
    ("touched_wrong_turn", L, "turn(l, 3))", "turn(l, 2))"),
    ("note_from_two_only", S, "for x, b in c { if POINT", "for x, b in c { if b < 2 && POINT"),
    ("draw_keeps_the_lost", S, "for &c in s { c.gone = 0 }", ""),
    ("paint_skips_notes", S, "for j in 0 ..< MEMBERS { if POINT[j]", "for j in 0 ..< COLOURS { if POINT[j]"),
    ("paint_over_damage", S, "{ if !whole(s, family_of(cell, i)) { return false } }", "{ if false { return false } }"),
    ("lost_counts_as_whole", S, "gone == 0 && broken == 0", "broken == 0"),
    ("broken_counts_as_whole", S, "gone == 0 && broken == 0", "gone == 0"),
    ("sound_looks_at_half", S, "for f in 0 ..< CELLS { if !whole(s, f)", "for f in 0 ..< CELLS / 2 { if !whole(s, f)"),
    ("bars_rise", H, "{7, 5, 3, 1}", "{1, 3, 5, 7}"),
    ("last_bar_missing", H, "{7, 5, 3, 1}", "{7, 5, 3, 3}"),
    ("bar_too_low", H, "{7, 5, 3, 1}", "{7, 5, 3, -3}"),
    ("bar_missed_by_one", H, "if int(a) >= bar", "if int(a) > bar"),
    ("lost_line_used", H, "& 1 != 0 { continue }\n		if v[m[0]]", "& 1 != 0 && false { continue }\n		if v[m[0]]"),
    ("denied_despite_a_line", H, "touched(broken) &~ confirmed", "touched(broken)"),
    ("confirmed_not_counted", H, " - i8(confirmed >> uint(i) & 1)", ""),
    ("giving_up_leaves_numbers", H, "{ s[i] = LOST; gave_up += 1 }", "{ s[i].gone = ALL; gave_up += 1 }"),
    ("tie_taken", H, "else if same == most && x != now { clear = false }", ""),
    ("own_voice_missing", H, "if here { said[0] = v[i]; n = 1 }", ""),
    ("own_voice_not_kept", H, "if here && own == most { clear = false }", ""),
    ("a_line_not_asked", H, "{{1, 3}, {6, 2}, {4, 5}}", "{{1, 3}, {6, 2}, {1, 3}}"),
    ("vote_from_lost", H, "if (gone >> uint(a) | gone >> uint(b)) & 1 == 0 {", "if (gone >> uint(a)) & 1 == 0 {"),
    ("mended_stays_lost", H, "c.gone &~= 1 << uint(i)", ""),
    ("one_round_only", H, "ROUNDS :: 12", "ROUNDS :: 1"),
    ("always_whole", H, ".WHOLE if sound(s) else .OPEN", ".WHOLE"),
    ("no_doubt", H, "for bar in BARS { moved += doubt(s, bar) }", ""),
    ("hole_one_narrower", X, "for dx in 0 ..< w {", "for dx in 0 ..< w - 1 {"),
    ("scribble_keeps_one", X, "for &v, i in c.v { v = u8(z", "for &v, i in c.v { v = 0 if i == 3 else u8(z"),
    ("line_rule_forgets_a_point", X, "for i in 0 ..< MEMBERS {\n		if gone >> uint(i) & 1 != 0 { continue }\n		more", "for i in 0 ..< MEMBERS - 1 {\n		if gone >> uint(i) & 1 != 0 { continue }\n		more"),
    ("most_not_counted", X, "most = max(most, n)", "most = n"),
    ("digest_fits_anything", D, "return .MENDED if string(sum[:]) == want else .DIGEST", "return .MENDED"),
    ("law_unchecked", D, "return .NONE if kf.sound(s) else .LAW", "return .NONE"),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return .HEAD }", ""),
    ("size_unchecked", D, "if len(image) != BYTES { return .SIZE }", "if len(image) < BYTES { return .SIZE }"),
    ("broken_sheet_stored", D, "|| !kf.sound(s) { return false }", "{ return false }"),
    ("not_mended", D, "if end, _ := kf.heal(s); end != .WHOLE { return .DIGEST }", "if true { return .DIGEST }"),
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
    exe, out, tests = str(home / "kintsugi-fano.exe"), str(home / "out"), str(home / "tests.exe")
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
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_kintsugi_fano.py"), out) != 0 else (name, "nothing", False)


shutil.rmtree(WORK, ignore_errors=True)
with concurrent.futures.ThreadPoolExecutor(6) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + [f for f in FAULTS if len(sys.argv) < 4 or f[0] in sys.argv[3:]]))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
