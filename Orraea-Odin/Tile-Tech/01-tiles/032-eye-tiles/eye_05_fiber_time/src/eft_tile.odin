package eye_fiber_time

import "core:math"
import fi "../../../orraea-eyes/fiber_ocellus/src"
import abi "../../../orraea-eyes/ocellus_abi"

@(private="file")
eft_rng_u64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12; x ~= x << 25; x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

@(private="file")
eft_rng_normal :: proc "contextless" (s: ^u64) -> f64 {
	sum := 0.0
	for _ in 0 ..< 12 {
		sum += f64(eft_rng_u64(s) >> 11) * (1.0 / 9007199254740992.0)
	}
	return sum - 6.0
}

@(private="file")
eft_mat4_invert :: proc "contextless" (A: [fi.FIBER_DIM][fi.FIBER_DIM]f64) -> ([fi.FIBER_DIM][fi.FIBER_DIM]f64, bool) {
	aug: [fi.FIBER_DIM][2 * fi.FIBER_DIM]f64
	for i in 0 ..< fi.FIBER_DIM {
		for j in 0 ..< fi.FIBER_DIM {
			aug[i][j] = A[i][j]
			aug[i][fi.FIBER_DIM + j] = 1.0 if i == j else 0.0
		}
	}
	for col in 0 ..< fi.FIBER_DIM {
		piv := col
		best := abs(aug[col][col])
		for r in col + 1 ..< fi.FIBER_DIM {
			if abs(aug[r][col]) > best { best = abs(aug[r][col]); piv = r }
		}
		if best < 1e-12 { return {}, false }
		if piv != col { aug[col], aug[piv] = aug[piv], aug[col] }
		inv_p := 1.0 / aug[col][col]
		for j in 0 ..< 2 * fi.FIBER_DIM { aug[col][j] *= inv_p }
		for r in 0 ..< fi.FIBER_DIM {
			if r == col { continue }
			fac := aug[r][col]
			for j in 0 ..< 2 * fi.FIBER_DIM { aug[r][j] -= fac * aug[col][j] }
		}
	}
	out: [fi.FIBER_DIM][fi.FIBER_DIM]f64
	for i in 0 ..< fi.FIBER_DIM {
		for j in 0 ..< fi.FIBER_DIM { out[i][j] = aug[i][fi.FIBER_DIM + j] }
	}
	return out, true
}

@(private="file")
eft_make_leaf :: proc "contextless" (s: ^u64) -> fi.Chrono_Node {
	n := fi.Chrono_Node{min_slack = i64(eft_rng_u64(s) % 100), tick_count = 1, flags = fi.NODE_FLAG_VALID}
	for i in 0 ..< fi.ROPE_STATES {
		for j in 0 ..< fi.ROPE_STATES {
			if i == j || (eft_rng_u64(s) % 10) < 6 {
				n.trop[i][j] = i64(1 + (eft_rng_u64(s) % 19))
			} else {
				n.trop[i][j] = fi.TROP_INF
			}
		}
		n.trans_map[i] = u8(eft_rng_u64(s) % fi.ROPE_STATES)
		n.hazard_map[i] = u8(eft_rng_u64(s) % 2)
		if n.hazard_map[i] != 0 { n.flags |= fi.NODE_FLAG_CONTAINS_SCAR }
	}
	n.write_mask = eft_rng_u64(s) & 0xFFFF
	if (eft_rng_u64(s) % 100) < 8 { n.consult_or = u64(1) << (eft_rng_u64(s) % 32) }
	return n
}

Eft_Outcome :: struct {
	mother:           Eft_Mother_64,
	receipt:          Eft_Receipt_64,
	state:            Eft_State_64,
	snap:             [8]u64,
	all_ok:           bool,
	donor_abi_ok:     bool,
	aegis_ok:         bool,
	rope_ok:          bool,
	fate_ok:          bool,
	banach_ok:        bool,
	q40_ok:           bool,
	inf_refused:      bool,
	nan_refused:      bool,
	causal_refused:   bool,
	nb2_perm_ok:      bool,
	r_classic_lo:     f64,
	r_rest_lo:        f64,
	cow_nodes_used:   u32,
	fate_break_tick:  u64,
	lyap_h_safe_lo:   u64,
	lyap_h_break_hi:  u64,
	q40_fast_mm:      u32,
}

