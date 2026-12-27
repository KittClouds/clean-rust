"""Planted faults: each changes one place in a copy of the package; the tests, or a small run of the program with its marks and the checker, must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

W, F, R, G = "src/wave.odin", "src/foot.odin", "cli/room.odin", "cli/gates.odin"
FAULTS = {
    "times_cut": (W, "i128(b) + 1 << (BITS - 1)) >> BITS)}\n\n// num", "i128(b)) >> BITS)}\n\n// num"),
    "part_short": (W, "for _ in 0 ..< BITS {", "for _ in 1 ..< BITS {"),
    "part_whole_lost": (W, "			left -= den\n			q |= 1\n		}\n	}\n	for _", "			left -= den\n		}\n	}\n	for _"),
    "feels_nothing": (W, "c & 15 if feel else 15", "15"),
    "feels_always": (W, "c & 15 if feel else 15", "c & 15"),
    "mouth_not_squared": (W, "part(2 * n * n, k * n * n + 1)", "part(2 * n, k * n + 1)"),
    "mouth_not_counted": (W, "k * n * n + 1)", "k * n * n)"),
    "mouth_starts_dirty": (W, "	for &v in w.x {v = 0}\n	w.mouth = ONE\n", "	w.mouth = ONE\n"),
    "cell_start_wide": (W, "HALF_ROOT if k == 2", "ONE >> 1 if k == 2"),
    "cell_start_mouth": (W, "	for &v in w.x {v = 0}\n	w.mouth = 0\n", "	for &v in w.x {v = 0}\n"),
    "door_unmarked": (W, "if cell == w.door {return {-a[0], -a[1], -a[2], -a[3]}}", ""),
    "door_three": (W, "{return {-a[0], -a[1], -a[2], -a[3]}}", "{return {-a[0], -a[1], -a[2], a[3]}}"),
    "mouth_shut": (W, "s + times(w.width, w.mouth))", "s)"),
    "mouth_old_sign": (W, "w.mouth = times(w.width, s) - w.mouth", "w.mouth = times(w.width, s) + w.mouth"),
    "mix_all_doors": (W, "if mask >> uint(d) & 1 == 1 {out[d] = s - a[d]}", "out[d] = s - a[d]"),
    "mouth_no_turn": (W, "	w.mouth = -w.mouth\n	w.x, w.y = w.y, w.x\n", "	w.x, w.y = w.y, w.x\n"),
    "back_mouth_no_turn": (W, "	w.mouth = -w.mouth\n	for b := 0", "	for b := 0"),
    "back_no_wires": (W, "{w.x[w.wire[b]], w.x[w.wire[b + 1]]", "{w.x[b], w.x[w.wire[b + 1]]"),
    "turn_three": (W, "for &v in w.x[4 * cell:][:4] {v = -v}", "for &v in w.x[4 * cell:][:3] {v = -v}"),
    "echo_door_lost": (W, "	turn_over(w, w.door)\n", ""),
    "echo_mouth_lost": (W, "	w.mouth = -w.mouth\n	for _ in 0 ..< ticks {step(w)}", "	for _ in 0 ..< ticks {step(w)}"),
    "chance_three": (W, "for v in w.x[4 * cell:][:4] {s +=", "for v in w.x[4 * cell:][:3] {s +="),
    "whole_no_mouth": (W, "s := i128(w.mouth) * i128(w.mouth)", "s := i128(0)"),
    "doubt_small": (W, "ticks * (6 * side + 18)", "ticks * (6 * side + 10)"),
    "formula_turn": (W, "turn := ONE - 2 * p", "turn := ONE - p"),
    "formula_one_less": (W, "for _ in 0 ..< echoes {before", "for _ in 1 ..< echoes {before"),
    "price_one_way": (W, "return (2 * echoes + 1) * ticks", "return (echoes + 1) * ticks"),
    "price_free_look": (W, "* ticks + 2 * echoes + 1}", "* ticks + 2 * echoes}"),
    "gather_whole": (W, "{sum[i] += i128(v)}", "{sum[i] += i128(abs(v))}"),
    "map_forgets": (F, "	entered[start] = true\n", ""),
    "map_first_found": (F, "if reach >= 0 && near[c] >= reach {break}", "if reach >= 0 {break}"),
    "map_not_nearest": (F, "if reach >= 0 && near[c] >= reach {break}", ""),
    "map_first_only": (F, "if old.below(dice, found) == 0 {chosen = there}", "if found == 1 {chosen = there}"),
    "map_flies": (F, "moves += int(reach)", "moves += 1"),
    "map_never_there": (F, "if found == 0 {return -1}", "if found == 0 {return moves}"),
    "best_too_low": (F, "-> int {return cells}", "-> int {return cells - 2}"),
    "same_maze_other_dice": (R, "door = 1 + old.below(&dice, n - 1)", "door = old.below(&dice, n)"),
    "expected_forgets": (R, "paid += i128(left) * i128(", "paid += i128(la.ONE) * i128("),
    "expected_no_echo": (R, "la.after_echoes(chances[t.ticks - 1], t.echoes)", "la.after_echoes(chances[t.ticks - 1], 0)"),
    "expected_one_early": (R, "chances[t.ticks - 1]", "chances[max(t.ticks - 2, 0)]"),
    "plan_from_the_test": (G, "				job.group += 1\n", ""),
    "sum_misses": (G, "v >> 16", "v >> 17"),
    "median_low": (R, "return c[len(c) / 2]", "return c[len(c) / 2 - 1]"),
    "other_mouth": (G, "prepare(room, j.side, j.loops, j.group, i, NARROW, j.kind)", "prepare(room, j.side, j.loops, j.group, i, 2, j.kind)"),
}
CONTROL = "copy without a fault"
FLAGS = ("-o:speed", "-microarch:native")
PACKAGE = pathlib.Path(__file__).resolve().parent.parent

def run(args, seconds=150):
    try: return subprocess.run([str(a) for a in args], capture_output=True, text=True, errors="replace", timeout=seconds)
    except subprocess.TimeoutExpired: return subprocess.CompletedProcess(args, 99, "", "too long")
def build(args):
    done = run(args)
    return run(args) if done.returncode and ".odin(" not in done.stdout + done.stderr else done # once more if the compiler itself fell over

def try_fault(work, odin, name):
    copy = work / name.replace(" ", "_") / "labyrinthia-a002"
    shutil.rmtree(copy.parent, ignore_errors=True)
    for part in ("src", "cli", "tests"): shutil.copytree(PACKAGE / part, copy / part)
    shutil.copytree(PACKAGE.parent / "labyrinthia/src", copy.parent / "labyrinthia/src")
    if name != CONTROL:
        file, old, new = FAULTS[name]
        text = (copy / file).read_text(encoding="utf-8")
        if text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
        (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    verdict = "MISSED"
    made = build([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", *FLAGS])
    if made.returncode: return name, "DOES NOT BUILD " + (made.stdout + made.stderr)[:300]
    if run([copy / "tests.exe"], 20).returncode: verdict = "tests"
    else:
        made = build([odin, "build", copy / "cli", "-define:SEED=11", "-define:SMALL=true", f"-out:{copy}/l.exe", *FLAGS])
        if made.returncode: return name, "DOES NOT BUILD " + (made.stdout + made.stderr)[:300]
        done = run([copy / "l.exe", copy / "run"])
        if done.returncode: verdict = "run: " + "; ".join(l.strip() for l in done.stdout.splitlines() if "FAILED " in l and "CHECKS" not in l)[:120]
        else:
            done = run([sys.executable, "-I", "-B", PACKAGE / "oracles/verify_labyrinthia2.py", copy / "run"])
            if done.returncode: verdict = "checker: " + " ".join(done.stdout.split("\n")[:2])[:120]
    shutil.rmtree(copy.parent, ignore_errors=True)
    return name, verdict

def main():
    work, odin, names = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3:] or list(FAULTS)
    work.mkdir(parents=True, exist_ok=True)
    if not sys.argv[3:]:
        control = try_fault(work, odin, CONTROL)[1]
        print(f"COPY WITHOUT A FAULT: {'passes' if control == 'MISSED' else control}", flush=True)
        if control != "MISSED": return 1
    with concurrent.futures.ThreadPoolExecutor(3) as pool: results = list(pool.map(lambda n: try_fault(work, odin, n), names))
    count = {k: sum(v.startswith(k) for _, v in results) for k in ("tests", "run", "checker")}
    for name, v in results:
        if v != "tests": print(f"{name}: {v}")
    print(f"FAULTS PLANTED={len(results)} CAUGHT={sum(count.values())} BY_TESTS={count['tests']} BY_THE_RUN={count['run']} BY_THE_CHECKER={count['checker']}")
    return 0 if sum(count.values()) == len(results) else 1

if __name__ == "__main__":
    sys.exit(main())
