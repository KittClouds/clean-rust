"""Breaks one line at a time in a private copy, rebuilds, and checks that the gates, the independent checker, the unit
tests or the storage sweep notice. A fault that does not compile does not count as noticed.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
T, B, P, N, F, C, V, H, X, S, A, R, D, M = (f"src/wv_{n}.odin" if n != "cold" and n != "frame" else "cold/wv_cold_h.odin" if n == "cold" else "cold/mnemosyne_frame.odin"
    for n in "types basis pinch normlock fwht chromatic codeveil holo parallax prism aegis rent cold frame".split())
FAULTS = [
    ("bits_ignores_negatives", T, "fold |= u64((x ~ s) - s)", "fold |= u64(x &~ s)"),
    ("receipt_skips_a_word", T, "if i != 2 {", "if i != 2 && i != 5 {"),
    ("contract_digest_skips_domain", T, "u64(c.domain) << 8", "u64(c.domain) << 64"),
    ("empty_block_accepted", B, "<= p.start[i] {", "< p.start[i] {"),
    ("odd_label_parity", B, "u16(1 - parity(u32(i)))", "u16(parity(u32(i)))"),
    ("ebch16_cube_is_a_square", B, "c = times_alpha(times_alpha(times_alpha(c)))", "c = times_alpha(times_alpha(c))"),
    ("ebch64_table_bit", B, "0x6992834c941a64a0", "0x6992834c941a64a1"),
    ("repeated_label_unnoticed", B, "{ s.injective = false }", "{ s.injective = true }"),
    ("sign_step_one_plane", B, "for rest := z ~ (z - 1); rest != 0;", "for rest := z & -z; rest != 0;"),
    ("negation_off_by_one", B, "for &o, j in out[a:b] { o = (from[j] ~ s) - s }", "for &o, j in out[a:b] { o = from[j] ~ s }"),
    ("output_sign_missing", P, "out_neg := st.neg if !st.bare else {}", "out_neg := wv_zero if !st.bare else st.neg"),
    ("remainder_dropped", P, "low >> drop & 1 == 0 { drop += 1 }", "low >> drop & 1 != 2 { drop += 1 }"),
    ("epoch_after_call_unchecked", P, "if .STATELESS in op.contract.caps && op.epoch(op.ctx) != epoch { return", "if .STATELESS not_in op.contract.caps && op.epoch(op.ctx) != epoch { return"),
    ("reprobe_ignored", P, "digest_i64(0, st.y) != st.first", "digest_i64(0, st.x) == st.first"),
    ("answer_range_unchecked", P, "if bits_of_all(y) > uint(op.contract.out_bits)", "if bits_of_all(y) > 64 + uint(op.contract.out_bits)"),
    ("sum_range_unchecked", P, "uint(op.contract.out_bits) + st_m > MAX_BITS", None),
    ("shared_labels_called_exact", P, "		return .CERTIFIED_CONDITIONAL\n	}\n	return .CERTIFIED_EXACT", "		return .CERTIFIED_EXACT\n	}\n	return .CERTIFIED_EXACT"),
    ("unfinished_called_done", P, ".UNRESOLVED_AUDIT if st.next < st.stop else", ".UNRESOLVED_AUDIT if st.next > st.stop else"),
    ("layernorm_certified", P, "return .PARTIAL_SHIELD if left", "return .CERTIFIED_EXACT if left"),
    ("isolation_on_one_sign_inputs", P, ".LINEAR not_in c.caps || c.domain == .BIPOLAR { return 0", ".LINEAR not_in c.caps { return 0"),
    ("short_energy_too_wide", P, "bits_of_all(y) <= 26", "bits_of_all(y) <= 40"),
    ("long_division_remainder", P, "if rest != 0 || quotient", "if quotient"),
    ("paired_sign_not_halved", N, "out[r] = twice >> 1", "out[r] = twice"),
    ("gain_audit_blind", N, "|| op.gain(op.ctx, sx) != want {", "{"),
    ("butterfly_sign", F, "= p + r, q + s, p - r, q - s", "= p + r, q + s, p - r, q + s"),
    ("odd_stage_skipped", F, "if m & 1 == 1 {", "if m & 1 == 2 {"),
    ("filter_forgets_denominator", F, "left = normalize(out, v.shift + weight_shift)", "left = normalize(out, v.shift)"),
    ("one_way_edges", C, "		set_put(&g.adj[j], i)\n", ""),
    ("recolor_keeps_clash", C, "if count != 1 { continue }", "if count > 2 || blocker < 0 { continue }"),
    ("exact_search_misses_clash", C, "if color[e] == q && set_has(g.adj[i], order[e])", "if color[e] == q && e > 0 && set_has(g.adj[i], order[e])"),
    ("exact_search_too_narrow", C, "min(limit, high[depth] + 1)", "min(limit, high[depth])"),
    ("clash_becomes_schedule", C, "if coloring_clashes(g, c.color[:g.n]) != 0 {", "if coloring_clashes(g, c.color[:g.n]) < 0 {"),
    ("even_factors_counted", V, "if t.times[i] & 1 == 1 {", "if t.times[i] != 0 {"),
    ("output_character_ignored", V, "if mode == .OUTPUT_CONJUGATED && t.out >= 0", "if mode == .SCALAR && t.out >= 0"),
    ("last_block_not_ordered", V, "if int(j) > (pick[depth - 1]", "if int(j) >= (pick[depth - 1]"),
    ("weak_shield_offered", V, "case radius <= 3:", "case radius <= 4:"),
    ("holo_empty_rows_unchecked", H, "{ if x != 0 { return v, .REFUSED_CORRUPTION } }", "{ if x != x { return v, .REFUSED_CORRUPTION } }"),
    ("holo_exact_without_custody", H, "return .CERTIFIED_EXACT if custody else .CERTIFIED_CONDITIONAL", "return .CERTIFIED_EXACT if custody else .CERTIFIED_EXACT"),
    ("holo_repeats_admitted", H, "if !s.injective { return .UNRESOLVED_ALIAS }", ""),
    ("audit_misses_last_bit", X, "for b in 0 ..< bits_needed {\n		plane", "for b in 0 ..< bits_needed - 1 {\n		plane"),
    ("silent_blocks_called_tested", X, "a.excited += u32(set_has(live, j))", "a.excited += 1"),
    ("ambiguity_ignored", X, "if difference != 0 && v != value { single = false }", ""),
    ("audit_correction_doubled", X, "			v >>= 1\n", ""),
    ("relabel_reuses_label", X, "out.label[block] = u16(fresh)", "out.label[block] = u16(fresh - 1)"),
    ("select_sign", S, "s := -i64(parity(u32(delta) & z))", "s := -i64(parity(u32(delta) & (z >> 1)))"),
    ("support_forgets_zero", S, "	seen[0] = 1\n", ""),
    ("parseval_scale", A, "total == response_energy << v.shift", "total == response_energy << v.first_log << v.first_log"),
    ("frame_epoch_unchecked", A, "if f.op_epoch != identity.op_epoch || ", "if "),
    ("frame_conflict_accepted", A, "if row[j] != v { return .REFUSED_CORRUPTION }", "if row[j] != v { break }"),
    ("lost_row_sign", A, "target[j] = -sum * walsh_sign", "target[j] = sum * walsh_sign"),
    ("repair_guesses", A, "if row >= 0 { return -1, .UNRESOLVED_ALIAS }", "if row >= 0 { break }"),
    ("dearest_route_chosen", R, "c.cost < best.cost {", "c.cost >= best.cost || best.route == .REFUSE {"),
    ("budget_ignored", R, "if c.calls > q.max_calls { return c, .REFUSED_BUDGET }", ""),
    ("spent_calls_forgotten", R, "q.max_calls -= min(q.max_calls, u64(calls))", ""),
    ("audit_verdict_dropped", R, "				status = audited\n", ""),
    ("refusal_leaves_numbers", R, "	for &v in w.out { v = 0 }\n", ""),
    ("cold_digest_ignored", D, "if string(digest[:]) != string(image[HEAD - 32:HEAD]) { return .DIGEST }", "_ = digest"),
    ("cold_labels_unchecked", D, "|| draft.sched.digest != draft.slot.sched_digest", ""),
    ("cold_contract_unchecked", D, "wv.contract_digest(draft.contract) != draft.slot.contract_digest ||", ""),
    ("cold_signs_not_resumed", D, "	wv.stream_rejoin(st)\n", ""),
    ("cold_epoch_unchecked", D, "if now.op_epoch != s.slot.op_epoch || ", "if "),
    ("cold_padding_unchecked", M, "if !built || !same_file(", "if !built && !same_file("),
]
FAULTS = [(n, f, o, w) for n, f, o, w in FAULTS if w is not None]
FAULTS += [("sum_range_unchecked", P, "case uint(op.contract.out_bits) + s.m > MAX_BITS:", "case uint(op.contract.out_bits) > MAX_BITS:")]
FAULTS = [(n, f, o, "out_neg: Block_Set = {} if !st.bare else st.neg" if n == "output_sign_missing" else w) for n, f, o, w in FAULTS]
KITSUNE = str(PKG.parent / "kitsune-fst/src")
FLAGS = [f"-collection:kitsune={KITSUNE}", "-o:speed"]


def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=90).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def attempt(fault):
    name, path, old, new = fault
    home = WORK / "Orraea-Odin" / name
    shutil.rmtree(home, ignore_errors=True)
    for part in ("src", "cold", "cli", "gates", "tests", "fixtures"):
        shutil.copytree(PKG / part, home / part)
    frame = home / "cold/mnemosyne_frame.odin" # the copy sits elsewhere, so its one outside import needs the full way
    frame.write_text(frame.read_text(encoding="utf8").replace("../../mnemosyne-bc01/src", "mnemosyne:src"), encoding="utf8", newline="\n")
    if path:
        text = (home / path).read_text(encoding="utf8")
        if text.count(old) != 1:
            return name, f"the line to break was found {text.count(old)} times", False
        (home / path).write_text(text.replace(old, new), encoding="utf8", newline="\n")
    exe, flags = str(home / "wv.exe"), FLAGS + [f"-collection:mnemosyne={PKG.parent / 'mnemosyne-bc01'}"]
    if run(ODIN, "build", str(home / "cli"), *flags, "-out:" + exe) != 0:
        return name, "does not compile", False
    if run(exe, "gates", str(home / "out")) != 0:
        return name, "gates", True
    if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_wv.py"), str(home / "out"), str(PKG.parent / "paladin/src/bch64.odin")) != 0:
        return name, "independent checker", True
    if run(exe, "sweep", str(home / "sweep")) != 0:
        return name, "storage sweep", True
    tests = str(home / "tests.exe")
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", *flags, "-out:" + tests) != 0:
        return name, "tests do not compile", False
    return (name, "unit tests", True) if run(tests) != 0 else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(10) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
