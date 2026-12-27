"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

W, L, D, C, G, R, H = "src/world.odin", "src/life.odin", "src/dice.odin", "cold/cold.odin", "cli/gates.odin", "rules/rules.odin", "rules/healer.rule"
FAULTS = {
    "roll_shift": (D, "d.b ~ d.b >> 9", "d.b ~ d.b >> 8"),
    "roll_turn": (D, "d.c << 21 | d.c >> 11", "d.c << 21 | d.c >> 12"),
    "roll_count": (D, "d.count += 1", "d.count += 2"),
    "below_biased": (D, "u64(roll(d)) * u64(n) >> 32", "u64(roll(d) >> 1) * u64(n) >> 32"),
    "chance_equal": (D, "* 1_000_000 >> 32 < u64(rate)", "* 1_000_000 >> 32 <= u64(rate)"),
    "scramble_weak": (D, "* 0xC2B2_AE35", "* 0xC2B2_AE34"),
    "places": (W, "(inner_i if (i + j) & 1 == 0 else inner_j)", "(inner_j if (i + j) & 1 == 0 else inner_i)"),
    "size_open": (W, "d >= 3 && d <= MAX_D", "d >= 3 && d <= MAX_D + 2"),
    "stone_inside": (W, "r >= 0 && c >= 0 && r < w.d && c < w.d else 0xFFFF", "r >= 0 && c >= 0 && r <= w.d && c < w.d else 0xFFFF"),
    "stone_nowhere": (W, "if word < VALUES || di & dj & 1 == 0 {return 0xFFFF}", "if word < WORDS || di & dj & 1 == 0 {return 0xFFFF}"),
    "far_arm": (W, "di >= -1 && di <= 1", "di >= -1 && di <= 2"),
    "true_lies": (W, "return u16(x >> 16) if x & 1 == 1 else 0", "return u16(x >> 16)"),
    "odd_kind": (W, "cells := &w.cells[(i + j) & 1]", "cells := &w.cells[i & 1]"),
    "turn_other_cell": (W, "w.cells[(i + j) & 1][r * w.d + c] ~= true", "w.cells[(i + j) & 1][c * w.d + r] ~= true"),
    "whole_forgets": (W, "if !right || w.whole[at] {return}", "if !right || !w.whole[at] {return}"),
    "whole_short": (W, "for v, k in w.healthy[:VALUES] {same &= w.tiles[at][k] == v}\n\tw.whole[at] = same\n}\n\n// One", "same = right\n\tw.whole[at] = same\n}\n\n// One"),
    "no_dice": (W, "r[15] = k.dice", "r[14] = k.dice"),
    "set_sign": (W, "case .Set: r[a] = code & 255", "case .Set: r[a] = u16(i16(i8(code)))"),
    "inc_plain": (W, "r[a] += u16(i16(i8(code)))", "r[a] += code & 255"),
    "get_true_wire": (W, "r[a] = lie(k, word)\n", "r[a] = w.tiles[at][word]\n"),
    "put_true_wire": (W, "{value = lie(k, word)}", "{value = r[a]}"),
    "two_hands": (W, "if held >= 0 && held != to {continue}", "if held < -1 {continue}"),
    "tied_not": (W, "if w.tied {continue}", "if w.tied && word < 0 {continue}"),
    "look_right": (W, "u16(odd(w, i, j) != k.wrong)", "u16(odd(w, i, j))"),
    "turn_often": (W, "			turned = true\n", ""),
    "sub_other": (W, "r[a] = r[b] - r[c]", "r[a] = r[c] - r[b]"),
    "shr_wide": (W, "r[b] >> uint(r[c] & 15)", "r[b] >> uint(r[c] & 31)"),
    "less_equal": (W, "u16(r[b] < r[c])", "u16(r[b] <= r[c])"),
    "jump_off": (W, "if r[a] != 0 {pc = (pc + int(i8(code))) & 127}", "if r[a] != 0 {pc = (pc + int(i8(code)) + 1) & 127}"),
    "short_ignores_wires": (L, "!w.fast || k.wires != 0 {return false}", "!w.fast {return false}"),
    "short_ignores_sick": (L, "&& !w.whole[place(y, x)] {return false}", "&& w.n < 0 {return false}"),
    "short_quarter": (L, "word := VALUES + (side - n) & 3", "word := VALUES + (side + n) & 3"),
    "short_tie": (L, "if x < near {near, way = x, side}", "if x <= near {near, way = x, side}"),
    "short_patience": (L, "if age > 2 * best", "if age >= 2 * best"),
    "short_show": (L, "if age > 0 {", "if age > 1 {"),
    "hit_y": (L, "if letter != 0 {w.cells[Kind.PHASE]", "if letter == 1 {w.cells[Kind.PHASE]"),
    "wires_five": (L, "if b != 4 && chance", "if b != 5 && chance"),
    "strike_whole": (L, "	w.whole[at] = same\n	w.struck", "	w.struck"),
    "junk_not": (L, "if w.junk {", "if w.junk && at < 0 {"),
    "finish_blind": (L, "crossed(w, .FLIP) || crossed(w, .PHASE)", "crossed(w, .FLIP)"),
    "crossed_turned": (L, "i if kind == .FLIP else i * w.d", "i * w.d if kind == .FLIP else i"),
    "finish_early": (L, "if lights(w) == 0 {", "if lights(w) <= 2 {"),
    "peace_not": (L, "	w.rates = {}\n", ""),
    "digest_values": (L, "for v in w.tiles[place(int(at >> 8), int(at & 255))] {", "for v in w.tiles[place(int(at >> 8), int(at & 255))][:VALUES] {"),
    "rule_patience": (H, "lit:    add t best best", "lit:    add t best zero"),
    "rule_vote": (H, "        set t 8\n", "        set t 10\n"),
    "rule_coin": (H, "        set t 4  ", "        set t 5  "),
    "rule_no_give": (H, "        put y w who", "        put y w zero"),
    "rule_far": (H, "        set near 62", "        set near 40"),
    "rule_stone": (H, "differs: add t x one\n        jz t none ", "differs: add t x zero\n        jz t none "),
    "list_order": (R, "0xF1, 0x11, 0x1F, 0xFF", "0xF1, 0x1F, 0x11, 0xFF"),
    "first_far": (R, "body[k] = ar.FAR + 1", "body[k] = 0"),
    "chain_skips": (C, "for w in words[:7]", "for w in words[:6]"),
    "decode_no_digest": (C, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 40 {return 0, .DIGEST}"),
    "decode_head": (C, "if root != get(data[8:], 8) {return 0, .CHAIN}", ""),
    "seed_blind": (G, "int(t.rates.tile), int(t.rates.wire), shot", "int(t.rates.tile), int(t.rates.wire), shot >> 1"),
    "asleep_works": (G, "{ar.hurt(w)}", "{ar.wake(w)}"),
    "slow_not_slow": (G, "w.fast = !t.slow &&", "w.fast = t.slow &&"),
    "count_lost": (G, "t.lost += int(end == .LOST)", "t.lost += int(end == .KEPT)"),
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
    for part in ("src", "cold", "cli", "tests", "rules", "oracles", "trials", "demo"): shutil.copytree(PACKAGE / part, copy / part)
    text = (copy / file).read_text(encoding="utf-8")
    if text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
    (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    built = compile_([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", "-o:speed", *FLAGS])
    if built.returncode: return name, "DOES NOT BUILD " + (built.stdout + built.stderr)[:300]
    if run([copy / "tests.exe"], 30).returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", "-o:speed", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run", "--short"], 60).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", copy / "oracles/verify_ariadne.py", copy / "run"]).returncode: return name, "checker"
    if run([sys.executable, "-I", "-B", copy / "trials/page_rule.py", copy / "run"]).returncode: return name, "page"
    return name, "MISSED"


def main():
    work, odin, names = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3:] or list(FAULTS)
    work.mkdir(parents=True, exist_ok=True)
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
