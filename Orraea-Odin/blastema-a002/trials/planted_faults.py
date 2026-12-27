"""Breaks one line at a time in a private copy and checks that the unit tests or the Python replay notice.
usage: python -I planted_faults.py PACKAGE_DIR WORK_DIR OUT_JSON"""
import concurrent.futures, json, shutil, subprocess, sys
from pathlib import Path

PKG, WORK, OUT = (Path(a).resolve() for a in sys.argv[1:4])
S, W, J, G = "src/stem.odin", "src/world.odin", "cli/judge.odin", "cli/genome.odin"
FAULTS = [
    ("tissue_taste_rounds", S, "t.taste += (sum * 256 - t.taste) >> g.slow", "t.taste += (sum * 256 - t.taste + 1) >> g.slow"),
    ("tissue_trusts_lane_zero", S, "t.trust += (i32(x[t.answer])", "t.trust += (i32(x[0])"),
    ("tissue_tie_counts", S, "else if r == top { sole = false }", ""),
    ("tissue_last_of_equals", S, "if r > top { answer, top, sole = u8(i), r, true }", "if r >= top { answer, top, sole = u8(i), r, true }"),
    ("moods_swapped", S, "g.fate[step_of(g.taste[:], t.taste)][step_of(g.trust[:], t.trust)]", "g.fate[step_of(g.trust[:], t.trust)][step_of(g.taste[:], t.taste)]"),
    ("step_begins_late", S, "for c in cuts { n += int(v >= c) }", "for c in cuts { n += int(v > c) }"),
    ("herd_step_begins_late", S, "simd.lanes_ge(taste, Wide(c))", "simd.lanes_gt(taste, Wide(c))"),
    ("herd_trust_step_late", S, "simd.lanes_ge(trust, Wide(c))", "simd.lanes_gt(trust, Wide(c))"),
    ("herd_first_job_only", S, "for k in 0 ..< g.n {\n			on :=", "for k in 0 ..< 1 {\n			on :="),
    ("herd_tie_counts", S, "sole = (sole &~ transmute(Row)simd.lanes_eq(q, top)) | more", "sole = sole | more"),
    ("taste_byte_scale", S, "(v - 2048) >> 6", "(v - 2048) >> 5"),
    ("trust_byte_scale", S, "clamp(v >> 4, 0, 127)", "clamp(v >> 5, 0, 127)"),
    ("start_mood_differs", S, "return {taste = 12 * 256,", "return {taste = 11 * 256,"),
    ("valid_reads_ahead", S, "int(s.a) >= LEAVES + i ||", "int(s.a) > LEAVES + i ||"),
    ("valid_ignores_fate", S, "if int(f) >= g.n { return false }", ""),
    ("valid_ignores_order", S, "if g.taste[i] < g.taste[i - 1] ||", "if"),
    ("news_from_the_quietest", S, "if u8(i) != answer && v > loud", "if u8(i) != answer && v < 1 - loud"),
    ("stranger_may_be_the_answer", S, "if u8(i) != answer && v > loud", "if v > loud"),
    ("fake_is_real", S, "case .FAKE:\n		t.stranger = (answer + 5)", "case .FAKE:\n		t.stranger = (answer + 4)"),
    ("news_of_the_answer", S, "i32(x[t.stranger]) - i32(x[t.answer])", "i32(x[t.stranger])"),
    ("news_step_begins_late", S, "simd.lanes_ge(news, Wide(c))", "simd.lanes_gt(news, Wide(c))"),
    ("herd_stranger_may_be_the_answer", S, " &~ transmute(Row)simd.lanes_eq(answer, Row(i8(l)))\n				stranger", "\n				stranger"),
    ("move_after_three", S, "HOLD :: 4", "HOLD :: 3"),
    ("move_counts_less", S, "MOVE :: 32 * 256", "MOVE :: 31 * 256"),
    ("held_survives_going_home", S, "			t.held = 0\n		} else if answer == t.guest", "			t.held = t.held\n		} else if answer == t.guest"),
    ("herd_never_gets_home", S, "home = (home &~ moved) | (answer & moved)", "home = home"),
    ("herd_held_survives_going_home", S, "((held & same) + Row(1)) &~ at_home", "((held & same) + Row(1))"),
    ("round_two_keeps_the_beat", J, "{2, 50, false}", "{2, 50, true}"),
    ("loose_stay_one_longer", W, "1 + int(nm.below(&luck, 2 * u32(h.dwell) - 1))", "1 + int(nm.below(&luck, 2 * u32(h.dwell)))"),
    ("pace_of_the_last_world", W, "u8(at), h.dwell", "u8(at), hs[0].dwell"),
    ("valid_ignores_news", S, "for i in 1 ..< NEWS_CUTS { if g.news[i] < g.news[i - 1] { return false } }", ""),
    ("noise_too_strong", W, "for i in uint(0) ..< LANES { if nm.chance(&luck, u32(h.noise))", "for i in uint(0) ..< LANES { if nm.chance(&luck, u32(h.noise) + 1)"),
    ("lie_can_be_true", W, "(key + 1 + u8(nm.below(&luck, 15))) & 15", "(key + u8(nm.below(&luck, 15))) & 15"),
    ("sign_leaks", W, "v = abs(8 - i8(", "v = (8 - i8("),
    ("home_never_changes", W, "if n > 1 { at =", "if n > 99 { at ="),
    ("key_may_stay", W, "key = k + u8(k >= key)", "key = k + u8(k > key)"),
    ("final_lives_are_training_lives", J, "WORLDS, TRAIN, CHOICE, TOLD, FINAL, HOMES, SENSES, HEAR, BLIND, BEAT :: 0, 1, 2, 3, 4,", "WORLDS, TRAIN, CHOICE, TOLD, FINAL, HOMES, SENSES, HEAR, BLIND, BEAT :: 0, 1, 2, 3, 1,"),
    ("final_homes_are_training_homes", J, "{1, 6, 11, 16, 22, 27, 32, 37}", "{0, 5, 10, 15, 20, 25, 30, 35}"),
    ("sum_loses_a_herd", J, "for &h, i in herds { p.sum += bl.herd_run", "for &h, i in herds { if i == 5 { continue }; p.sum += bl.herd_run"),
    ("wrong_error", J, "/ (n - 1))", "/ (n / 2))"),
    ("read_swaps_the_programs", G, "f = u8(take(words, &at) & 255)", "f = u8(take(words, &at) ~ 1 & 255)"),
    ("beat_is_always_on", "cli/senses.odin", "{prey, noise, stay, beat}", "{prey, noise, stay, true}"),
]


