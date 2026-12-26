package mahoraga_wheel

// ============================================================================
// MAHORAGA-WHEEL-A001 (Tile #107) · Native Bare-Metal Mahoraga Wheel Organ
//
// Wires 5 ACTUAL LIVE FROZEN ODIN DONORS (read-only, zero duplication):
//   1. copywheel-a002 (cw2): live CW-13 sparse F_257 polynomial acquisition
//   2. nemesis        (nm) : live 8-bit saturating Program synthesis & apply_one
//   3. walshveil      (wv) : live integer fwht_column spectral noise/structure gate
//   4. jester_echo_v2 (je2): live zero-div i128 je2_worth_echo ambush insurance
//   5. cbwa-v2        (cbwa): live CBWA_ABI_V2_5 SHA-256 Revision_Capable_Crystal
//
// Implements all 4 proven theoretical laws from heph-mahoraga-a003:
//   L1: Two-Speed Lazy Walshveil (fast recall vs slow FWHT-gated synthesis)
//   L2: Prequential Proposer Airlock (2 out-of-sample wins before promotion)
//   L3: Event-Triggered Variable-Lag Shadow Forking {0, 1, 2, 4}
//   L4: Obstruction-Driven Quotient Refinement {ctx3, x>=8, t&1} + reversible fusion
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

import "core:crypto/sha2"
import cw2  "../../pantheon/attempts/copywheel-a002/src"
import nm   "../../nemesis/src"
import wv   "../../walshveil/src"
import je2  "../../jester_echo_v2/src"
import cbwa "../../cbwa-v2/src"

MW_MAX_POLY_BANK :: 4
MW_HIST_LEN      :: 8

Mw_Mode :: enum u8 {
	POLY_CW13   = 0,
	NEMESIS_PRG = 1,
}

Mw_Crystal_Receipt :: struct {
	abi_version      : u32,
	envelope_digest  : [32]u8,
	seal_verdict     : cbwa.Handoff_Verdict,
	verify_ok        : cbwa.Handoff_Verdict,
	verify_tamper    : cbwa.Handoff_Verdict,
	verify_broken    : cbwa.Handoff_Verdict,
	poly_bytes       : int,
	restore_exact    : bool,
	verified         : bool,
}

Mahoraga_Wheel :: struct {
	// Live Copywheel F_257 polynomial portfolio (CW-15 semantics)
	poly_bank      : [MW_MAX_POLY_BANK]cw2.Cw2_Poly_Model,
	poly_len       : int,
	active_poly    : int,

	// Live Nemesis Program (synthesized when out-of-family)
	nem_prog       : nm.Program,
	nem_code       : u64,
	nem_active     : bool,

	// Law 2: Prequential Proposer Airlock (1-slot provisional shadow register)
	prov_active    : bool,
	prov_prog      : nm.Program,
	prov_code      : u64,
	prov_wins      : u32,
	prov_losses    : u32,
	airlock_promos : u32,
	airlock_rejects: u32,

	// Law 1: Two-Speed Lazy Walshveil + Blind Jester Echo
	err_bits_16    : u32,
	walsh_struct   : bool,
	walsh_calls    : u32,
	calm_streak    : u32,
	err_burst      : u32,
	pending_err    : u32,

	// Law 3: Event-Triggered Variable-Lag Shadow Forking {0, 1, 2, 4}
	hx             : [MW_HIST_LEN]i8,
	hxp            : [MW_HIST_LEN]i8,
	hy             : [MW_HIST_LEN]i8,
	active_lag     : u32,
	fork_events    : u32,

	// Law 4: Obstruction-Driven Quotient Refinement {0=ctx3, 1=x>=0, 2=t&1}
	split_active   : bool,
	part_mode      : u32,
	branch_prog    : [3]nm.Program,
	branch_err     : [3]u32,
	branch_burst   : [3]u32,
	agree_calm     : u32,
	splits         : u32,
	fusions        : u32,

	// Complete billed op counter
	tick           : u32,
	work_ops       : u64,
}

mw_init :: proc "contextless" (w: ^Mahoraga_Wheel) {
	w^ = {}
	w.walsh_struct = true
	// Default 1-step identity Nemesis program: r = x (ADD x, 0)
	w.nem_prog = nm.Program{n = 1, steps = {0 = nm.Step{op = .ADD, a = nm.X, b = 2}}}
	w.nem_code = nm.encode(w.nem_prog)
	w.branch_prog = {w.nem_prog, w.nem_prog, w.nem_prog}
}

