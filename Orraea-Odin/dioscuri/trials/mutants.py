"""Planted faults: each changes one place in a copy of the package; the tests, or a small hunt with its marks and the checker, must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, json, pathlib, shutil, subprocess, sys

P, R, T, X, H, V, SC, BX, SV, RP = "src/pokes.odin", "src/print.odin", "src/twins.odin", "src/boxed.odin", "cli/hunt.odin", "cli/survey.odin", "tools/scan.py", "tools/box.py", "tools/survey.py", "tools/report.py"
FAULTS = {
    "signed_too_wide": (P, "if l.signed && (!a.signed || a.bits < l.bits) {return false}", "if l.signed && a.bits < l.bits {return false}"),
    "sign_bit_forgotten": (P, "a.bits < l.bits + u8(a.signed)", "a.bits < l.bits"),
    "bools_alone": (P, "	return some\n", "	return true\n"),
    "one_seed_for_all_levels": (P, "mi.dice_from(seed ~ u32(level) * 0x9E37_79B9)", "mi.dice_from(seed)"),
    "nothing_small": (P, "case 4: v &= 15", "case 4: v &= 0xFFFF_FFFF"),
    "nothing_sparse": (P, "v = 1 << uint(v & 63) | 1 << uint(v >> 6 & 63)", "v = v"),
    "nothing_at_the_rim": (P, "v = (0 - (v & 1)) ~", "v = v ~"),
    "no_neighbours": (P, "v = row[(c + 7) & 7] + (v & 3) if c > 0 else v & 255", "v = v"),
    "bool_as_number": (P, "if a.bits == 1 {return v & 1}", "if a.bits == 1 {return v}"),
    "sign_not_carried": (P, "return u64(i64(v << up) >> up) if signed else v << up >> up", "return v << up >> up"),
    "own_level_unsized": (P, "if level == OWN {bits, signed = a.bits, a.signed}", "if level == OWN {bits = a.bits}"),
    "order_ignored": (P, "a[i] = cut(row[order[i]], f.args[i], level)", "a[i] = cut(row[i], f.args[i], level)"),
    "orders_missing": (P, "{1, 1, 2, 6, 24}", "{1, 1, 1, 6, 24}"),
    "order_of_shuffled": (P, "for j := at; j > i; j -= 1", "for j := at; j > i + 1; j -= 1"),
    "words_exact_only": (P, "rows[j][c] = w + d - 1", "rows[j][c] = w"),
    "words_first_argument": (P, "rows[j][c] = w + d - 1", "rows[j][0] = w + d - 1"),
    "every_overlaps": (P, "at += uint(f.args[i].bits)", "at += uint(f.args[i].bits) - 1"),
    "few_too_many": (P, "return n if n <= FEW else 0", "return n if n <= FEW + 1 else 0"),
    "shape_no_cell": (R, "u64(a.cell) << 9 |", "0 |"),
    "shape_no_sign": (R, "u64(a.signed) << 8 | u64(a.bits)", "u64(a.bits)"),
    "shape_no_outs": (R, "u64(f.m) << 8 | u64(level)", "u64(level)"),
    "print_first_order": (R, "if h < p.hash {", "if k == 0 {"),
    "print_first_answer": (R, "			for v in r[:f.m] {h = mi.fold(h, v)}\n		}\n		if h", "			h = mi.fold(h, r[0])\n		}\n		if h"),
    "best_order_lost": (R, "p.hash, p.order = h, k", "p.hash = h"),
    "constant_speaks": (R, "least := against[c][8]", "least := len(rows)"),
    "handed_back_speaks": (R, "for i in 0 ..< f.n {least = min(least, against[c][i])}", ""),
    "second_in_plain_order": (R, "o := order_of(f.n, order)\n	h = shape_of", "o := order_of(f.n, 0)\n	h = shape_of"),
    "second_not_every": (R, "1 << uint(few) if few > 0", "1 << uint(few - 1) if few > 0"),
    "second_forgets": (R, "		for v in r[:f.m] {h = mi.fold(h, v)}\n	}\n	return\n}\n\ndigest", "		h = mi.fold(h, r[0])\n	}\n	return\n}\n\ndigest"),
    "digest_first": (R, "for v in r[:m] {h = mi.fold(h, v)}", "h = r[0]"),
    "vote_wrong": (R, "c.lead += 1 if c.held == v else -1", "c.lead += 1"),
    "mere_speaks": (R, "for i in 0 ..< f.n {mere ||= v == cut(row[i], f.args[i], level)}", ""),
    "meet_anywhere": (T, "if f.n != g.n || f.m != g.m {return -1}", "if f.n != g.n {return -1}"),
    "meet_unsafe": (T, "both := f.safe & g.safe", "both := f.safe | g.safe"),
    "types_reused": (T, "				used |= 1 << uint(i)\n", ""),
    "duel_blind": (T, "answer(g, &row, level, og, &b)", "answer(f, &row, level, of, &b)"),
    "near_only_agreement": (T, "|| !same {", "{"),
    "box_columns_mixed": (X, "in_.at[c] = b.ins", "in_.at[i] = b.ins"),
    "box_wires_dark": (X, "in_.wide[c] = max(in_.wide[c], u8(64 - bits.count_leading_zeros(v ~ u64(i64(v) >> 63))))", "in_.wide[c] = f.outs[c]"),
    "box_sign_lost": (X, "if in_.sign >> uint(c) & 1 == 1 {in_.wide[c] += 1}", ""),
    "box_answers_overlap": (X, "at += uint(w)", "at += uint(w) - 1"),
    "box_sign_always": (X, "if in_.wide[c] == 64 {in_.sign &~= 1 << uint(c)}", ""),
    "box_too_wide": (X, "if outs > 64 {return -1}", "if outs > 128 {return -1}"),
    "groups_first_round": (H, "key := [2]u64{p.hash, p.second}", "key := [2]u64{p.hash, 0}"),
    "groups_no_silence": (H, "p.tried && p.speaks >= di.ENOUGH", "p.tried"),
    "words_left_out": (V, "di.words_of(level, SEED + 1, table.WORDS[:], fresh[level])", "di.rows_of(level, SEED + 1, fresh[level])"),
    "learns_in_plain_order": (V, "di.box_of(f, level, p.order,", "di.box_of(f, level, 0,"),
    "box_sign_dropped": (BX, "truth[a.lstrip(\"^\") in SIGNED]", "truth[False]"),
    "box_cell_unseen": (BX, "+ [WIDTH[a[1:]] for a in f[\"args\"] if a[0] == \"^\"]", ""),
    "box_words_none": (BX, "if 256 <= v < 1 << 64: words.add(v)", "if v == 256: words.add(v)"),
}
CONTROL = "copy without a fault"
FLAGS = ("-o:speed", "-microarch:native")
PACKAGE = pathlib.Path(__file__).resolve().parent.parent
HOUSE = PACKAGE.parent
# A small house for the hunt: a few tiles that hold the twins of the rewritten functions and the ones the checker knows.
SMALL = "act/src act_law/src angelia/src apate/src boundary/src camp-fang-a001/src cbwa-v2/src chronogenesis-a001/src docalc/src exuvia/src ferryman/src hephaestus/src holo_law/src kintsugi-fano/src nemesis/src noesis/src ntt/src paladin/src pantheon/reactions/alkahest-archetype-a013/src symphonia/src yggdrasil/src kitsune-vault/src".split()

def run(args, seconds=120):
    try: return subprocess.run([str(a) for a in args], capture_output=True, text=True, errors="replace", timeout=seconds)
    except subprocess.TimeoutExpired as e: return subprocess.CompletedProcess(args, 99, "", "too long")

def build(args):
    done = run(args)
    said = done.stdout + done.stderr
    return run(args) if done.returncode and ".odin(" not in said else done # once more if the compiler itself fell over

def small_hunt(copy, odin):
    """Everything from the scan to the checker on the small house. Returns what went wrong, or None."""
    w = copy / "w"
    w.mkdir(exist_ok=True)
    py = [sys.executable, "-I", "-B"]
    if run([*py, copy / "tools/scan.py", HOUSE, w / "functions.json", "--only", *(HOUSE / s for s in SMALL), PACKAGE / "planted"]).returncode: return "scan"
    if run([*py, copy / "tools/box.py", HOUSE, w / "functions.json", w, odin]).returncode: return "boxes"
    colls = [f"-collection:house={copy / 'house'}", f"-collection:packs={w / 'packs'}", f"-collection:work={w}", "-define:SEED=11"]
    made = build([odin, "build", copy / "cli", *colls, *FLAGS, f"-out:{w / 'hunt.exe'}"])
    if made.returncode: return "DOES NOT BUILD " + (made.stdout + made.stderr)[:300]
    if run([*py, copy / "tools/survey.py", w / "hunt.exe", w / "boxed.json", w / "safe.json"]).returncode: return "survey"
    if run([*py, copy / "tools/box.py", HOUSE, "-", w, odin, "--table", w]).returncode: return "table"
    made = build([odin, "build", copy / "cli", *colls, *FLAGS, f"-out:{w / 'hunt.exe'}"])
    if made.returncode: return "DOES NOT BUILD " + (made.stdout + made.stderr)[:300]
    if run([w / "hunt.exe", w / "run"]).returncode: return "hunt"
    sys.path.insert(0, str(PACKAGE / "tools"))
    import report
    m = report.marks(*report.load(w / "boxed.json", w / "run"))
    wrong = [k for k in ("planted_missed", "decoys_taken_for_twins", "same_text_split", "one_face_two_groups", "one_group_two_faces") if m[k]]
    if wrong or not m["paladin_exuvia"] or m["whole_masks"] < 20: return "marks " + json.dumps({k: m[k] for k in [*wrong, "paladin_exuvia", "whole_masks"]})[:200]
    done = run([*py, copy / "oracles/verify_dioscuri.py", w / "run", w / "boxed.json"])
    return "checker " + done.stdout[:200] + done.stderr[-200:] if done.returncode else None

def try_fault(work, odin, name):
    copy = work / name.replace(" ", "_") / "dioscuri"
    shutil.rmtree(copy.parent, ignore_errors=True)
    for part in ("src", "cli", "tests", "planted", "tools", "oracles"): shutil.copytree(PACKAGE / part, copy / part, ignore=shutil.ignore_patterns("__pycache__"))
    for part in ("mimesis/src", "act_law-a004/src"): shutil.copytree(HOUSE / part, copy.parent / part)
    if name != CONTROL:
        file, old, new = FAULTS[name]
        text = (copy / file).read_text(encoding="utf-8")
        if text.count(old) != 1: return name, f"NOT PLANTED ({text.count(old)} places)"
        (copy / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    (copy / "house").mkdir()
    for part in ("src",): shutil.copytree(copy / part, copy / "house/dioscuri" / part)
    shutil.copytree(copy.parent / "mimesis", copy / "house/mimesis")
    shutil.copytree(copy.parent / "act_law-a004", copy / "house/act_law-a004")
    # The program must see one library, not two: it takes it from the same place as the table.
    for f in (copy / "cli").glob("*.odin"): f.write_text(f.read_text(encoding="utf-8").replace('"../src"', '"house:dioscuri/src"').replace('"../../mimesis/src"', '"house:mimesis/src"'), encoding="utf-8", newline="\n")
    made = build([odin, "build", copy / "tests", "-build-mode:test", f"-out:{copy}/tests.exe", *FLAGS])
    if made.returncode: return name, "DOES NOT BUILD " + (made.stdout + made.stderr)[:300]
    if run([copy / "tests.exe"], 30).returncode: verdict = "tests"
    else: verdict = small_hunt(copy, odin) or "MISSED"
    if verdict not in ("MISSED", "tests") and not verdict.startswith("DOES"): verdict = "hunt " + verdict
    shutil.rmtree(copy.parent, ignore_errors=True)
    return name, verdict

def main():
    work, odin, names = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3:] or list(FAULTS)
    work.mkdir(parents=True, exist_ok=True)
    control = try_fault(work, odin, CONTROL)[1]
    print(f"COPY WITHOUT A FAULT: {'passes' if control == 'MISSED' else control}", flush=True)
    if control != "MISSED": return 1
    with concurrent.futures.ThreadPoolExecutor(3) as pool: results = list(pool.map(lambda n: try_fault(work, odin, n), names))
    tests, hunts = (sum(v.startswith(k) for _, v in results) for k in ("tests", "hunt"))
    for name, v in results:
        if not v.startswith("tests"): print(f"{name}: {v}")
    print(f"FAULTS PLANTED={len(results)} CAUGHT={tests + hunts} BY_TESTS={tests} BY_THE_SMALL_HUNT={hunts}")
    return 0 if tests + hunts == len(results) else 1

if __name__ == "__main__":
    sys.exit(main())
