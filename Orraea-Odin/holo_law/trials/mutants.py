"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

M, H, W, A, T, F = "src/morphism.odin", "src/hologram.odin", "src/firewall.odin", "src/analogy.odin", "src/types.odin", "cold/cold.odin"
FAULTS = {
    "padding_ignored": (M, "l.feat > 1 || l.pad != {}", "l.feat > 1"),
    "zero_line_allowed": (M, " && (c != 0 || d != 0)", ""),
    "empty_interval_allowed": (M, "b <= 16 && a < b", "b <= 16 && a <= b"),
    "threshold_included": (M, "(x < i64(l.p[1])) == ", "(x <= i64(l.p[1])) == "),
    "interval_end_included": (M, "x < i64(l.p[1]) else 0", "x <= i64(l.p[1]) else 0"),
    "flip_forgotten_in_apply": (M, "k >= 2 && m.flip == 1", "k >= 3 && m.flip == 1"),
    "flip_forgotten_in_inverse": (M, "&& !(k >= 3 && m.flip == 1)", ""),
    "flip_of_the_first": (M, "k >= 3 && m2.flip == 1", "k >= 3 && m1.flip == 1"),
    "grammar_unchecked": (M, "if src.gram != m.gram {return {}, .REFUSED_GRAMMAR_MISMATCH}", ""),
    "result_unchecked": (M, "if !validate_law(dst) {return {}, .REFUSED_DOMAIN_INVALID}", ""),
    "compact_takes_the_first": (M, "both[1] if size(both[1]) < size(both[0]) else both[0]", "both[0] if size(both[0]) >= 0 else both[1]"),
    "ceiling_open": (M, "if !in_range(v, -PARAM_CEIL, PARAM_CEIL) {return {}, .REFUSED_DOMAIN_INVALID}", ""),
    "floor_above": (H, "best >= h.dot_min", "best > h.dot_min"),
    "margin_ignored": (H, "&& s.margin >= h.margin", ""),
    "margin_above": (H, "s.margin >= h.margin", "s.margin > h.margin"),
    "second_lost": (H, "second, best, index = best, d, i", "best, index = d, i"),
    "tie_vector_ignored": (H, "& 1 == 1\n\t\t\tv[w]", "& 1 == 2\n\t\t\tv[w]"),
    "key_not_turned": (H, "hv_rot_words(&nodes[dst], 1, n_words)", "hv_rot_words(&nodes[dst], 0, n_words)"),
    "bank_by_target_only": (H, "(dst * 3 + src) & (n_banks - 1)", "(dst * 3) & (n_banks - 1)"),
    "empty_bank_zero": (H, "0x484F_4C33_9000 + u64(b)", "0x484F_4C33_9001 + u64(b)"),
    "origin_not_needed": (W, "if rec.root_mask == 0 {", "if rec.root_mask == 0 && s > 99 {"),
    "circle_by_root_ignored": (W, "rec.root_mask & bit(target) != 0 || ", ""),
    "circle_by_edge_ignored": (W, " || rec.edge_mask & n.out_edges[target] != 0 {", " {"),
    "quarantined_may_vote": (W, "!rec.active || rec.quarantined || rec.tier == .NONE", "!rec.active || rec.tier == .NONE"),
    "unknown_edge_votes": (W, "if !snap.ok || n.edge_no[s][target] < 0 {continue}", "if !snap.ok {continue}"),
    "majority_of_half": (W, "top_count << 1 <= v.n_valid", "top_count << 1 < v.n_valid"),
    "plurality_is_enough": (W, "if top_count < 2 || top_count << 1 <= v.n_valid {", "if top_count < 2 {"),
    "one_witness_is_enough": (W, "if top_count < 2 || ", "if "),
    "tie_called_plurality": (W, ".CONTESTED_TIE if top_count == runner_up else .CONTESTED_PLURALITY", ".CONTESTED_PLURALITY"),
    "one_origin_is_enough": (W, "separate_pro >= 2 && separate_pro", "separate_pro >= 1 && separate_pro"),
    "origins_not_weighed": (W, "&& separate_pro > separate_con", "&& separate_pro + 99 > separate_con"),
    "single_root_certified": (W, "dissent != 0 || ones(v.root_mask) < 2", "dissent != 0"),
    "derived_ignores_dissent": (W, "if dissent != 0 || ones(v.root_mask) < 2", "if ones(v.root_mask) < 2"),
    "roots_not_joined": (W, "v.root_mask |= a.roots", "v.root_mask = a.roots"),
    "edges_not_joined": (W, "v.edge_mask |= a.edges", "v.edge_mask = a.edges"),
    "thirteenth_dropped": (W, "if v.n_valid == MAX_WITNESSES {return {status = .REFUSED_DOMAIN_INVALID, flags = FLAG_TOO_MANY, n_valid = v.n_valid}}", "if v.n_valid == MAX_WITNESSES {break}"),
    "packing_greedy": (W, "for j in from ..< len(ms) {", "for j in from ..< min(from + 1, len(ms)) {"),
    "empty_origin_counts": (W, "if m == 0 {continue}", ""),
    "never_judged_again": (W, "if !usable(c.records[t]) || c.records[t].edge_mask != 0 {verdicts[t]", "if !usable(c.records[t]) {verdicts[t]"),
    "relation_never_blamed": (W, "if v.accused & bit(w) == 0 || !confirmed_elsewhere(c, verdicts[:n.n_nodes], w, t) {continue}", "if v.accused & bit(w) == 0 || !confirmed_elsewhere(c, verdicts[:n.n_nodes], w, t) || w >= 0 {continue}"),
    "blamed_on_one_voice": (W, "count >= 2 {return true}", "count >= 1 {return true}"),
    "home_does_not_count": (W, "&& !at_home", "&& (!at_home || w >= 0)"),
    "conflict_ignored": (W, "if u.support >= v.support {void", "if u.support >= v.support + 99 {void"),
    "weaker_accuser_stands": (W, "if v.support >= u.support {void", "if v.support >= u.support + 99 {void"),
    "even_match_to_the_accuser": (W, "if v.support >= u.support {void", "if v.support > u.support {void"),
    "contested_law_stays": (W, "|| belnap_of(v.status) == .CONTESTED ||", "||"),
    "contradicted_law_stays": (W, " || v.tier != .NONE && v.law != c.records[t].law {fallen", " {fallen"),
    "fall_does_not_spread": (W, "if v.edge_mask & tainted != 0 {void", "if v.edge_mask & tainted == ~u64(0) {void"),
    "taint_from_fallen_ignored": (W, "if (guilty | fallen) & bit(w) != 0 {tainted", "if guilty & bit(w) != 0 {tainted"),
    "tainted_laws_stay": (W, "(!c.records[t].active || c.records[t].edge_mask & tainted == 0) {continue}", "true {continue}"),
    "no_acquittal": (W, "	if c.accused_by[w] != 0 {return}\n", "	if c.accused_by[w] != 0 || w >= 0 {return}\n"),
    "acquitted_not_heard": (W, "if !usable(c.records[w]) {c.records[w] = c.first[w]}", ""),
    "blame_keeps_accusation": (W, "				drop_accusation(c, w, t)\n", ""),
    "settled_not_said": (W, "			c.settled = true\n", ""),
    "one_place_enough": (A, "		enough ||= !same_point if law.gram == GRAM_C1_INTERVAL else !same_place", "		enough ||= !same_point || same_place"),
    "point_twice_enough": (A, "!same_point if law.gram", "(!same_point || true) if law.gram"),
    "silent_probes_count": (A, "if said == 0 {continue}", ""),
    "rivals_ignored": (A, "if !apart {return .REFUSED_NON_DISCRIM, .NONE}", ""),
    "last_best_point": (A, "if d > gap {gap, at", "if d >= gap {gap, at"),
    "second_axis_fixed": (A, "on_x1 := dom if a.feat == 1 || b.feat == 1 else dom[:1]", "on_x1 := dom[:1]"),
    "context_fixed": (A, "on_ctx := ctxs if a.gram == GRAM_C2_PARITY || b.gram == GRAM_C2_PARITY else ctxs[:1]", "on_ctx := ctxs[:1]"),
    "equal_called_ok": (A, ".OK if gap > 0 else .OBS_EQUIVALENT", ".OK"),
    "no_points_equivalent": (A, "if len(dom) == 0 || len(ctxs) == 0 {return {}, 0, .REFUSED_VACUOUS_PROBES}", "if len(dom) == 0 || len(ctxs) == 0 {return {}, 0, .OBS_EQUIVALENT}"),
    "reflection_dropped": (A, "for m in both {", "for m in both[:1] {"),
    "ambiguous_guess": (A, "		r.status = .AMBIGUOUS_MORPHISM\n", "		r.status, r.n = .ANALOGY_CERTIFIED, 1\n"),
    "certified_unverified": (A, "if r.status == .OK {r.status = .ANALOGY_CERTIFIED}", "r.status, r.tier = .ANALOGY_CERTIFIED, .EXT_VERIFIED"),
    "missing_axiom_ignored": (A, "word_axiom_mask != 0 && missing == 0", "word_axiom_mask != 0"),
    "nothing_declared_passes": (A, "word_axiom_mask != 0 && missing == 0", "missing == 0"),
    "provenance_undercharged": (A, "s.provenance = n_laws << 4", "s.provenance = n_laws << 3"),
    "chain_skips_a_field": (T, "if i == 5 {continue}", "if i == 5 || i == 3 {continue}"),
    "file_digest_ignored": (F, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 99 {return 0, .DIGEST}"),
    "file_chain_ignored": (F, "|| hl.chain_root(root, &r) != r.origin_root", ""),
}
PACKAGE = pathlib.Path(__file__).resolve().parent.parent
FLAGS = ["-vet", "-warnings-as-errors"]


def run(args): return subprocess.run([str(a) for a in args], capture_output=True, text=True, errors="replace")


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
    tests = compile_([odin, "test", copy / "tests", f"-out:{copy}/tests.exe", "-o:minimal", *FLAGS])
    said = tests.stdout + tests.stderr
    if tests.returncode and "Finished" not in said: return name, "DOES NOT BUILD " + said[:300]
    if tests.returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", "-o:speed", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run"]).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", PACKAGE / "oracles/verify_holo_law.py", copy / "run"]).returncode: return name, "checker"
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