// Live Walshveil FWHT spectral check (Law 1 Slow-Lane Gate) using frozen `wv.fwht_column`!
mw_walshveil_check :: proc "contextless" (w: ^Mahoraga_Wheel) -> bool {
	buf: [16]i64
	for i := u32(0); i < 16; i += 1 {
		buf[i] = 1 if ((w.err_bits_16 >> i) & 1) != 0 else -1
	}
	wv.fwht_column(buf[:])
	w.walsh_calls += 1
	w.work_ops += 64
	max_ac := i64(0)
	for k := 1; k < 16; k += 1 {
		v := buf[k]
		if v < 0 { v = -v }
		if v > max_ac { max_ac = v }
	}
	return (max_ac >= 8) || (buf[0] >= 8)
}

// Execute a live `nm.Program` on (r_in, x_in) using frozen `nm.apply_one` (100% billed)!
mw_exec_nemesis :: proc "contextless" (w: ^Mahoraga_Wheel, p: nm.Program, r_in: i8, x_in: i8) -> i8 {
	vals: [nm.LEAVES + nm.MAX_STEPS]i8
	vals[nm.R] = r_in
	vals[nm.X] = x_in
	consts := [8]i8{0, 1, 2, 4, 8, 16, 32, 64}
	for i in 0 ..< 8 { vals[2 + i] = consts[i] }
	out := r_in
	for i in 0 ..< p.n {
		s := p.steps[i]
		w.work_ops += 1
		out = nm.apply_one(s.op, vals[s.a], vals[s.b])
		vals[nm.LEAVES + i] = out
	}
	return out
}

// Acquire an exact sparse F_257 polynomial law via LIVE frozen `cw2.cw2_acquire_cw13` into portfolio!
mw_acquire_poly :: proc(
	w        : ^Mahoraga_Wheel,
	teacher  : ^cw2.Cw2_Teacher,
	n_dim    : int,
	max_deg  : int,
	seed     : u64,
	bill     : ^cw2.Cw2_Bill,
) -> (slot: int, ok: bool) {
	m := cw2.cw2_acquire_cw13(teacher, n_dim, cw2.P_257, cw2.G_257, max_deg, 16, 4096, 8, 3, seed, bill)
	w.work_ops += bill.arith_ops + bill.teacher_calls
	if m.verdict != .Exact_Recovered {
		return -1, false
	}
	if w.poly_len < MW_MAX_POLY_BANK {
		slot = w.poly_len
		w.poly_bank[slot] = m
		w.poly_len += 1
	} else {
		slot = MW_MAX_POLY_BANK - 1
		w.poly_bank[slot] = m
	}
	w.active_poly = slot
	w.nem_active = false
	return slot, true
}

// Teacher-free portfolio recall over live `cw2.cw2_model_eval` (0 teacher calls on revisit!).
mw_recall_poly :: proc "contextless" (w: ^Mahoraga_Wheel, x: []u64, y_obs: u64) -> (slot: int, ok: bool) {
	for i in 0 ..< w.poly_len {
		w.work_ops += 1
		if cw2.cw2_model_eval(&w.poly_bank[i], x) == y_obs {
			w.active_poly = i
			w.nem_active = false
			return i, true
		}
	}
	return -1, false
}

// Synthesize a live 2-step `nm.Program` matching recent aligned history window (Law 1 + Law 2 + Law 3)!
mw_synthesize_nemesis :: proc "contextless" (w: ^Mahoraga_Wheel, lag: u32) -> (prog: nm.Program, hits: u32, found: bool) {
	ops1 := [4]nm.Op{.ADD, .SUB, .XOR, .MAX}
	args1 := [4]u8{nm.R, 3, 4, 5} // r, 1, 2, 4
	ops2 := [4]nm.Op{.ADD, .XOR, .SAR1, .MIN}
	args2 := [4]u8{3, 4, 0, 6}    // 1, 2, 0 (for SAR1), 8

	best_hits := u32(0)
	t := w.tick
	for o1 in ops1 {
		for a1 in args1 {
			for o2, oi2 in ops2 {
				b2 := u8(0) if o2 >= .SAR1 else args2[oi2]
				cand := nm.Program{
					n = 2,
					steps = {
						0 = nm.Step{op = o1, a = nm.X, b = a1},
						1 = nm.Step{op = o2, a = nm.LEAVES, b = b2},
					},
				}
				h := u32(0)
				for k := u32(0); k < 4; k += 1 {
					if t >= k + lag {
						tkx := (t - k - lag) & 7
						tky := (t - k) & 7
						if mw_exec_nemesis(w, cand, w.hxp[tkx], w.hx[tkx]) == w.hy[tky] {
							h += 1
						}
					}
				}
				if h > best_hits {
					best_hits = h
					prog = cand
					found = true
				}
				if best_hits == 4 {
					return prog, 4, true
				}
			}
		}
	}
	return prog, best_hits, found
}

