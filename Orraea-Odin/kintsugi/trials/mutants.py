"""Breaks one line at a time in a private copy, rebuilds, and checks that the unit tests, the tamper sweep, the gates or the
independent checker notice, cheapest first; gates and checker in quick mode. A fault that does not compile does not count
as noticed; one that never ends does.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
C, W, G, A, F, R, D = "src/cells.odin src/world.odin src/design.odin src/arrows.odin src/found.odin src/types.odin cold/cold.odin".split()
FAULTS = [
    ("outside_forgotten", C, "for x in -1 ..= p.w {", "for x in 0 ..< p.w {"),
    ("outside_forgotten_above", C, "for y in -1 ..= p.h {", "for y in 0 ..< p.h {"),
    ("one_direction_wrong", C, "DX := [8]int{0, 1, 1, 1, 0, -1, -1, -1}", "DX := [8]int{0, 1, 1, 1, 0, -1, -1, 0}"),
    ("certain_guesses", C, "return u8(s) if could &~ a.home[s] == {} else 0", "return u8(s)"),
    ("certain_ignores_all_but_one", C, "else { could &= a.seen[d][s] }", ""),
    ("possible_always", W, "	return could != {}\n}\n\n// Counts", "	return true\n}\n\n// Counts"),
    ("fit_guesses", W, "return u8(s) if best &~ a.home[s] == {} else 0", "return u8(s)"),
    ("fit_drops_its_own", W, "if self != 0 && best & a.home[self] != {} { return self }", ""),
    ("fit_loses_the_carry", W, "n = twos^ & c; twos^ ~= c; c = n", "n = twos^ & c; twos^ ~= c; c = {}"),
    ("fit_never_counts_eight", W, "		eights^ |= n\n", "		eights^ = {}\n"),
    ("fit_weighs_ones_first", W, "{&eights, &fours, &twos, &ones}", "{&ones, &twos, &fours, &eights}"),
    ("fit_ignores_a_neighbour", W, "for s, d in around { if s != 0 { add(", "for s, d in around { if s != 0 && d != 3 { add("),
    ("alone_dies", W, "if !any { return self }", "if !any { return 0 }"),
    ("cells_do_not_wait", W, "if v != w[i] { now[changed]", "if v != w[i] { w[i] = v; now[changed]"),
    ("neighbours_not_woken", W, "for j in 0 ..< 9 { k := int(i)", "for j in 0 ..< 4 { k := int(i)"),
    ("anything_is_whole", W, "return .WHOLE if w^ == whole else .STUCK, t", "return .WHOLE, t"),
    ("steps_miscounted", W, "return .WHOLE if w^ == whole else .STUCK, t", "return .WHOLE if w^ == whole else .STUCK, t + 1"),
    ("debt_forgets_the_seed", G, "total += heal_known(d, &now)\n	}\n	if n := promise.hole", "}\n	if n := promise.hole"),
    ("debt_skips_the_last_window", G, "for x in 0 ..= p.w - n {\n				if total > limit { return total }\n				now := p.cells", "for x in 0 ..< p.w - n {\n				if total > limit { return total }\n				now := p.cells"),
    ("hunt_takes_worse", G, "if now <= best + slack { best = now }", "if true { best = now }"),
    ("hunt_forgets_wrong_cells", G, "if wrong == 0 { return true, used }", "if true { return true, used }"),
    ("hunt_breaks_the_promise", G, "if debt(d, promise, 0) == 0 else max(int)", "if true else max(int)"),
    ("wrong_contents_left_out", G, "contents *= p.states + 1", "contents *= p.states"),
    ("frame_is_shown", G, "k == 0 || k == d.frame", "k == 0"),
    ("rand_repeats", G, "s^ += 0x9E3779B97F4A7C15", "s^ += 0"),
    ("arrow_points_back", A, "r.gives[(d + 4) & 7]", "r.gives[d]"),
    ("clash_hidden", A, "if v != 0 { return v, true }", ""),
    ("tour_not_closed", A, "if n == cells && to == start {", "if n == cells {"),
    ("cup4_one_cell_changed", F, '"CCDBBC"', '"CCDBAC"'),
    ("cup7_one_cell_changed", F, '"GABDBBBG"', '"GABDBBAG"'),
    ("bowl_one_cell_changed", F, '"FACCCCCACBACBBBCAF"', '"FACCCCCACBACBBBAAF"'),
    ("bowl_seed_moved", F, "4, 1, 6, 3}", "4, 1, 7, 3}"),
    ("seed_not_grown", R, "if end, _ := heal(&d.atlas, p, &w, .FIT, 200); end != .WHOLE { return false }\n	if hole", "if hole"),
    ("holes_not_tried", R, "if hole > 0 {", "if hole > 40 {"),
    ("wrong_cells_not_tried", R, "if wrong_left(d, size, 0) != 0 { return false }", ""),
    ("spare_unchecked", R, "r.spare != {} || b.unused != {}", "false"),
    ("cells_beyond_the_picture", R, "if n >= w * h || int(v) >= next { return false }", "if n >= w * h { continue }"),
    ("root_skips_cells", R, "for v in b.cells { h = mix(h, u64(v)) }", "for v in b.cells[:300] { h = mix(h, u64(v)) }"),
    ("root_skips_the_promise", R, "r.hole, r.wrong, r.spare[0]", "0, 0, r.spare[0]"),
    ("digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, .DIGEST }", ""),
    ("chain_unchecked", D, "if b.receipt.epoch != chain.epoch || b.receipt.root != chain.root { return {}, .CHAIN }", ""),
    ("head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, .HEADER }", ""),
    ("promise_unchecked", D, "|| !ks.keeps(scratch, int(b.receipt.hole), int(b.receipt.wrong)) { return", "{ return"),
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
    exe, out, tests = str(home / "kintsugi.exe"), str(home / "out"), str(home / "tests.exe")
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
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_kintsugi.py"), out, "quick") != 0 else (name, "nothing", False)


shutil.rmtree(WORK, ignore_errors=True)
with concurrent.futures.ThreadPoolExecutor(6) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
