"""Planted faults: each changes one place in a copy of the package; the tests, the gates or the checker must notice.

Usage: python -I -B mutants.py WORK_DIR ODIN_EXE [NAME ...]
"""
import concurrent.futures, pathlib, shutil, subprocess, sys

E, F, S, C, P, N = "src/law_ecology.odin", "src/folding.odin", "src/suites.odin", "cold/cold.odin", "src/pair_refit.odin", "src/nudge.odin"
FAULTS = {
    "hold_ignored": (E, "h := int(c.hold[i])", "h := i & 1"),
    "fit_sees_held": (E, "for i in points(c, a, false) {\n\t\tif _, on", "for i in points(c, a, true) {\n\t\tif _, on"),
    "gate_open": (E, "return stat || pure_tail", "return j.delta > 0"),
    "no_sign_test": (E, "d * d >= 20 * j.n_act", "d * d >= 0"),
    "gain_share_dropped": (E, "(j.delta << 2) >= j.g_l1", "(j.delta << 2) >= 0"),
    "pure_tail_gone": (E, "return stat || pure_tail", "return stat"),
    "pure_tail_small": (E, "j.n_act >= 10 && j.disagree == 0", "j.n_act >= 4 && j.disagree == 0"),
    "transaction_sign": (E, "c.e[i] -= sigma * g", "c.e[i] -= g"),
    "observe_keeps_y": (E, "\t\t\tc.e[i] -= g\n", "\t\t\t_ = g\n"),
    "scope_ignored": (E, "if _, on := eval_law(s.law, c.obs[i]); on {continue}", "if _, on := eval_law(s.law, c.obs[i]); on && false {continue}"),
    "order_shifted": (E, "if c.obs[c.ord[v][h][mid]].x[v] >= t", "if c.obs[c.ord[v][h][mid]].x[v] > t"),
    "shortcut_too_eager": (E, "return (most << 3) - ", "return (most << 2) - "),
    "shortcut_one_half": (E, "most := i64(0)\n\tfor h in 0 ..< 2 {", "most := i64(0)\n\tfor h in 0 ..< 1 {"),
    "stale_sums": (E, "\tsum_residual(c)\n", ""),
    "no_parity_scopes": (P, "N_SCOPES :: 1 + 2 * 2 * 29 + 15 * 2", "N_SCOPES :: 1 + 2 * 2 * 29"),
    "worst_start_first": (P, "return a.left * b.before < b.left * a.before", "return a.left * b.before > b.left * a.before"),
    "no_keep_one": (P, "for again := true; again && !best.done", "for again := false; again && !best.done"),
    "laws_are_free": (P, "return l1 * i64(LAW_PRICE + n)", "return l1 * LAW_PRICE"),
    "nothing_taken_off": (P, "if without <= cheapest {", "if without < 0 {"),
    "worse_accepted": (P, "if !clearly_lower(price(resid_l1(c), c.n_active), price(best.l1, best.n)) || !all_earn(c)", "if !all_earn(c)"),
    "earning_unchecked": (P, "price(best.l1, best.n)) || !all_earn(c)", "price(best.l1, best.n))"),
    "wrong_residual_hidden": (P, "if verify_conservation(c) != 0 {return false}", ""),
    "refused_loses_laws": (P, "best := start\n", "best := Found{l1 = start.l1, n = start.n}\n"),
    "shelter_lost": (P, "\tdefer c.n_shelter = n_shelter\n", ""),
    "rebuild_keeps_y": (P, "\t\t\tc.e[i] -= g\n", "\t\t\t_ = g\n"),
    "scope_shifted": (P, "lo = i8(q - 14)", "lo = i8(q - 13)"),
    "settled_always": (P, "return !hidden", "return true"),
    "settled_never": (P, "return !hidden", "return false"),
    "no_second_search": (P, "if !second && !quick.done && base + 1 < MAX_LAWS {", "if !second && base > 99 {"),
    "second_search_from_the_wrong_laws": (P, "c.active, c.n_active = first, base + 1", "c.active, c.n_active = first, base"),
    "second_search_hears_of_the_quick_one": (P, "\t\tif !second && !quick.done && base", "\t\tif clearly_lower(price(quick.l1, quick.n), price(best.l1, best.n)) {best^ = quick}\n\t\tif !second && !quick.done && base"),
    "quick_one_forgotten": (P, "if quick.done || clearly_lower(price(quick.l1, quick.n), price(best.l1, best.n)) {best^ = quick}", "if quick.done {best^ = quick}"),
    "hidden_share_whole": (P, "saved * HIDDEN_SHARE >= whole", "saved >= whole"),
    "share_ignored": (P, "saved * HIDDEN_SHARE >= whole && ", ""),
    "luck_ignored": (P, " && saved * saved >= LUCK * squares", ""),
    "luck_bar_too_high": (P, "saved * saved >= LUCK * squares", "saved * saved >= 4 * LUCK * squares"),
    "lines_ignored": (P, "one_sided(c) || line_hides(c, whole)", "one_sided(c)"),
    "context_lines_ignored": (P, "for k in 0 ..< 3 {\n\t\tfor v", "for k in 0 ..< 2 {\n\t\tfor v"),
    "line_values_ignored": (P, " || not_luck(by_value[0], by_value[1], whole)", ""),
    "line_products_ignored": (P, "not_luck(by_product[0], by_product[1], whole) || ", ""),
    "sides_ignored": (P, "one_sided(c) || line_hides(c, whole)", "line_hides(c, whole)"),
    "one_side_only": (P, "return above != below", "return above && !below"),
    "scope_share_whole": (P, "(st.before - st.left) * HIDDEN_SHARE >= whole", "(st.before - st.left) >= whole"),
    "tiny_gain_replaces": (P, "return now + (now >> 9) < was", "return now < was"),
    "never_shortened": (P, "\tchanged |= shorten(c)\n", ""),
    "found_not_shortened": (P, "\tshorten(c)\n\tbest^", "\tbest^"),
    "shorten_blind": (P, "c.n_active), now) && all_earn(c) {", "c.n_active), now) || true {"),
    "shorten_not_restored": (P, "\t\t\tc.active, c.n_active = old, n\n", ""),
    "tiny_nudge_kept": (N, "(before - resid_l1(c)) * i64(c.n) <= before || ", ""),
    "nudge_earning_unchecked": (N, " || !all_earn(c)", ""),
    "nudge_never_two": (N, "moved |= nudge_two(c, j, k)", "moved |= j > 99 && nudge_two(c, j, k)"),
    "nudge_never_one": (N, "if c.n_active == 1 {", "if c.n_active == 99 {"),
    "nudge_no_middle": (N, "middle = c.sx[on >> 1]", "middle = 0"),
    "nudge_out_of_range": (N, "abs32(m) > (16 if", "abs32(m) > (99 if"),
    "nudge_empty_interval": (N, "lo >= hi {continue}", "lo > hi {continue}"),
    "nudge_not_restored": (N, "\t\tc.active = old\n", ""),
    "flag_missing": (P, "FLAG_PAIRS if pairs else 0", "0"),
    "conservation_blind": (E, "bad += int(sum != c.obs[i].y)", "bad += int(sum != sum)"),
    "median_lower": (E, "return v[n >> 1]", "return v[(n - 1) >> 1]"),
    "slope_search_wrong": (E, ">= 0 {hi = mid} else {lo = mid + 1}\n\t}\n\treturn lo", "> 8 {hi = mid} else {lo = mid + 1}\n\t}\n\treturn lo"),
    "no_slope_walk": (E, "for abs(m + step) <= 32 {", "for abs(m + step) <= -1 {"),
    "bias_not_returned": (E, "return m, bc - m * xm", "return m, bc"),
    "bilinear_one_shift": (E, "for s in u32(0) ..< 4 {", "for s in u32(0) ..< 1 {"),
    "walsh_sum_only": (E, "w[i], w[i | step] = a + b, a - b", "w[i], w[i | step] = a + b, a + b"),
    "affine_penalty_gone": (E, "cost += MDL_AFFINE", "cost += 0"),
    "no_wake": (E, "for k in 0 ..< c.n_shelter {consider(c, c.shelter[k], k, &best)}", ""),
    "wake_counted_new": (E, "if b.woke >= 0 {", "if b.woke >= 99 {"),
    "never_shelters": (E, "return !coherence_gate_holdout(held) || held.delta <= (held.dmg << 1)", "return false"),
    "refit_kept_anyway": (E, "if resid_l1(c) < before {", "if resid_l1(c) >= 0 {"),
    "no_refit": (E, "for _ in 0 ..< passes {", "for _ in 0 ..< 0 * passes {"),
    "no_rollback": (E, "copy(c.e[:TABLE], saved[:])", "_ = saved"),
    "rollback_keeps_laws": (E, "c.n_active = 0\n\t\tcopy", "copy"),
    "chain_skips_status": (E.replace("law_ecology", "types"), "if i == 5 {continue}", "if i == 5 || i == 6 {continue}"),
    "parity_flipped": (E, "popcount4(o.ctx & a.mask) & 1 == law_flag(a)", "popcount4(o.ctx & a.mask) & 1 != law_flag(a)"),
    "interval_closed": (E, "on = x >= i32(a.lo) && x < i32(a.hi)", "on = x >= i32(a.lo) && x <= i32(a.hi)"),
    "shift_dropped": (E, "g = (i32(a.m) * o.x[0] * o.x[1]) >> law_flag(a)", "g = (i32(a.m) * o.x[0] * o.x[1])"),
    "fold_no_count": (F, "scale := i64(h.w[n]) * count", "scale := i64(h.w[n]) + 0 * count"),
    "gate_on_any_sign": (F, "if d > 0 {s += i64(h.w[n]) * d}", "s += i64(h.w[n]) * d"),
    "overflow_unchecked": (F, "if abs(fold[d]) > SAFE_FOLD_VEC_CEIL {return {}, .REFUSED_OVERFLOW}", ""),
    "input_unchecked": (F, "if abs(i64(h.q[n][d])) > SAFE_FOLD_VEC_CEIL {return {}, .REFUSED_OVERFLOW}", ""),
    "prop1_wrong_weight": (F, "rhs += M * c * c", "rhs += c * c"),
    "ties_to_higher": (F, "score[i] <= score[best[k - 1]]", "score[i] < score[best[k - 1]]"),
    "tau_strict": (F, "if score[i] >= tau {", "if score[i] > tau {"),
    "tau_from_best": (F, "kept = best_seed", "kept = best_seed\n\ttau += 1000"),
    "causal_sees_all": (F, "if !causal {", "if !causal || causal {"),
    "local_also_global": (F, "if schedule >> u8(r) & 1 == 1 {acc", "if true {acc"),
    "seeds_screened": (F, "out, _, _ := top_k(&score, rest_set(), SCREEN)\n\treturn out\n}\n\n// Global", "out, _, _ := top_k(&score, seed_set(), SCREEN)\n\treturn out\n}\n\n// Global"),
    "digest_unchecked": (C, "if data[body + i] != v {return 0, .DIGEST}", "_ = v"),
    "chain_unchecked": (C, "al.chain_root(root, &r) != r.origin_root || ", ""),
    "epoch_unchecked": (C, " || r.state_epoch != u64(i + 1)", ""),
    "head_unchecked": (C, "if root != get(data[8:], 8) {return 0, .CHAIN}", ""),
}