// Live step for stateful/fast-changing integer streams (all 4 laws active, live donors!).
mw_step_stream :: proc "contextless" (
	w    : ^Mahoraga_Wheel,
	x_in : i8,
	xp_in: i8,
	ctx3 : u32,
	y_obs: i8,
) -> (y_hat: i8, matched: bool) {
	t := w.tick
	slot := t & 7

	// 1. Predict BEFORE seeing y_obs
	pidx := ctx3
	if w.part_mode == 1 { pidx = 1 if x_in >= 0 else 0 }
	else if w.part_mode == 2 { pidx = t & 1 }
	pred_prog := w.branch_prog[pidx] if w.split_active else w.nem_prog
	y_hat = mw_exec_nemesis(w, pred_prog, xp_in, x_in)

	w.hx[slot] = x_in
	w.hxp[slot] = xp_in
	w.hy[slot] = y_obs

	// 2. Law 3: Event-Triggered Variable-Lag Shadow Forking {0, 1, 2, 4}
	if w.err_burst >= 2 && t >= 4 {
		w.fork_events += 1
		lags := [4]u32{0, 1, 2, 4}
		best_l := w.active_lag
		best_s := u32(0)
		for lg in lags {
			sc := u32(0)
			for k := u32(0); k < 4; k += 1 {
				if t >= k + lg {
					tkx := (t - k - lg) & 7
					tky := (t - k) & 7
					if mw_exec_nemesis(w, pred_prog, w.hxp[tkx], w.hx[tkx]) == w.hy[tky] {
						sc += 1
					}
				}
			}
			if sc > best_s { best_s = sc; best_l = lg }
		}
		if best_s >= 3 { w.active_lag = best_l }
	}

	eff_lag := w.active_lag if t >= w.active_lag else u32(0)
	ex := w.hx[(t - eff_lag) & 7]
	exp := w.hxp[(t - eff_lag) & 7]
	matched = (mw_exec_nemesis(w, pred_prog, exp, ex) == y_obs)
	w.err_bits_16 = ((w.err_bits_16 << 1) | u32(0 if matched else 1)) & 0xFFFF

	// 3. Law 2: Prequential Proposer Airlock out-of-sample check
	if w.prov_active {
		pok := (mw_exec_nemesis(w, w.prov_prog, exp, ex) == y_obs)
		if pok && !matched {
			w.prov_wins += 1
			if w.prov_wins >= 2 {
				if w.split_active {
					w.branch_prog[pidx] = w.prov_prog
				} else {
					w.nem_prog = w.prov_prog
					w.nem_code = w.prov_code
					w.nem_active = true
				}
				w.prov_active = false
				w.prov_wins = 0; w.prov_losses = 0
				w.airlock_promos += 1
				matched = true
				w.err_burst = 0
			}
		} else if !pok {
			w.prov_losses += 1
			if w.prov_losses >= 2 {
				w.prov_active = false
				w.prov_wins = 0; w.prov_losses = 0
				w.airlock_rejects += 1
			}
		}
	}

	// 4. Law 1 (Two-Speed Lazy Walshveil + Live Jester Break-Even Echo) + Law 4 (Quotient)
	if matched {
		w.calm_streak += 1
		w.err_burst = 0
		w.branch_burst[pidx] = 0
		if w.pending_err > 0 { w.pending_err -= 1 }
		if w.split_active {
			c0 := nm.encode(w.branch_prog[0])
			c1 := nm.encode(w.branch_prog[1])
			c2 := nm.encode(w.branch_prog[2])
			all_eq := (c0 == c1) && (w.part_mode != 0 || c1 == c2)
			if all_eq {
				w.agree_calm += 1
				if w.agree_calm >= 4 {
					w.split_active = false
					w.nem_prog = w.branch_prog[0]
					w.nem_code = c0
					w.branch_err = {0, 0, 0}
					w.agree_calm = 0
					w.fusions += 1
				}
			} else {
				w.agree_calm = 0
			}
		}
	} else {
		w.err_burst += 1
		w.branch_burst[pidx] += 1
		w.agree_calm = 0
		// Live Jester Echo V2 break-even insurance check (p=1/8, q=3/4, dmg=100, cost=2)
		worth_echo := je2.je2_worth_echo(1, 8, 3, 4, 100, 2)
		allow_slow := true
		if worth_echo && w.calm_streak >= 4 && w.pending_err == 0 {
			w.pending_err = 1
			allow_slow = false
		} else {
			w.pending_err = 0
		}

		// Law 1 Slow Lane: Lazy Walshveil FWHT runs ONLY on burst == 3!
		// Do NOT overwrite an in-flight provisional airlock candidate!
		cur_burst := w.branch_burst[pidx] if w.split_active else w.err_burst
		if allow_slow && !w.prov_active && cur_burst >= 3 {
			if t >= 15 && cur_burst == 3 {
				w.walsh_struct = mw_walshveil_check(w)
			}
			if w.walsh_struct {
				cand, hits, ok := mw_synthesize_nemesis(w, eff_lag)
				if ok && hits >= 3 && nm.encode(cand) != nm.encode(pred_prog) {
					w.prov_active = true
					w.prov_prog = cand
					w.prov_code = nm.encode(cand)
					w.prov_wins = 0
					w.prov_losses = 0
				}
			}
		}

		// Law 4: Obstruction-driven split on persistent multi-branch errors
		if !w.split_active {
			if w.branch_err[ctx3] < 7 { w.branch_err[ctx3] += 1 }
			bad := u32(1 if w.branch_err[0] >= 2 else 0) + u32(1 if w.branch_err[1] >= 2 else 0) + u32(1 if w.branch_err[2] >= 2 else 0)
			if bad >= 2 {
				w.split_active = true
				w.part_mode = 0
				w.branch_prog = {w.nem_prog, w.nem_prog, w.nem_prog}
				w.splits += 1
			}
		}
		w.calm_streak = 0
	}

	w.tick += 1
	return
}

