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
    ("tissue_never_forgets", S, "if g.blank && job != t.job { t.r = 0 }", ""),
    ("moods_swapped", S, "g.fate[step_of(&g.taste, t.taste)][step_of(&g.trust, t.trust)]", "g.fate[step_of(&g.trust, t.trust)][step_of(&g.taste, t.taste)]"),
    ("step_begins_late", S, "for c in cuts { n += int(v >= c) }", "for c in cuts { n += int(v > c) }"),
    ("herd_step_begins_late", S, "simd.lanes_ge(taste, Wide(c))", "simd.lanes_gt(taste, Wide(c))"),
    ("herd_trust_step_late", S, "simd.lanes_ge(trust, Wide(c))", "simd.lanes_gt(trust, Wide(c))"),
    ("herd_first_job_only", S, "for k in 0 ..< g.n {\n			on :=", "for k in 0 ..< 1 {\n			on :="),
    ("herd_forgets_always", S, "was = job\n", ""),
    ("herd_tie_counts", S, "sole = (sole &~ transmute(Row)simd.lanes_eq(q, top)) | more", "sole = sole | more"),
    ("taste_byte_scale", S, "(v - 2048) >> 6", "(v - 2048) >> 5"),
    ("trust_byte_scale", S, "clamp(v >> 4, 0, 127)", "clamp(v >> 5, 0, 127)"),
    ("start_mood_differs", S, "return {taste = 12 * 256,", "return {taste = 11 * 256,"),
    ("valid_reads_ahead", S, "int(s.a) >= LEAVES + i ||", "int(s.a) > LEAVES + i ||"),
    ("valid_ignores_fate", S, "if int(f) >= g.n { return false }", ""),
    ("valid_ignores_order", S, "if g.taste[i] < g.taste[i - 1] ||", "if"),
    ("noise_too_strong", W, "for i in uint(0) ..< LANES { if nm.chance(&luck, u32(h.noise))", "for i in uint(0) ..< LANES { if nm.chance(&luck, u32(h.noise) + 1)"),
    ("lie_can_be_true", W, "(key + 1 + u8(nm.below(&luck, 15))) & 15", "(key + u8(nm.below(&luck, 15))) & 15"),
    ("sign_leaks", W, "v = abs(8 - i8(", "v = (8 - i8("),
    ("home_never_changes", W, "if n > 1 { at =", "if n > 99 { at ="),
    ("key_may_stay", W, "key, stay = k + u8(k >= key)", "key, stay = k + u8(k > key)"),
    ("final_lives_are_training_lives", J, "SEED_FINAL :: 24", "SEED_FINAL :: 21"),
    ("final_homes_are_training_homes", J, "{7, 12, 17, 22, 27, 32, 37, 42}", "{5, 10, 15, 20, 25, 30, 35, 40}"),
    ("sum_loses_a_herd", J, "for &h, i in herds { p.sum += bl.herd_run", "for &h, i in herds { if i == 5 { continue }; p.sum += bl.herd_run"),
    ("wrong_error", J, "/ (n - 1))", "/ (n / 2))"),
    ("read_skips_blank", G, "g.blank = take(words, &at) == 1", "g.blank = take(words, &at) == 7"),
]


def run(*c, t=100):
    try:
        return subprocess.run(c, capture_output=True, text=True, timeout=t).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def attempt(fault):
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
    if run(e, "judge", str(home / "genomes"), str(out)) or run(e, "senses", str(home / "genomes"), str(out / "senses.csv")): return name, "judge", True
    return (name, "Python replay", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_blastema.py"), str(PKG), str(out)) else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(3) as pool: done = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = done[0], done[1:]
for name, by, ok in done: print(name, "->", by)
OUT.write_text(json.dumps({"clean_control": control[1] == "nothing", "planted": len(faults), "caught": sum(ok for _, _, ok in faults), "faults": [{"name": n, "caught_by": b} for n, b, _ in faults]}, indent=1) + "\n", newline="\n")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if control[1] == "nothing" and all(ok for _, _, ok in faults) else 1)
