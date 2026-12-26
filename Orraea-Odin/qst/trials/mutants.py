"""Breaks one line at a time in a private copy, rebuilds, and checks that the gates, the unit tests, the tamper sweep or
the independent checker notice. A fault that does not compile does not count as noticed.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]).resolve(), sys.argv[2]
T, Q, B, C, L, U, W, M, D, P, H, R = "src/types.odin src/qst_core.odin src/born_project.odin src/cryostasis.odin src/lst_baseline.odin src/tournaments.odin src/wide.odin src/mt19937.odin cold/cold.odin v2/parity.odin v2/one_hot.odin v2/ring.odin".split()
FAULTS = [
    ("root_skips_norm", T, "	h = chain_mix(h, r.norm_sq_u64)\n", ""),
    ("root_skips_ticks", T, " | u64(r.epoch_ticks_u8) << 48", ""),
    ("root_skips_flags", T, " | u64(transmute(u16)r.flags_u16) << 16", ""),
    ("epoch_stands_still", T, "chain.epoch += 1", "chain.epoch += 0"),
    ("turn_three_as_one", Q, "neg_im := -i64(turns >> 1)", "neg_im := -i64((turns ~ (turns >> 1)) & 1)"),
    ("transform_stage_one_sign", Q, "SIGN_1 :: Quad{0, -1, 0, -1}", "SIGN_1 :: Quad{0, -1, 0, 0}"),
    ("transform_stage_two_sign", Q, "SIGN_2 :: Quad{0, 0, -1, -1}", "SIGN_2 :: Quad{0, 0, 0, -1}"),
    ("shrink_one_bit_only", Q, "u32(bits.count_trailing_zeros(u64(fold)))", "min(1, u32(bits.count_trailing_zeros(u64(fold))))"),
    ("shrink_ignores_imaginary", Q, "fold |= re[i] | im[i]", "fold |= re[i]"),
    ("diffusion_flips_all", Q, "for i in 1 ..< N {", "for i in 0 ..< N {"),
    ("mean_diffusion_weight", Q, "(si << 1) - (im[i] << 4)", "(si << 1) - (im[i] << 3)"),
    ("tables_swapped", Q, "permute_zi(&nr, &ni, &FEISTEL16_FWD)", "permute_zi(&nr, &ni, &FEISTEL16_INV)"),
    ("table_entry", Q, "12, 7, 11, 9, 15, 1, 3, 4, 6, 13, 8, 10}", "12, 7, 11, 9, 15, 1, 3, 4, 6, 13, 10, 8}"),
    ("undo_keeps_turning", Q, "mask_bits, -quarter_turns)", "mask_bits, quarter_turns)"),
    ("growth_guard_loose", Q, "top > SAFE_AMP_CEIL >> 4:", "top > SAFE_AMP_CEIL >> 3:"),
    ("last_peak_wins", Q, "if m > peak {", "if m >= peak {"),
    ("born_draw_inclusive", B, "if target < u128(sum) << 64", "if target <= u128(sum) << 64 + u128(total)"),
    ("born_64_bit_product", B, "u128(rand_u64) * u128(total)", "u128(rand_u64 * total)"),
    ("born_keeps_the_rest", B, "if i >> shift != uint(sym) { re[i], im[i] = 0, 0 }", "if i >> shift != uint(sym) { im[i] = 0 }"),
    ("born_not_shrunk", B, "	gcd2_shrink_zi(re, im)\n	return sym", "	return sym"),
    ("born_no_ceiling", B, "> SAFE_AMP_CEIL { return", "> SAFE_AMP_CEIL << 1 { return"),
    ("frozen_never_forgives", C, "if s.suspicion_u4 > 0 { s.suspicion_u4 -= 1 }", ""),
    ("suspicion_wraps", C, "} else if s.suspicion_u4 < 15 {", "} else if s.suspicion_u4 < 255 {"),
    ("thaw_one_late", C, "s.suspicion_u4 >= cfg.thaw_suspicion", "s.suspicion_u4 > cfg.thaw_suspicion"),
    ("thaw_keeps_amplitudes", C, "		s^ = state_uniform()\n", "		s.frozen, s.suspicion_u4, s.prev_best = false, 0, -1\n"),
    ("dominance_two_thirds", C, "peak << 2 >= total * 3)", "peak * 3 >= total * 2)"),
    ("parity_dominance", C, "best, peak << 2 >= total)", "best, peak << 1 >= total)"),
    ("other_winner_counts", C, "if !dominant || (s.win_streak != 0 && i8(best) != s.prev_best) {", "if !dominant {"),
    ("streak_one_late", C, "if s.win_streak < cfg.freeze_streak { return }", "if s.win_streak <= cfg.freeze_streak { return }"),
    ("no_fresh_start", C, "		prepare_uniform(s)\n		s.epoch_ticks = 0\n		r.status", "		r.status"),
    ("fresh_start_late", C, "s.epoch_ticks >= cfg.max_epoch_ticks", "s.epoch_ticks > cfg.max_epoch_ticks"),
    ("frozen_tolerance", C, "abs(dot) >= 10", "abs(dot) >= 8"),
    ("frozen_sign_matters", C, "abs(dot) >= 10", "dot >= 10"),
    ("parity_basis", C, "0xAAAA, 0xCCCC, 0xF0F0, 0xFF00", "0xAAAA, 0xCCCC, 0xF0F0, 0xFF10"),
    ("grover_guard_loose", C, "GROVER_AMP_CEIL :: SAFE_AMP_CEIL >> 5", "GROVER_AMP_CEIL :: SAFE_AMP_CEIL >> 4"),
    ("reservoir_fades_faster", L, "p -= p >> 2", "p -= p >> 1"),
    ("reservoir_dominance", L, "peak << 2 >= total * 3", "peak << 2 >= total * 2"),
    ("neighbour_regimes_alike", U, "if c != t[i - 1] {", "if c != t[0] {"),
    ("wrong_kick_can_be_right", U, "(target + 1 + u8(mt_below(m, 15))) & 15", "(target + u8(mt_below(m, 15))) & 15"),
    ("wide_borrow_lost", W, "carry := u64(1)", "carry := u64(0)"),
    ("twister_tempering", M, "0x9D2C_5680", "0x9D2C_5600"),
    ("snapshot_digest_unchecked", D, "if string(sum[:]) != string(image[len(image) - DIGEST:]) { return {}, 0, .DIGEST }", ""),
    ("snapshot_receipts_unchecked", D, "if string(mem.ptr_to_bytes(&again)) != string(kept) { return {}, 0, .RECEIPT }", "_ = again"),
    ("snapshot_state_unchecked", D, "if string(state[:]) != string(image[HEAD:][:STATE]) { return {}, 0, .STATE }", ""),
    ("snapshot_head_unchecked", D, "if string(head[:]) != string(image[:HEAD]) { return {}, 0, .HEADER }", ""),
    ("snapshot_settings_unbound", D, " | u64(cfg.freeze_streak) << 8 | u64(cfg.thaw_suspicion) << 16", ""),
    ("skip_rule_too_eager", P, "i32(s.top) <= i32(K) - 4 * d", "i32(s.top) <= i32(K) - 3 * d"),
    ("skip_keeps_evidence", P, "			s.evidence = 0\n			s.top = 0\n", "			s.top = 0\n"),
    ("skip_ignores_evidence", P, "i32(s.top) <= i32(K) - 4 * d", "0 <= i32(K) - 4 * d"),
    ("evidence_goes_negative", P, "simd.max(Row(0), e + simd.abs(rows[i]) - Row(own))", "e + simd.abs(rows[i]) - Row(own)"),
    ("global_sign_counts", P, "d = min(d, i32(K) - d)", ""),
    ("wide_code_words", P, "(key >> 6) & u16(w)", "(key >> 7) & u16(w)"),
    ("switch_one_late", P, "if top >= need {", "if top > need {"),
    ("suspects_never_cleared", H, "s.suspects &= mask", "s.suspects &= 0xFFFF"),
    ("one_strike", H, "case s.suspects & mask != 0:", "case (s.suspects | mask) & mask != 0:"),
    ("candidates_forget_last", H, "candidates = mask & s.last if s.started && mask & s.last != 0 else mask", "candidates = mask"),
    ("ring_uncentred", R, "		x = center(x)\n		x = simd.shuffle", "		x = simd.shuffle"),
    ("ring_scale", R, "simd.shr(x, Shift(2)) | (simd.shl(x, Shift(59)) & Quad(P))", "simd.shr(x, Shift(1)) | (simd.shl(x, Shift(60)) & Quad(P))"),
    ("ring_undo_turns", R, "kick(r, mask, -quarter_turns)", "kick(r, mask, quarter_turns)"),
    ("ring_quarter_turn", R, "r.re[i], r.im[i] = b, sub(0, a)", "r.re[i], r.im[i] = b, a"),
]


def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=90).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def attempt(fault):
    name, path, old, new = fault
    home = WORK / name
    shutil.rmtree(home, ignore_errors=True)
    for part in ("src", "v2", "cold", "cli", "tests"):
        shutil.copytree(PKG / part, home / part)
    if path:
        text = (home / path).read_text(encoding="utf8")
        if text.count(old) != 1:
            return name, f"the line to break was found {text.count(old)} times", False
        (home / path).write_text(text.replace(old, new), encoding="utf8", newline="\n")
    exe, out, tests = str(home / "qst.exe"), str(home / "out"), str(home / "tests.exe")
    if run(ODIN, "build", str(home / "cli"), "-o:speed", "-out:" + exe) != 0:
        return name, "does not compile", False
    if run(exe, out) != 0:
        return name, "gates", True
    if run(exe, out, "--tamper-sweep") != 0:
        return name, "tamper sweep", True
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", "-out:" + tests) != 0:
        return name, "tests do not compile", False
    if run(tests) != 0:
        return name, "unit tests", True
    return (name, "independent checker", True) if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_qst.py"), out, "quick") != 0 else (name, "nothing", False)


with concurrent.futures.ThreadPoolExecutor(10) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