// Cold Axle: Live CBWA v2.5 (`CBWA_ABI_V2_5`) SHA-256 Revision_Capable_Crystal seal + tamper/broken-chain check!
mw_seal_crystal :: proc(w: ^Mahoraga_Wheel, test_x: []u64) -> Mw_Crystal_Receipt {
	rec := Mw_Crystal_Receipt{abi_version = cbwa.CBWA_ABI_V2_5}
	buf: [1024]u8
	nbytes := 0
	if w.poly_len > 0 {
		nb, ok := cw2.cw2_model_serialize(&w.poly_bank[w.active_poly], buf[:960])
		if !ok { return rec }
		nbytes = nb
	}
	// Append synthesized Nemesis code + active_lag + part_mode into sealed payload
	for i := 0; i < 8; i += 1 {
		buf[nbytes + i] = u8(w.nem_code >> uint(i << 3))
	}
	buf[nbytes + 8] = u8(w.active_lag)
	buf[nbytes + 9] = u8(w.part_mode)
	rec.poly_bytes = nbytes
	total := nbytes + 10

	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf[:total])
	dig: [32]u8
	sha2.final(&ctx, dig[:])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(w.tick) + u64(w.poly_len),
		max_causal_height            = 4,
		live_root_count              = u32(max(w.poly_len, 1)),
		active_law_count             = u32(w.poly_len) + 1,
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	parent: [32]u8
	env: cbwa.Sealed_Gen_Envelope
	env, rec.seal_verdict = cbwa.seal_generation_envelope(contract, 0, parent)
	rec.envelope_digest = env.envelope_digest
	rec.verify_ok = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent)

	tamp := env; tamp.event_count += 1
	rec.verify_tamper = cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent)

	bad_p := parent; bad_p[0] = 0x5A
	rec.verify_broken = cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	// Restore polynomial + Nemesis program and confirm teacher-free execution!
	rest_ok := true
	if w.poly_len > 0 && len(test_x) > 0 {
		rest, rok := cw2.cw2_model_deserialize(buf[:nbytes])
		y0 := cw2.cw2_model_eval(&w.poly_bank[w.active_poly], test_x)
		y1 := cw2.cw2_model_eval(&rest, test_x)
		rest_ok = rok && (y0 == y1)
	}
	dec_p, dec_ok := nm.decode(w.nem_code)
	rec.restore_exact = rest_ok && dec_ok && (nm.encode(dec_p) == w.nem_code)
	rec.verified = (rec.seal_verdict == .Ok &&
		rec.verify_ok == .Ok &&
		rec.verify_tamper == .Digest_Mismatch &&
		rec.verify_broken == .Broken_Gen_Chain &&
		rec.restore_exact)
	return rec
}