def run(*c, t=400):
    try:
        return subprocess.run(c, capture_output=True, text=True, timeout=t).returncode
    except subprocess.TimeoutExpired:
        raise SystemExit(f"timeout: {c[0]} {c[1:3]}")  # slowness is not a catch


def attempt(fault):
    try: return tried(fault)
    except SystemExit as e: return fault[0], str(e), False


def tried(fault):
    name, path, old, new = fault
    home = WORK / name / "blastema"
    shutil.rmtree(WORK / name, ignore_errors=True)
    for part in ("src", "cli", "tests", "genomes"): shutil.copytree(PKG / part, home / part)
    shutil.copytree(PKG.parent / "nemesis" / "src", WORK / name / "nemesis" / "src")
    if path:
        text = (home / path).read_text(encoding="utf8")
        if text.count(old) != 1: return name, f"line found {text.count(old)} times", False
        (home / path).write_text(text.replace(old, new), encoding="utf8", newline="\n")
    t, e, out = str(home / "t.exe"), str(home / "b.exe"), home / "out"
    out.mkdir()
    if run("odin", "build", str(home / "tests"), "-build-mode:test", "-o:speed", "-microarch:native", "-out:" + t, "-define:ODIN_TEST_THREADS=2"): return name, "does not compile", False
    if run(t): return name, "unit tests", True
    if run("odin", "build", str(home / "cli"), "-o:speed", "-microarch:native", "-out:" + e): return name, "does not compile", False
    if run(e, "2", "judge", str(home / "genomes"), str(out)) or run(e, "2", "senses", str(home / "genomes"), str(out / "senses.csv")) or run(e, "2", "beat", str(home / "genomes"), str(out / "beat.csv")): return name, "judge", True
    return (name, "Python replay", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_blastema.py"), "2", str(PKG / "genomes"), str(out), "3") else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(3) as pool: done = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = done[0], done[1:]
for name, by, ok in done: print(name, "->", by)
OUT.write_text(json.dumps({"clean_control": control[1] == "nothing", "planted": len(faults), "caught": sum(ok for _, _, ok in faults), "faults": [{"name": n, "caught_by": b} for n, b, _ in faults]}, indent=1) + "\n", newline="\n")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if control[1] == "nothing" and all(ok for _, _, ok in faults) else 1)
