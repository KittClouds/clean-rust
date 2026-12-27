"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.
Left out: joining patches in the wrong order in union.odin. It costs time and never changes an answer.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

E, S, U, M, H, N, G, C = "stab/stab.odin", "src/sheet.odin", "src/union.odin", "src/match.odin", "src/heal.odin", "src/noise.odin", "src/engine.odin", "cold/cold.odin"
FAULTS = {
    "h_forgets_sign": (E, "		s.sign[w] ~= x[w] & z[w]\n		x[w], z[w]", "		x[w], z[w]"),
    "phase_wrong_way": (E, "s.sign[w] ~= x[w] &~ z[w]", "s.sign[w] ~= x[w] & z[w]"),
    "cx_sign": (E, "&~ (xt[w] ~ zc[w])", "& (xt[w] ~ zc[w])"),
    "cz_sign": (E, "& (za[w] ~ zb[w])", "&~ (za[w] ~ zb[w])"),
    "apply_ignores_x": (E, "if has(&p.x, q) {rows ~= s.z[q]}", ""),
    "quarter_turns_lost": (E, "c2[w] ~= (c1[w] & turned &~ back) | (back &~ c1[w])", "c2[w] ~= back"),
    "y_times_x": (E, " | (ax & az & x[w] &~ z[w])", ""),
    "z_times_y": (E, " | (az &~ ax & x[w] & z[w])", ""),
    "picked_sign_dropped": (E, "c2[w] ~ (rows[w] & flip)", "c2[w]"),
    "partner_not_kept": (E, "x[partner] = x[partner] &~ own | (own if px else 0)", "x[partner] = x[partner] &~ own"),
    "minus_ignored_when_tossed": (E, "own if minus != p.minus else 0", "own if minus else 0"),
    "minus_ignored_when_certain": (E, "& 1 == 1) != p.minus", "& 1 == 1)"),
    "carry_lost": (E, "carry = ~carry", "carry = 0"),
    "prefix_short": (E, "{1, 2, 4, 8, 16, 32}", "{1, 2, 4, 8, 16, 16}"),
    "y_not_counted": (E, "quarter += int(bits.count_ones(x & z))", ""),
    "too_many_qubits": (E, "n < 1 || n > MAX_Q", "n < 0 || n > MAX_Q"),
    "chance_repeats": (E, "	s.draws += 1\n", ""),
    "even_sheet_allowed": (S, " && d & 1 == 1", ""),
    "colours_exchanged": (S, "kind == .FLIP && inner_i || kind == .PHASE && inner_j", "kind == .FLIP && inner_j || kind == .PHASE && inner_i"),
    "misread_goes_nowhere": (S, "i16((t + 1) * g.checks + v)", "i16(t * g.checks + v)"),
    "crossing_elsewhere": (S, "return cell < g.d", "return cell == 0"),
    "judge_sees_no_particles": (S, "if odd[v] {return false, harmed}", "if odd[v] && v < 0 {return false, harmed}"),
    "union_grows_double": (U, "u.grown[e] + by, 2)", "u.grown[e] + 2 * by, 2)"),
    "union_forgets_rim": (U, "u.odd[r] && !u.rim[r]", "u.odd[r]"),
    "union_rim_not_inherited": (U, "u.rim[a] |= u.rim[b]", ""),
    "union_odd_not_joined": (U, "u.odd[a] ~= u.odd[b]", "u.odd[a] |= u.odd[b]"),
    "union_ignores_lost": (U, "2 if lost != nil && lost[e] else 0", "0 if lost != nil && lost[e] else 0"),
    "peel_from_root": (U, "for i := n - 1; i >= 0; i -= 1", "for i := 0; i < n; i += 1"),
    "match_lost_not_free": (M, "next := way[v] + (0 if free else 1)", "next := way[v] + 1"),
    "match_rim_farther": (M, "= i16(pass), i16(e)", "= i16(pass) + 1, i16(e)"),
    "match_limit_short": (M, "m.rim_way[s] + longest - 1)", "m.rim_way[s] + longest - 3)"),
    "match_no_blossoms": (M, "		add_blossom(m, u, base, v)\n", "		_ = v\n"),
    "match_blossom_never_opened": (M, "m.side[b] == 1 && m.label[b] == 0 {open_blossom(m, b)}", "m.side[b] == 1 && m.label[b] == -9 {open_blossom(m, b)}"),
    "match_place_unturned": (M, "	flip_order(m.members[b][1:m.count[b]])\n	return m.count[b] - k", "	return m.count[b] - k"),
    "match_stops_early": (M, "for enlarge(m) {}", "_ = enlarge(m)"),
    "match_steps_count_lost": (M, "int(fix[e] && (lost == nil || !lost[e]))", "int(fix[e])"),
    "match_limit_open": (M, "if n == MAX_PARTICLES {return false}", "if n == MAX_PARTICLES {break}"),
    "whisper_unheard": (H, "p.seen_p[:], p.fix_f[:], p.fix_p[:]", "p.seen_p[:], nil, p.fix_p[:]"),
    "whisper_once": (H, "for _ in 0 ..< whispers", "for _ in 0 ..< min(whispers, 1)"),
    "hits_uneven": (N, "phases[c] = v >= rate && v < 3 * rate", "phases[c] = v >= rate && v < 2 * rate"),
    "lost_cells_not_random": (N, "mishaps[e] = v < rate", "mishaps[e] = v < 2 * rate"),
    "stored_y_wrong": (G, "	if l == .Y {st.put(&p, at, .Y)}\n", ""),
    "steer_unsteered": (G, "got != minus {st.apply", "got == minus {st.apply"),
    "readings_unhealed": (G, "minus ~= readings[c] != p.fix_f[c]", "minus ~= readings[c]"),
    "chain_skips_a_field": (C, "for w in words[:7] {", "for w in words[1:7] {"),
    "file_digest_ignored": (C, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 99 {return 0, .DIGEST}"),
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
    for part in ("stab", "src", "exact", "cold", "cli", "tests"): shutil.copytree(PACKAGE / part, copy / part)
    text = (copy / file).read_text(encoding="utf-8")
    if text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
    (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    built = compile_([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", "-o:speed", *FLAGS])
    if built.returncode: return name, "DOES NOT BUILD " + (built.stdout + built.stderr)[:300]
    if run([copy / "tests.exe"], 30).returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", "-o:speed", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run"]).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", PACKAGE / "oracles/verify_synodia.py", copy / "run"]).returncode: return name, "checker"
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