def attempt(root, work, odin, name):
    d = work / name
    if d.exists():
        shutil.rmtree(d)
    for part in ("src", "cold", "cli", "tests"):
        shutil.copytree(root / part, d / part)
    if name != "clean_control":
        rel, old, new = FAULTS[name]
        text = (d / rel).read_text(encoding="utf-8")
        if text.count(old) != 1:
            return name, f"BROKEN: the place occurs {text.count(old)} times"
        (d / rel).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    flags = ["-o:speed", "-microarch:native"]
    try:
        t = subprocess.run([odin, "test", "tests", *flags, "-define:ODIN_TEST_THREADS=2", "-out:t.exe"], cwd=d, capture_output=True, text=True, timeout=300)
        if "Finished" not in t.stdout + t.stderr:
            return name, "BROKEN: does not compile"
        if t.returncode != 0:
            return name, "CAUGHT by tests"
        b = subprocess.run([odin, "build", "cli", *flags, "-out:a.exe"], cwd=d, capture_output=True, text=True, timeout=300)
        if b.returncode != 0:
            return name, "BROKEN: the program does not compile"
        g = subprocess.run([str(d / "a.exe"), str(d / "out")], capture_output=True, text=True, timeout=300)
        if g.returncode != 0:
            return name, "CAUGHT by gates"
        o = subprocess.run([sys.executable, "-I", "-B", str(root / "oracles" / "verify_act_law.py"), str(d / "out")], capture_output=True, text=True, timeout=300)
        if o.returncode != 0:
            return name, "CAUGHT by checker"
    except subprocess.TimeoutExpired:
        return name, "CAUGHT by time limit"
    return name, "MISSED"


def main():
    work, odin, names = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3:] or list(FAULTS)
    root = pathlib.Path(__file__).resolve().parents[1]
    work.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        results = list(pool.map(lambda n: attempt(root, work, odin, n), ["clean_control", *names]))
    control = results[0][1] == "MISSED"
    for name, verdict in results[1:]:
        print(f"{name}: {verdict}")
    caught = sum(v.startswith("CAUGHT") for _, v in results[1:])
    print(f"CLEAN_CONTROL={'PASS' if control else results[0][1]} FAULTS_CAUGHT={caught}/{len(names)}")
    return 0 if control and caught == len(names) else 1


if __name__ == "__main__":
    sys.exit(main())
