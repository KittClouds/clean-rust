"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

N, S, M, D, C, G = "src/number.odin", "src/state.odin", "src/message.odin", "src/draw.odin", "cold/cold.odin", "cli/gates.odin"
FAULTS = {
    "mul_sign": (N, "x[0] * y[2] + x[1] * y[1] + x[2] * y[0] - x[3] * y[3]", "x[0] * y[2] + x[1] * y[1] + x[2] * y[0] + x[3] * y[3]"),
    "conj_order": (N, "{x[0], -x[3], -x[2], -x[1]}", "{x[0], -x[1], -x[2], -x[3]}"),
    "turned_sign": (N, "{-x[3], x[0], x[1], x[2]}", "{x[3], x[0], x[1], x[2]}"),
    "real_not_short": (N, "for k > 0 && (u | v) & 1 == 0", "for k > 1 && (u | v) & 1 == 0"),
    "real_cuts": (N, "(u | v) & 1 == 0", "u & 1 == 0"),
    "plus_shift": (N, "b.v << j", "b.v << i"),
    "times_two": (N, "a.u * b.u + 2 * a.v * b.v", "a.u * b.u + a.v * b.v"),
    "larger_flipped": (N, "(u * u > 2 * v * v) == (u > 0)", "(u * u > 2 * v * v) == (v > 0)"),
    "larger_equal": (N, "return u | v != 0", "return true"),
    "h_sign": (S, "s.amp[i] + s.amp[i | b], s.amp[i] - s.amp[i | b]", "s.amp[i] + s.amp[i | b], s.amp[i | b] - s.amp[i]"),
    "h_no_limit": (S, "if !has(s, q) || s.k >= MAX_K {return false}", "if !has(s, q) {return false}"),
    "h_not_counted": (S, "	s.k += 1\n", ""),
    "turn_half": (S, "0 ..< r & 7", "0 ..< r & 3"),
    "cx_other_way": (S, "if i & c != 0 && i & t == 0", "if i & c == 0 && i & t == 0"),
    "cz_one": (S, "i & both == both", "i & both != 0"),
    "flip_order": (S, "if kind & 2 != 0 {s.amp[i | b] = -s.amp[i | b]}", "if kind & 2 != 0 {s.amp[i] = -s.amp[i]; if kind == 2 {s.amp[i] = -s.amp[i]}}"),
    "flip_kind_open": (S, "kind < 0 || kind > 3", "kind < 0"),
    "keep_forgets": (S, "if i & mask != value {s.amp[i] = {}}", "if i & mask == mask && value != mask {s.amp[i] = {}}"),
    "chance_root": (S, " - x[0] * x[3]", " + x[0] * x[3]"),
    "arrow_unconjugated": (S, "mul(conj(s.amp[i]), s.amp[i | b])", "mul(s.amp[i], s.amp[i | b])"),
    "arrow_y": (S, "real(2 * sum[2], sum[1] + sum[3], s.k)", "real(2 * sum[2], sum[1] - sum[3], s.k)"),
    "arrow_down": (S, "chance(s, b, 0), chance(s, b, b)", "chance(s, b, 0), chance(s, b, 0)"),
    "unspell_order": (S, "#reverse for r in w {ok = ok && turn", "for r in w {ok = ok && turn"),
    "share_unlinked": (M, "h(s, a) && cx(s, a, b)}\n\n// The way back", "h(s, a) && cx(s, b, a)}\n\n// The way back"),
    "ask_other_way": (M, "s.k < MAX_K && cx(s, a, b) && h(s, a)", "s.k < MAX_K && cx(s, b, a) && h(s, a)"),
    "note_swapped": (M, "(kind & 1) << uint(b) | (kind >> 1) << uint(a)", "(kind & 1) << uint(a) | (kind >> 1) << uint(b)"),
    "friend_does_nothing": (M, "	return flip(s, to, note)", "	return flip(s, to, 0 * note)"),
    "friend_forgets_z": (M, "	return flip(s, to, note)", "	return flip(s, to, note & 1)"),
    "to_is_from": (M, "if to == from || !has(s, to)", "if !has(s, to)"),
    "coding_unhurt": (M, "		flip(&s, 0, hit)\n		flip(&s, 0, message)", "		flip(&s, 0, message ~ hit ~ hit)"),
    "coding_weight": (M, "at(0, 1, message ~ kind)), weight)", "at(0, 1, message ~ kind)), 1)"),
    "teleport_weight": (M, "at(0, 3, kind)), weight)", "at(0, 3, kind)), 1)"),
    "axes_one_twice": (M, "{2, 4, 0, 0}", "{2, 0, 0, 0}"),
    "score_blind": (M, "note & seen", "note"),
    "merge_one_reading": (M, "keep(&s, 12, 12 * reading)", "keep(&s, 4, 4 * reading)"),
    "merge_no_link": (M, "			cx(&s, 1, 3)\n", ""),
    "merge_backwards": (M, "cx(&s, 0, 2)", "cx(&s, 2, 0)"),
    "messages_not_entangled": (D, "spell(s, b, draw_word(4 * seed + 1)) && cx(s, a, b)", "spell(s, b, draw_word(4 * seed + 1)) && a != b"),
    "words_alike": (D, "z >> uint(8 * i) & 7", "z >> uint(0 * i) & 7"),
    "chain_skips_a_field": (C, "for w in words[:7] {", "for w in words[1:7] {"),
    "file_digest_ignored": (C, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 99 {return 0, .DIGEST}"),
    "thief_not_modelled": (G, "				an.keep(&t, 1, look)\n", "				an.keep(&t, 0, 0 * look)\n"),
    "wrong_value_written": (G, "put(r, \"g7.lucky\", lucky)", "put(r, \"g7.lucky\", an.plus(lucky, lucky))"),
}
PACKAGE = pathlib.Path(__file__).resolve().parent.parent
FLAGS = ["-vet", "-warnings-as-errors"]


def run(args, seconds=120):
    """A planted fault may loop for ever; that counts as noticed."""
    p = subprocess.Popen([str(a) for a in args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    try: out = p.communicate(timeout=seconds)[0]
    except subprocess.TimeoutExpired:
        p.kill()
        out = p.communicate()[0] + " Finished: never"
    return subprocess.CompletedProcess(args, p.returncode, out, "")


def compile_(args):
    """Once more when the compiler or linker fails without naming a source line: that is the machine, not the fault."""
    done = run(args)
    said = done.stdout + done.stderr
    return run(args) if done.returncode and "Finished" not in said and ".odin(" not in said else done


def try_fault(work, odin, name):
    file, old, new = FAULTS[name]
    copy = work / name
    shutil.rmtree(copy, ignore_errors=True)
    for part in ("src", "cold", "cli", "tests"): shutil.copytree(PACKAGE / part, copy / part)
    text = (copy / file).read_text(encoding="utf-8")
    if text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
    (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    built = compile_([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", "-o:speed", *FLAGS])
    if built.returncode: return name, "DOES NOT BUILD " + (built.stdout + built.stderr)[:300]
    if run([copy / "tests.exe"], 30).returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", "-o:speed", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run"]).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", PACKAGE / "oracles/verify_angelia.py", copy / "run"]).returncode: return name, "checker"
    return name, "MISSED"


def main():
    work, odin, names = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3:] or list(FAULTS)
    work.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(3) as pool: results = list(pool.map(lambda n: try_fault(work, odin, n), names))
    by = {}
    for name, verdict in results: by.setdefault(verdict.split()[0], []).append((name, verdict))
    caught = sum(len(by.get(k, [])) for k in ("tests", "gates", "checker"))
    for key, items in by.items():
        for name, verdict in items:
            if key not in ("tests", "gates", "checker"): print(f"{name}: {verdict}")
    print(f"FAULTS PLANTED={len(results)} CAUGHT={caught} BY_TESTS={len(by.get('tests', []))} BY_GATES={len(by.get('gates', []))} BY_CHECKER={len(by.get('checker', []))}")
    shutil.rmtree(work, ignore_errors=True)
    return 0 if caught == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
