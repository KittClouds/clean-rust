"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

B, M, F, O, S, T, K, C, W, G = ("src/box.odin", "src/mask.odin", "src/formulas.odin", "src/odd_even.odin", "src/machine.odin", "src/mind.odin", "src/kin.odin",
    "cold/cold.odin", "boxes/wild.odin", "cli/gates.odin")
FAULTS = {
    "roll_shift": (B, "d.b ~ d.b >> 9", "d.b ~ d.b >> 8"),
    "roll_count": (B, "d.count += 1", "d.count += 2"),
    "below_biased": (B, "u64(roll(d)) * u64(n) >> 32", "u64(roll(d) >> 1) * u64(n) >> 32"),
    "stir_weak": (B, "* 0xC2B2_AE35", "* 0xC2B2_AE34"),
    "halves_swapped": (B, "return hi << 32 | u64(roll(d))", "return hi | u64(roll(d)) << 32"),
    "pokes_not_counted": (B, "	b.pokes += 1\n", ""),
    "ask_asleep": (B, "	wake(b)\n	return poke(b, x)", "	return poke(b, x)"),
    "wires_leak": (B, "b.step(b.inside, x & low_bits(b.ins))", "b.step(b.inside, x)"),
    "term_any": (M, "u64(t & x == t)", "u64(t & x != 0)"),
    "ctx_short": (M, "x >> 10 & 15", "x >> 10 & 7"),
    "adds_no_pass": (M, "(odd(m.reads[w] & z^) ~ odd(m.passes[w] & x))", "odd(m.reads[w] & z^)"),
    "adds_no_feed": (M, "after ~= m.feeds[", "after |= m.feeds["),
    "sure_guess": (M, "u64(m.verdict[i] == .SURE) << uint(i)", "u64(m.verdict[i] != .CANNOT) << uint(i)"),
    "face_no_doors": (M, "0x4D49_4D45_5349_5301, u64(m.ins))", "0x4D49_4D45_5349_5301, 0)"),
    "face_unsure": (M, "if sure >> uint(w) & 1 == 0 {continue}\n			h = fold", "h = fold"),
    "face_no_next": (M, "h = fold(fold(h, u64(m.next[i])), m.say[i])", "h = fold(h, m.say[i])"),
    "face_wording": (M, "h = fold(h, answer(m, &z, x) & sure)", "h = fold(h, transmute(u64)m.laws[x & 7])"),
    "fits_one": (F, "for i in 0 ..< p.n {\n		if formula_says", "for i in 0 ..< min(p.n, 1) {\n		if formula_says"),
    "zero_forgotten": (F, "alone[j] = ask(b, 1 << uint(j)) ~ zero", "alone[j] = ask(b, 1 << uint(j))"),
    "wrong_half": (F, "== y {left = half} else {", "!= y {left = half} else {"),
    "half_kept": (F, "				left &~= half\n", "				left = half\n"),
    "table_no_sum": (F, "if i & s != 0 {table[i] ~= table[i ~ s]}", "if i & s != 0 {table[i] ~= table[i]}"),
    "pairs_alone": (F, "ask(b, both) ~ zero ~ alone[i] ~ alone[j]", "ask(b, both) ~ zero ~ alone[i]"),
    "no_order": (F, "&& v[k] < v[k - gap]", "&& v[k] > v[k - gap]"),
    "bare_wire_tells": (F, "- int(terms[0] == 0) > 1", "- int(terms[0] == 0) > 0"),
    "borrow_unsure": (F, "|| !fits(&m.pool, w, terms) {continue}", "{continue}"),
    "few_too_few": (F, "FEW :: 10", "FEW :: 5"),
    "adds_up_always": (O, "!= sum[t] {return false}", "!= sum[t] {return true}"),
    "basis_not_reduced": (O, "if s.basis[i][at] >> wire & 1 == 1 {s.basis[i] ~= v}", "if s.basis[i][at] >> wire & 1 == 2 {s.basis[i] ~= v}"),
    "basis_no_order": (O, "	space_sort(s)\n", ""),
    "no_try": (O, "if poke(b, x) != answer(out, &z, x) {return .LOOK_FURTHER}", "if poke(b, x) != answer(out, &z, x) {return .TOO_BIG}"),
    "start_dark": (O, "out.start, ok = place_in(s, part(quiet[:], look), look)", "_, ok = place_in(s, part(quiet[:], look), look)"),
    "sift_no_letter": (S, "		lead_to(s, b, state)\n		poke(b, u64(letter))\n		said", "		lead_to(s, b, state)\n		said"),
    "path_backwards": (S, "for i in 0 ..< n >> 1 {path[i]", "for i in 0 ..< n >> 2 {path[i]"),
    "search_wrong_way": (S, "if said == truth {lo = mid} else {hi = mid}", "if said != truth {lo = mid} else {hi = mid}"),
    "old_not_asked": (S, "== old {s.next[q * s.letters + c] = u16(sift(s, b, q, c, at))}", "== -1 {s.next[q * s.letters + c] = u16(sift(s, b, q, c, at))}"),
    "future_short": (S, "copy(s.word[f][:], walk[lo + 1:])\n	s.size[f] = len(walk) - lo - 1", "copy(s.word[f][:], walk[lo + 1:])\n	s.size[f] = len(walk) - lo"),
    "checked_always": (S, "out.checked = !s.full && one_state_more(s, b, &filled)", "out.checked = true"),
    "no_last_check": (S, "out.checked = !s.full && one_state_more(s, b, &filled)", "out.checked = !s.full"),
    "numbers_by_find": (S, "if !seen[to] {\n				seen[to], name[to], line[n] = true, u16(n), to", "if !seen[to] {\n				seen[to], name[to], line[n] = true, to, to"),
    "greet_blind": (T, "remembers |= fresh != y[w][t]", "remembers |= false"),
    "old_friend_unseen": (T, "if !same {continue}\n", "if same {continue}\n"),
    "doubt_random_only": (T, "switch below(d, 8) {", "switch below(d, 4) {"),
    "doubt_not_all": (T, "case 1: x = in_mask\n", "case 1: x = 0\n"),
    "doubt_not_own": (T, "last_x, last_y = x, y", "last_x, last_y = x, x"),
    "try_none": (T, "TRY_ALL :: 14", "TRY_ALL :: 1"),
    "no_doubt": (T, "DOUBTS :: 2048", "DOUBTS :: 16"),
    "sure_anyway": (T, "if c.mistakes[w] == 0 && learned >> uint(w) & 1 == 1 {", "if c.mistakes[w] == 0 {"),
    "sure_sloppy": (T, "if c.mistakes[w] == 0 && learned", "if c.mistakes[w] <= 2 && learned"),
    "guess_all": (T, "8 * c.mistakes[w] <= c.doubts", "c.mistakes[w] <= c.doubts"),
    "count_mistakes_not": (T, "c.mistakes[bits.count_trailing_zeros(left)] += 1", "c.mistakes[bits.count_trailing_zeros(left)] = 1"),
    "most_dark": (T, "if 2 * on > m.pool.n", "if on > m.pool.n"),
    "numbers_unsigned": (T, ">> uint(32 - b.outs) if b.outs <= 32", ">> uint(33 - b.outs) if b.outs <= 32"),
    "laws_of_chance": (K, "k.laws * (p + k.laws - (p - ha.n) - (p - hb.n))", "k.laws * p"),
    "laws_no_constant": (K, "	pile(&both, (sa.y[0] ~ sb.y[0]) & common)\n", ""),
    "listens_twice": (K, "				taken |= 1 << uint(v)\n", ""),
    "judge_of_nothing": (K, "bits.count_ones(quiet & loud & sure_wires(a))", "bits.count_ones(quiet & sure_wires(a))"),
    "chain_skips": (C, "for w in words[:7]", "for w in words[:6]"),
    "decode_no_digest": (C, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 40 {return 0, .DIGEST}"),
    "drawn_pairs": (W, "pairs := 12 + mi.below(d, 40)", "pairs := 12 + mi.below(d, 41)"),
    "drawn_subset": (W, "for s := (wires - 1) & wires; s != 0", "for s := wires; s != 0"),
}
PACKAGE = pathlib.Path(__file__).resolve().parent.parent
HOUSE = PACKAGE.parent # the copies take the real tiles from where they are
FLAGS = ["-define:SEED=77", f"-collection:house={HOUSE.as_posix()}", f"-collection:kitsune={(HOUSE / 'kitsune-fst/src').as_posix()}"]

CONTROL = "nothing" # a copy without a fault must pass everything, or the copies themselves are at fault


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
    file, old, new = FAULTS.get(name, (B, "MISSED", "MISSED"))
    copy = work / name
    shutil.rmtree(copy, ignore_errors=True)
    for part in ("src", "boxes", "cold", "cli", "tests", "oracles", "trials", "demo"): shutil.copytree(PACKAGE / part, copy / part)
    text = (copy / file).read_text(encoding="utf-8")
    if name != CONTROL and text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
    (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    for part in ("src", "boxes"):
        for f in (copy / part).glob("*.odin"): f.write_text(f.read_text(encoding="utf-8").replace('"../../', '"house:'), encoding="utf-8", newline="\n")
    built = compile_([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", "-o:speed", *FLAGS])
    if built.returncode: return name, "DOES NOT BUILD " + (built.stdout + built.stderr)[:300]
    if run([copy / "tests.exe"], 30).returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", "-o:speed", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run", "--short"], 60).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", copy / "oracles/verify_mimesis.py", copy / "run", HOUSE]).returncode: return name, "checker"
    if run([sys.executable, "-I", "-B", copy / "trials/page_rule.py", copy / "run"]).returncode: return name, "page"
    return name, "MISSED"


def main():
    work, odin, names = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3:] or list(FAULTS)
    work.mkdir(parents=True, exist_ok=True)
    control = try_fault(work, odin, CONTROL)[1]
    print(f"COPY WITHOUT A FAULT: {'passes' if control == 'MISSED' else control}", flush=True)
    if control != "MISSED": return 1
    with concurrent.futures.ThreadPoolExecutor(3) as pool: results = list(pool.map(lambda n: try_fault(work, odin, n), names))
    by = {}
    for name, verdict in results: by.setdefault(verdict.split()[0], []).append((name, verdict))
    caught = sum(len(by.get(k, [])) for k in ("tests", "gates", "checker", "page"))
    for key, items in by.items():
        for name, verdict in items:
            if key not in ("tests", "gates", "checker", "page"): print(f"{name}: {verdict}")
    print(f"FAULTS PLANTED={len(results)} CAUGHT={caught} BY_TESTS={len(by.get('tests', []))} BY_GATES={len(by.get('gates', []))} BY_CHECKER={len(by.get('checker', []))} BY_PAGE={len(by.get('page', []))}")
    shutil.rmtree(work, ignore_errors=True)
    return 0 if caught == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