eft_run_tile :: proc() -> (out: Eft_Outcome) {
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(fi.Chrono_Node) == 192 &&
		size_of(fi.Proof_Frontier) == 64 &&
		size_of(fi.Fate_Cost_Window) == 64 &&
		u8(abi.Ocellus_Kind.Fiber_Time) == EFT_OCELLUS_KIND

	cases: u32 = 0
	refusals: u32 = 0
	seed := u64(20261220)

	// 1. Chrono-Aegis facet peeling + razor-edge rejection + ray probe.
	corpus: [256][fi.AEGIS_DIM]f64
	handles: [256]u64
	for i in 0 ..< 256 {
		n2 := 0.0
		for d in 0 ..< fi.AEGIS_DIM { v := eft_rng_normal(&seed); corpus[i][d] = v; n2 += v * v }
		inv := 1.0 / math.sqrt(n2)
		for d in 0 ..< fi.AEGIS_DIM { corpus[i][d] *= inv }
		handles[i] = u64(5000 + i * 7)
	}
	q0: [fi.AEGIS_DIM]f64
	n0 := 0.0
	for d in 0 ..< fi.AEGIS_DIM { q0[d] = eft_rng_normal(&seed); n0 += q0[d] * q0[d] }
	for d in 0 ..< fi.AEGIS_DIM { q0[d] /= math.sqrt(n0) }
	winners: [5]int
	aegis, ok_a := fi.aegis_build(corpus[:], handles[:], q0, fi.AEGIS_DIM, 5, 1, 0x1, 0x2, 0x4, winners[:])
	dq_z: [fi.AEGIS_DIM]f64
	dq_z[0] = 0.0001
	c_sc := fi.aegis_certify_dq_scalar(&aegis, dq_z)
	c_sm := fi.aegis_certify_dq_simd(&aegis, dq_z)
	razor_docs: [2][fi.AEGIS_DIM]f64
	razor_docs[0][0] = 1.0; razor_docs[0][1] = -1.0; razor_docs[0][2] = 0.5; razor_docs[0][3] = 0.25
	razor_h := [2]u64{10, 20}
	rq0: [fi.AEGIS_DIM]f64; rq0[0] = 1.0
	rw: [1]int
	raegis, rok := fi.aegis_build(razor_docs[:], razor_h[:], rq0, 4, 1, 1, 0, 0, 0, rw[:])
	dq_bad: [fi.AEGIS_DIM]f64; dq_bad[0] = -1.0 - 1e-15
	razor_ref := rok && !fi.aegis_certify_dq_simd(&raegis, dq_bad)
	if razor_ref { refusals += 1 }
	out.r_classic_lo = aegis.r_classic_lo
	out.r_rest_lo = aegis.r_rest_lo
	out.aegis_ok = ok_a && aegis.r_rest_lo >= 3.0 * aegis.r_classic_lo && c_sc == c_sm && razor_ref
	cases += 1

	// 2. Chrono-Rope + persistent CoW splice + negative toll refusal + frontier fence.
	leaves: [fi.ROPE_TICKS]fi.Chrono_Node
	for i in 0 ..< fi.ROPE_TICKS { leaves[i] = eft_make_leaf(&seed) }
	rope: fi.Chrono_Rope
	rb_st := fi.rope_build(&rope, leaves[:])
	arena := new(fi.Cow_Chrono_Rope)
	defer free(arena)
	root0, cb_st := fi.cow_build(arena, leaves[:])
	old_q, ok_old := fi.cow_query(arena, root0, 10, 120)
	nl := eft_make_leaf(&seed)
	nr, ok_sp := fi.cow_splice_rec(arena, root0, 0, fi.ROPE_TICKS, 5, nl)
	re_old, ok_re := fi.cow_query(arena, root0, 10, 120)
	bad_l := leaves[0]; bad_l.trop[0][1] = -3
	neg_ref := fi.rope_splice(&rope, 5, bad_l) == .Err_Negative_Lawvere_Toll
	if neg_ref { refusals += 1 }
	pf := fi.Proof_Frontier{
		birth_epoch = 1, hub_mask = u64(1) << 63,
		fence = fi.Lens_Fence{guard_mask = u64(1) << 40, collapsed_mask = u64(1) << 41, authority_mark = 0xAA},
		r_birth_lo = 0.05, valid = true,
	}
	fence_ref := !fi.frontier_check_edit(&pf, u64(1) << 40, 0) && !fi.frontier_check_edit(&pf, 0, u64(1) << 63)
	if fence_ref { refusals += 1 }
	out.cow_nodes_used = u32(arena.used)
	out.rope_ok = rb_st == .Exact_Splice_Verified && cb_st == .Exact_Splice_Verified &&
		ok_old && ok_sp && ok_re && nr > root0 && arena.used == 511 + 9 &&
		fi.chrono_node_equal(old_q, re_old) && neg_ref && fence_ref
	cases += 2

	// 3. Fate-Cost window (10+2t vs 34-t breaks at t=8, tie refused) + Lyapunov L=1+1e-12.
	c_pair := [2]i64{10, 34}
	rl_pair := [2]i64{2, -1}
	rh_pair := [2]i64{2, -1}
	w_pair := fi.fate_cost_window(c_pair[:], rl_pair[:], rh_pair[:], 0)
	ct := [3]i64{10, 10, 20}; rt := [3]i64{0, 0, 0}
	wt := fi.fate_cost_window(ct[:], rt[:], rt[:], 5)
	ld := fi.lyapunov_horizon_certified(0.5, 1.0, 1.0 + 1e-12, 0.01, 10000)
	la := fi.lyapunov_horizon_certified(0.05, 1.0, 0.5, 0.1, 10000)
	lc := fi.lyapunov_horizon_certified(-0.1, 1.0, 0.5, 0.0, 10000)
	if lc.status == .Refused_Invalid_Input { refusals += 1 }
	out.fate_break_tick = w_pair.next_change_lo
	out.lyap_h_safe_lo = ld.h_safe_lo
	out.lyap_h_break_hi = ld.h_break_hi
	out.fate_ok = w_pair.status == .Valid_Window && w_pair.next_change_lo == 8 &&
		fi.fate_cost_eval_at(w_pair, 7) == .Valid_Window &&
		fi.fate_cost_eval_at(w_pair, 8) == .Cost_Quotient_Tick_Stale &&
		wt.status == .Confirmed_Tie && wt.winner_idx == -1 &&
		la.status == .Infinite_Attractor_Horizon &&
		ld.status == .Finite_Horizon && ld.h_safe_lo <= ld.h_break_hi &&
		lc.status == .Refused_Invalid_Input
	cases += 2

	// 4. Banach nonlinear shield + near-singular Sherman-Morrison refusal + inertia twin split.
	M := [fi.FIBER_DIM][fi.FIBER_DIM]f64{
		{2.5, 0.1, 0.0, 0.0},
		{0.0, 2.5, 0.1, 0.0},
		{0.0, 0.0, 2.5, 0.1},
		{0.1, 0.0, 0.0, 2.5},
	}
	B, ok_inv := eft_mat4_invert(M)
	bv := [fi.FIBER_DIM]f64{1.0, -0.5, 0.7, 0.2}
	x0 := fi.mat4_vec4_f64(B, bv)
	bc := fi.banach_certify_nonlinear(M, B, bv, x0, 0.05, 1)
	I4 := [fi.FIBER_DIM][fi.FIBER_DIM]f64{{1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, 1, 0}, {0, 0, 0, 1}}
	_, ok_sing := fi.sm_rank1_update(I4, [fi.FIBER_DIM]f64{1, 0, 0, 0}, [fi.FIBER_DIM]f64{-0.99, 0, 0, 0}, 0.05)
	if !ok_sing { refusals += 1 }
	ta, ok1 := fi.inertia_from_counts(1, 1)
	tb, ok2 := fi.inertia_from_counts(10, 10)
	sb, sp, ok3 := fi.inertia_split_twins(ta, tb)
	out.banach_ok = ok_inv && bc.status == .Certified && !ok_sing && ok1 && ok2 && ok3 && sb && sp
	cases += 2

	// 5. Q40 fast vs loop equivalence (100 samples) + 124-bit den + overflow/zero/neg refusal.
	q40_mm: u32 = 0
	for _ in 0 ..< 100 {
		num := i128(eft_rng_u64(&seed)) - i128(eft_rng_u64(&seed))
		den := i128(1 + (eft_rng_u64(&seed) % 1_000_000))
		qa, sa := fi.rat_to_q40(num, den)
		qb, s_b := fi.rat_to_q40_loop(num, den)
		if sa != s_b || qa.lo_q40 != qb.lo_q40 || qa.hi_q40 != qb.hi_q40 || qa.hi_q40 - qa.lo_q40 > 1 {
			q40_mm += 1
		}
	}
	big_den := (i128(1) << 123) + i128(123456789)
	big_num := (i128(1) << 124) + 777
	bq, bst := fi.rat_to_q40(big_num, big_den)
	_, ovf_st := fi.rat_to_q40(i128(1) << 100, 1)
	_, z_st := fi.rat_to_q40(1, 0)
	_, n_st := fi.rat_to_q40(1, -5)
	if ovf_st == .Q40_Range_Overflow { refusals += 1 }
	if z_st == .Refused_Zero_Or_Neg_Den { refusals += 1 }
	if n_st == .Refused_Zero_Or_Neg_Den { refusals += 1 }
	out.q40_fast_mm = q40_mm
	out.q40_ok = q40_mm == 0 && bst == .Outward_Q40 && bq.hi_q40 - bq.lo_q40 == 1 &&
		ovf_st == .Q40_Range_Overflow && z_st == .Refused_Zero_Or_Neg_Den && n_st == .Refused_Zero_Or_Neg_Den
	cases += 1

	// 6. Fiber_Time 64 B Ocellus_Receipt (+Inf/NaN/causal refused, NB2-G1 tie).
	c_ok := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xDEAD}
	c_bad := abi.Causal_Stamp{source_epoch = 15, available_epoch = 12, origin_root = 0xDEAD}
	_, ok_inf := fi.emit_fiber_receipt(1, 2, 0.0, fi.f64_pos_inf(), c_ok, 0x123, .True, .Confirmed_Distinct, 5, 1)
	_, ok_nan := fi.emit_fiber_receipt(1, 2, fi.f64_nan(), 1.0, c_ok, 0x123, .True, .Confirmed_Distinct, 5, 1)
	_, ok_cau := fi.emit_fiber_receipt(1, 2, 0.1, 0.2, c_bad, 0x123, .True, .Confirmed_Distinct, 5, 1)
	out.inf_refused = !ok_inf
	out.nan_refused = !ok_nan
	out.causal_refused = !ok_cau
	if out.inf_refused { refusals += 1 }
	if out.nan_refused { refusals += 1 }
	if out.causal_refused { refusals += 1 }
	r1, ok_r1 := fi.emit_fiber_pair_receipt(17, 1.25, 1.25, 99, 1.25, 1.25, c_ok, 0, 7, 3)
	r2, ok_r2 := fi.emit_fiber_pair_receipt(4297, 1.25, 1.25, 4099, 1.25, 1.25, c_ok, 0, 7, 3)
	out.nb2_perm_ok = ok_r1 && ok_r2 && r1.ocellus == .Fiber_Time && r1.identity == .Confirmed_Tie && abi.ocellus_epistemic_equal(r1, r2)

	out.all_ok = out.donor_abi_ok && out.aegis_ok && out.rope_ok && out.fate_ok &&
		out.banach_ok && out.q40_ok && out.inf_refused && out.nan_refused && out.causal_refused && out.nb2_perm_ok

	flags := u32(0)
	if out.aegis_ok { flags |= EFT_FLAG_AEGIS_OK }
	if out.rope_ok { flags |= EFT_FLAG_ROPE_OK }
	if out.fate_ok { flags |= EFT_FLAG_FATE_OK }
	if out.banach_ok { flags |= EFT_FLAG_BANACH_OK }
	if out.q40_ok { flags |= EFT_FLAG_Q40_OK }
	if out.nb2_perm_ok { flags |= EFT_FLAG_NB2_OK }

	out.mother = eft_make_mother(flags)
	out.receipt = Eft_Receipt_64{
		magic_ver           = EFT_MAGIC,
		belnap              = EFT_BELNAP_TRUE if out.all_ok else EFT_BELNAP_FALSE,
		ocellus_kind        = EFT_OCELLUS_KIND,
		ocellus_slots_added = 0,
		donor_receipt_bytes = 64,
		cases_checked       = cases,
		refusals_verified   = refusals,
		cow_nodes_after_1   = out.cow_nodes_used,
		fate_break_tick     = u32(w_pair.next_change_lo),
		q40_fast_mm         = q40_mm,
		aegis_razor_ref     = 1 if razor_ref else 0,
		rope_immut_ok       = 1 if out.rope_ok else 0,
		banach_cert_ok      = 1 if out.banach_ok else 0,
		all_ok              = 1 if out.all_ok else 0,
		r_classic_lo_bits   = transmute(u64)aegis.r_classic_lo,
		r_rest_lo_bits      = transmute(u64)aegis.r_rest_lo,
		lyap_h_safe_lo      = ld.h_safe_lo,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = eft_crc32_bytes(raw_r[:60])

	out.state = Eft_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EFT_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = transmute(u64)aegis.r_rest_lo,
		last_digest_hi      = ld.h_safe_lo ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4546_545F_3230_3236,
	}
	out.snap = [8]u64{
		transmute(u64)aegis.r_classic_lo,
		transmute(u64)aegis.r_rest_lo,
		u64(arena.used),
		w_pair.next_change_lo,
		ld.h_safe_lo,
		ld.h_break_hi,
		u64(q40_mm),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
