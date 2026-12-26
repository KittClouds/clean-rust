"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

D, L, C, T, F = "src/drc_comm.odin", "src/local_sub.odin", "src/compiler.odin", "src/types.odin", "cold/cold.odin"
FAULTS = {
    "cycle_only_next_door": (D, "for b in path[:i] {", "for b in path[max(i - 1, 0):i] {"),
    "cycle_ignored": (D, "if a == b { ", "if a == b && a > 99 { "),
    "ceiling_one_side": (D, "r.lo <= r.hi && r.lo >= -SAFE_VAL_CEIL && r.hi", "r.lo <= r.hi && r.hi"),
    "ceiling_off_by_one": (D, "r.hi <= SAFE_VAL_CEIL}", "r.hi <= SAFE_VAL_CEIL + 1}"),
    "dead_wire_ignored": (D, "if out == {} { ", "if out == {} && i > 99 { "),
    "input_range_unchecked": (D, "if !fits(dom_x0) || !fits(dom_x1) {\n\t\tr.status", "if false {\n\t\tr.status"),
    "range_forgets_silence": (D, "if !always || on != d {", "if !always {"),
    "range_forgets_parity": (D, "always = a.mask == 0", "always = true"),
    "range_two_corners": (D, "one, two = min(p, q, r, t), max(p, q, r, t)", "one, two = min(p, t, t + 0 * (q + r)), max(p, t)"),
    "wire_always_x0": (D, "return a.var_idx != 0 && a.grammar != GRAM_C3_BILINEAR", "return false"),
    "wire_product_as_x1": (D, "return a.var_idx != 0 && a.grammar != GRAM_C3_BILINEAR", "return a.var_idx != 0"),
    "range_wrong_wire": (D, "out = law_output_interval(a, dom_x0, r.range[i - 1])", "out = law_output_interval(a, r.range[i - 1], dom_x1)"),
    "gate_inverted": (D, "if eval_law(gate, x0, x1, ctx) != 0 else 0", "if eval_law(gate, x0, x1, ctx) == 0 else 0"),
    "defect_signed": (D, "defect += abs64(p - q)\n\t}\n\treturn defect", "defect += p - q\n\t}\n\treturn defect"),
    "perm_tag_blind": (D, "BELNAP_TRUE if r.defect[k] == 0 else BELNAP_FALSE", "BELNAP_TRUE"),
    "unsafe_order_called_false": (D, "r.tag[k] = BELNAP_UNKNOWN", "r.tag[k] = BELNAP_FALSE"),
    "tug_needs_no_overlap": (D, "if f == 0 || g == 0 {continue}", ""),
    "tug_at_exactly_twice": (D, "r.abs_sum > (r.net_sum << 1)", "r.abs_sum >= (r.net_sum << 1)"),
    "band_takes_the_violation": (L, "lo = p.key + 1", "lo = p.key"),
    "band_skips_the_last_run": (L, "\tconsider(&best, lo, pts[n - 1].key + 1, f_exp, g_cheap, xs0, xs1, axis, eps_tol)\n", ""),
    "tolerance_off_by_one": (L, "return diff32(exp, cheap) > eps_tol", "return diff32(exp, cheap) >= eps_tol"),
    "circle_touches_the_violation": (L, "r_sq := min(nearest - 1,", "r_sq := min(nearest,"),
    "circle_unchecked": (L, "if violates(f_exp[i], g_cheap[i], eps_tol) {return 0, false}", ""),
    "second_axis_ignored": (L, "if other.covered > best.covered {best = other}", "_ = other"),
    "width_not_cut": (L, "i16(min(hi - lo, MAX_WIDTH))", "i16(hi - lo)"),
    "shape_needs_four": (C, "(sum_sq << 3)", "(sum_sq << 1)"),
    "shape_share_ignored": (C, "(sum_s << 2) >= tot_l1 && ", ""),
    "shape_one_axis": (C, "for axis in 0 ..< 3 {", "for axis in 0 ..< 1 {"),
    "sign_gate_open": (C, "d_sign * d_sign >= (n_act << 4)", "d_sign * d_sign >= 0"),
    "sign_gate_stiffer": (C, "d_sign * d_sign >= (n_act << 4)", "d_sign * d_sign >= 20 * n_act"),
    "tail_too_short": (C, "n_act >= 10 && disagree", "n_act >= 9 && disagree"),
    "tail_gone": (C, "n_act >= 10 && disagree", "n_act >= 1000 && disagree"),
    "share_ignored": (C, "(d1 << 2) >= p_l1 && ", ""),
    "upgrade_five_points": (C, "n_d >= 6", "n_d >= 5"),
    "upgrade_damage_ignored": (C, "gain > (dmg << 1) && (d_s", "(d_s"),
    "upgrade_open": (C, "(d_s * d_s >= (n_d << 4) || losses == 0)", "true"),
    "b_chooses": (C, "a := l1_on(preds[:p.n], y, idx_A)", "a := l1_on(preds[:p.n], y, idx_B)"),
    "ties_ignore_b": (C, "if b.found && a == b.err_A && e >= b.err_B {return}", "if b.found && a == b.err_A {return}"),
    "budget_off_by_one": (C, "if price > max_cost_budget {break}", "if price > max_cost_budget + 1 {break}"),
    "tolerance_ignored": (C, "if kept.err_A <= tol_l1 && kept.err_B <= tol_l1 {break}", ""),
    "stops_on_half_b": (C, "kept.err_A <= tol_l1 && ", ""),
    "stops_on_half_a": (C, " && kept.err_B <= tol_l1 {break}", " {break}"),
    "worth_gone": (C, "&& !worth_the_price(new, old, y, idx_A, idx_B)", ""),
    "worth_replaces_wins": (C, "!holdout_diff_upgrade_ok(new, old, y, idx_B) && ", ""),
    "worth_five": (C, "UPGRADE_WORTH :: i64(6)", "UPGRADE_WORTH :: i64(5)"),
    "worth_seven": (C, "UPGRADE_WORTH :: i64(6)", "UPGRADE_WORTH :: i64(7)"),
    "worth_strictly": (C, ">= UPGRADE_WORTH", "> UPGRADE_WORTH"),
    "worth_half_b_silent": (C, "new_B <= old_B && saved > 0", "saved > 0"),
    "worth_half_b_must_gain": (C, "new_B <= old_B && saved", "new_B < old_B && saved"),
    "worth_for_nothing": (C, " && saved > 0 && saved", " && saved"),
    "worth_counts_half_a": (C, "saved := old_A + old_B - new_A - new_B", "saved := old_A - new_A"),
    "worth_of_half_b_only": (C, "UPGRADE_WORTH * (old_A + old_B)", "UPGRADE_WORTH * old_B"),
    "refused_law_is_a_rival": (C, "else if price > 1 && next.err_B >= single_err {continue}", "else if price > 1 && (next.err_B >= single_err || single_err > 0) {continue}"),
    "downgrade_ignored": (C, "if p.downgrade[w.f][w.g] {return false}", ""),
    "refused_chain_offered": (C, "case .COMP_CHAIN2:\n\t\tif p.drc2[w.f][w.g].status != .DRC_OK {return false}", "case .COMP_CHAIN2:"),
    "chain_stages_swapped": (C, "eval_stage(laws[g], i64(p.base[f][i])", "eval_stage(laws[f], i64(p.base[g][i])"),
    "switch_sides_swapped": (C, "out[i] = g[i] if above[i] else f[i]", "out[i] = f[i] if above[i] else g[i]"),
    "conservation_unchecked": (C, "if c.drift != 0 {", "if c.drift > 999 {"),
    "domain_unchecked": (C, "if i64(xs0[i]) < dom_x0.lo ||", "if false && i64(xs0[i]) < dom_x0.lo ||"),
    "unsafe_y_accepted": (C, "\tif !safe {", "\tif !safe && n < 0 {"),
    "residual_called_exact": (C, ".OK_EXACT if c.resid_l1 == 0 else .OK_WITH_RESIDUAL", ".OK_EXACT"),
    "chain_skips_a_field": (T, "if i == 5 {continue}", "if i == 5 || i == 3 {continue}"),
    "file_digest_ignored": (F, "if data[body + i] != v {return 0, .DIGEST}", "if data[body + i] != v && i > 99 {return 0, .DIGEST}"),
    "file_chain_ignored": (F, "|| xl.chain_root(root, &r) != r.origin_root", ""),
}
PACKAGE = pathlib.Path(__file__).resolve().parent.parent
FLAGS = ["-o:minimal", "-vet", "-warnings-as-errors"]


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
    tests = compile_([odin, "test", copy / "tests", f"-out:{copy}/tests.exe", *FLAGS])
    said = tests.stdout + tests.stderr
    if tests.returncode and "Finished" not in said: return name, "DOES NOT BUILD " + said[:300]
    if tests.returncode: return name, "tests"
    build = compile_([odin, "build", copy / "cli", f"-out:{copy}/cli.exe", *FLAGS])
    if build.returncode: return name, "DOES NOT BUILD " + (build.stdout + build.stderr)[:300]
    if run([copy / "cli.exe", copy / "run"]).returncode: return name, "gates"
    if run([sys.executable, "-I", "-B", PACKAGE / "oracles/verify_xbar_law.py", copy / "run"]).returncode: return name, "checker"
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
