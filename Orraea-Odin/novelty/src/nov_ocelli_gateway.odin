package novelty

import ar "root:orraea-eyes/eye_arith"
import e0 "root:orraea-eyes/folded_ocellus_v2/src"
import e1 "root:orraea-eyes/horizon_ocellus/src"
import e2 "root:orraea-eyes/wavefront_ocellus/src"
import e3 "root:orraea-eyes/dark_ocellus"
import e4 "root:orraea-eyes/dialectic_ocellus/src"
import e5 "root:orraea-eyes/fiber_ocellus/src"
import e6 "root:orraea-eyes/physical_ocellus/src"
import abi1 "root:orraea-eyes/ocellus_abi"

// ============================================================================
// Enthusiastic Seeker of Novelty — Unified 11-Eye Ocelli Gateway
//   - Slots 0..6: Untouched Wave-1 ocelli via root:orraea-eyes/... (ocellus_abi)
//   - Slots 7..10: Untouched Wave-2 ocelli via novelty_wave2_eyes.dll (ocellus_abi_v2)
//   - Preserves typed Bound_Kind (.Integer_Exact vs .Float64_Interval vs .Refused_Closed)
//   - Zero `do`, zero new Ocellus slots added!
// ============================================================================

foreign import w2_lib "../../../../../orraea-odin-target/novelty/a001/novelty_wave2_eyes.lib"

@(default_calling_convention="c")
foreign w2_lib {
	w2_chronos_probe      :: proc(input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Eye_Output_64) -> u8 ---
	w2_penumbra_probe     :: proc(input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Eye_Output_64) -> u8 ---
	w2_metasurface_probe  :: proc(input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Eye_Output_64) -> u8 ---
	w2_quantum_mind_probe :: proc(input_tag: u64, alt_flag: u8, corrupt_flag: u8, out: ^W2_Eye_Output_64) -> u8 ---
}

@(rodata)
NOV_EYE_NAMES := [NOV_NUM_EYES]string{
	"Folded_Motion",
	"Horizon_Scale",
	"Wavefront_Art",
	"Blind_Scout",
	"Dialectic",
	"Fiber_Time",
	"Physical_Page",
	"Bionic_Chronos",
	"Bionic_Penumbra",
	"Bionic_Metasurface",
	"Quantum_Mind",
}

@(rodata)
NOV_EYE_BOUND_KINDS := [NOV_NUM_EYES]Bound_Kind{
	.Float64_Interval, // 0: Folded_Motion
	.Float64_Interval, // 1: Horizon_Scale
	.Float64_Interval, // 2: Wavefront_Art
	.Integer_Exact,    // 3: Blind_Scout
	.Float64_Interval, // 4: Dialectic
	.Float64_Interval, // 5: Fiber_Time
	.Integer_Exact,    // 6: Physical_Page
	.Integer_Exact,    // 7: Bionic_Chronos
	.Float64_Interval, // 8: Bionic_Penumbra
	.Integer_Exact,    // 9: Bionic_Metasurface
	.Float64_Interval, // 10: Quantum_Mind
}

// IEEE-754 f32 patterns {1.0, 2.0, 3.0, 4.0} for hot-path zero-alloc Folded_Motion sense
@(rodata)
NOV_FM_CUE_F32 := [4][4]u32{
	{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000}, // cue 0: [1, 2, 3, 4]
	{0x4000_0000, 0x4040_0000, 0x4080_0000, 0x3F80_0000}, // cue 1: [2, 3, 4, 1]
	{0x4040_0000, 0x4080_0000, 0x3F80_0000, 0x4000_0000}, // cue 2: [3, 4, 1, 2]
	{0x4080_0000, 0x3F80_0000, 0x4000_0000, 0x4040_0000}, // cue 3: [4, 1, 2, 3]
}

@(private="file")
nov_u64_le8 :: proc "contextless" (b: []u8) -> (v: u64) {
	for i in 0 ..< 8 {
		v |= u64(b[i]) << uint(i * 8)
	}
	return v
}

@(private="file")
nov_w2_to_gateway :: proc "contextless" (w: W2_Eye_Output_64) -> Eye_Gateway_Result {
	bk := Bound_Kind.Refused_Closed
	if w.bound_kind == u8(Bound_Kind.Integer_Exact) {
		bk = .Integer_Exact
	} else if w.bound_kind == u8(Bound_Kind.Float64_Interval) {
		bk = .Float64_Interval
	}
	return Eye_Gateway_Result{
		ocellus_kind  = w.ocellus_kind,
		belnap        = w.belnap,
		identity      = w.identity,
		bound_kind    = bk,
		accepted      = w.accepted != 0,
		observed_b    = w.observed_b,
		probe_cost    = w.probe_cost,
		witness_hash  = w.witness_hash,
		bound_lo_bits = w.bound_lo_bits,
		bound_hi_bits = w.bound_hi_bits,
		metric_a      = w.metric_a,
		metric_b      = w.metric_b,
		metric_c      = w.metric_c,
	}
}

@(private="file")
nov_gateway_result_hash :: proc "contextless" (r: Eye_Gateway_Result) -> u64 {
	h := NOV_TRACE_HASH_SEED
	meta := u64(r.ocellus_kind) | (u64(r.belnap) << 8) | (u64(r.identity) << 16) |
		(u64(r.bound_kind) << 24) | (u64(1 if r.accepted else 0) << 32)
	h = nov_mix64(h, meta)
	h = nov_mix64(h, u64(r.observed_b) | (u64(r.probe_cost) << 32))
	h = nov_mix64(h, r.witness_hash)
	h = nov_mix64(h, r.bound_lo_bits)
	h = nov_mix64(h, r.bound_hi_bits)
	h = nov_mix64(h, u64(r.metric_a))
	h = nov_mix64(h, u64(r.metric_b))
	h = nov_mix64(h, u64(r.metric_c))
	return h
}

// Observe any of the 11 eyes (0..6 Wave-1 direct, 7..10 Wave-2 DLL) preserving typed Bound_Kind.
nov_ocelli_observe_eye :: proc(eye_idx: u8, input_tag: u64, alt: bool, corrupt: bool) -> (res: Eye_Gateway_Result) {
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)

	switch eye_idx {
	case 0: // Folded_Motion (Wave-1, Float64_Interval)
		backing: [4][ar.BIG_LIMBS]u64
		pool := e0.Exact_Side_Pool{limbs = backing[:], used = 0}
		q := [4]u32{0x3F80_0000, 0x4000_0000, 0x4040_0000, 0x4080_0000} // [1, 2, 3, 4]
		x := [4]u32{0x3F00_0000, 0x3F00_0000, 0x3F00_0000, 0x3F00_0000} // [0.5, 0.5, 0.5, 0.5]
		if alt {
			q = [4]u32{0x60AD_78EC, 0x3F80_0000, 0xE0AD_78EC, 0x0000_0000} // [1e20, 1, -1e20, 0]
			x = [4]u32{0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0x0000_0000}
		}
		sc, err := e0.eval_dot_two_speed(q[:], x[:], true, true, &pool)
		if corrupt {
			sc.dd_hi += 0.25 // split canary affine drift -> fail-closed refusal
		}
		causal := abi1.Causal_Stamp{source_epoch = 4, available_epoch = 5, origin_root = (0x777 ~ input_tag) | 1}
		rc, ok := e0.emit_unary_receipt(1, sc, causal, 0x01, q[:], x[:])
		ok = ok && err == .None
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Float64_Interval if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(q) + size_of(x) + size_of(sc) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = transmute(u64)rc.bound_lo,
			bound_hi_bits = transmute(u64)rc.bound_hi,
			metric_a      = i64(sc.delivered_f32),
			metric_b      = i64(sc.flux_checksum & 0x7FFF_FFFF_FFFF_FFFF),
			metric_c      = 1 if e0.score_is_escalated(sc) else 0,
		}
		return res

	case 1: // Horizon_Scale (Wave-1, Float64_Interval)
		a2 := 2.0 if alt else 3.0
		sat := e1.saturation_doubling_ceiling(e1.interval_point(1.0), e1.interval_point(a2))
		root := (0xAA55 ~ input_tag) | 1
		causal := abi1.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = root}
		if corrupt {
			causal = abi1.Causal_Stamp{source_epoch = 13, available_epoch = 12, origin_root = root}
		}
		rc, ok := e1.emit_saturation_receipt(7, sat, causal, 0x05)
		ok = ok && sat.verdict == .Certified
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Float64_Interval if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(sat) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = transmute(u64)rc.bound_lo,
			bound_hi_bits = transmute(u64)rc.bound_hi,
			metric_a      = i64(sat.verdict),
			metric_b      = i64(rc.probe_cost),
			metric_c      = i64(rc.flags),
		}
		return res

	case 2: // Wavefront_Art (Wave-1, Float64_Interval)
		root := (0xAA55 ~ input_tag) | 1
		causal := abi1.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = root}
		if corrupt {
			rc, ok := e2.wavefront_compare_matches_epistemic(1, 0.0, pos_inf, 2, 1.0, 1.0, causal, 0x55, 4, 0x1)
			res = Eye_Gateway_Result{
				ocellus_kind  = u8(rc.ocellus),
				belnap        = u8(rc.belnap),
				identity      = u8(rc.identity),
				bound_kind    = .Float64_Interval if ok else .Refused_Closed,
				accepted      = ok,
				observed_b    = u32(size_of(rc)),
				probe_cost    = rc.probe_cost,
				witness_hash  = rc.origin_and_witness,
				bound_lo_bits = transmute(u64)rc.bound_lo,
				bound_hi_bits = transmute(u64)rc.bound_hi,
			}
			return res
		}
		tree := e2.art_init()
		defer e2.art_destroy(&tree)
		tx := e2.art_txn_begin(&tree)
		e2.art_txn_insert(&tx, []rune{'d', 'r', 'a', 'g', 'o', 'n'}, 1)
		e2.art_txn_insert(&tx, []rune{'d', 'r', 'a', 'g', 'o', 'n', 'f', 'l', 'y'}, 2)
		e2.art_txn_insert(&tx, []rune{'d', 'r', 'g', 'a', 'o', 'n', 'f', 'l', 'y'}, 3)
		e2.art_txn_insert(&tx, []rune{'a', 'l', 'p', 'h', 'a'}, 4)
		e2.art_txn_insert(&tx, []rune{'b', 'r', 'a', 'v', 'o'}, 5)
		e2.art_txn_commit(&tx)

		scratch := e2.wavefront_scratch_create(256, 256, e2.SLAB_CAP, 16)
		defer e2.wavefront_scratch_destroy(&scratch)

		q_runes := []rune{'a', 'l', 'p', 'h', 'e'} if alt else []rune{'d', 'r', 'a', 'g', 'o', 'n', 'f', 'l', 'y'}
		qc, ok_q := e2.query_compile(q_runes, 2, .Osa)
		it: e2.Wavefront_Iter
		e2.wavefront_reset(&it, &scratch, tree.root, qc)
		match_cnt: u32 = 0
		first_dist: u8 = 255
		digest := NOV_TRACE_HASH_SEED
		for {
			m, has := e2.wavefront_next(&it)
			if !has {
				break
			}
			if match_cnt == 0 {
				first_dist = m.dist
			}
			digest = nov_mix64(digest, (m.value << 8) | u64(m.dist))
			match_cnt += 1
		}
		rc, ok_r := e2.wavefront_emit_match_receipt(13, f64(first_dist), f64(first_dist), causal, &it)
		ok := ok_q && ok_r && it.status == .Complete && match_cnt > 0
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Float64_Interval if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(qc) + size_of(it) + size_of(rc) + int(match_cnt) * 8),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness ~ digest,
			bound_lo_bits = transmute(u64)rc.bound_lo,
			bound_hi_bits = transmute(u64)rc.bound_hi,
			metric_a      = i64(first_dist),
			metric_b      = i64(match_cnt),
			metric_c      = i64(it.nodes_popped),
		}
		return res

	case 3: // Blind_Scout (Wave-1, Integer_Exact)
		ev := e3.Dark_Evidence_64{
			witness_num    = -7 if alt else 7,
			witness_den    = 0 if corrupt else 2,
			void_mask      = 0xF000_0000_0000_0001,
			consult_mask   = 0x8000_0000_0000_0005,
			origin_root    = (0xD4B0_0001 ~ input_tag) | 1,
			ebch_syndrome  = 0x1234,
			h1_modulus     = 2,
			h1_residual    = 1,
			decoded_slot_a = 3,
			decoded_slot_b = 61,
			probe_cost     = 14,
			reopen_bytes   = 0,
			kind           = .Dark_Linear_Decoded,
			cause_mask     = 0x01,
			belnap         = u8(abi1.Belnap_Val.True),
			flags          = e3.DARK_FLAG_TACTILE_ANCHOR,
			gen_epoch      = 9,
		}
		rc, ok := e3.project_dark_to_ocellus(ev, 5, 10)
		lo_i := i64(rc.bound_lo)
		hi_i := i64(rc.bound_hi)
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Integer_Exact if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(ev) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = u64(lo_i),
			bound_hi_bits = u64(hi_i),
			metric_a      = lo_i,
			metric_b      = hi_i,
			metric_c      = i64(rc.consult_mask),
		}
		return res

	case 4: // Dialectic (Wave-1, Float64_Interval)
		root := (0xBEEF ~ input_tag) | 1
		causal := abi1.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = root}
		base := e4.Proposition_Key{prop_id = 1, subject_a = 10, subject_b = 20, temporal_scope = 1, obs_semantics = 1, gen_epoch = 5, origin_root = 100}
		if corrupt {
			rc, ok := e4.emit_dialectic_receipt(1, 2, 0.0, pos_inf, causal, 0, .True, .Unresolved_Identity, 1, 1)
			res = Eye_Gateway_Result{
				ocellus_kind  = u8(rc.ocellus),
				belnap        = u8(rc.belnap),
				identity      = u8(rc.identity),
				bound_kind    = .Float64_Interval if ok else .Refused_Closed,
				accepted      = ok,
				observed_b    = u32(size_of(base) + size_of(rc)),
				probe_cost    = rc.probe_cost,
				witness_hash  = rc.origin_and_witness,
				bound_lo_bits = transmute(u64)rc.bound_lo,
				bound_hi_bits = transmute(u64)rc.bound_hi,
			}
			return res
		}
		if !alt {
			modal_k := base
			modal_k.temporal_scope = 2
			modal_k.origin_root = 999
			ws := [2]e4.Witness_Entry{
				{key = base, evidence = e4.Optic_Evidence{support_mask = 1, valid_mask = 1}},
				{key = modal_k, evidence = e4.Optic_Evidence{oppose_mask = 1, valid_mask = 1}},
			}
			adj := e4.adjudicate_optic_evidence(base, ws[:])
			rc, ok := e4.emit_dialectic_pair_receipt(1, 2.5, 2.5, 9, 2.5, 2.5, causal, 0, 4, 0x0F)
			res = Eye_Gateway_Result{
				ocellus_kind  = u8(rc.ocellus),
				belnap        = u8(rc.belnap),
				identity      = u8(rc.identity),
				bound_kind    = .Float64_Interval if ok else .Refused_Closed,
				accepted      = ok,
				observed_b    = u32(size_of(ws) + size_of(adj) + size_of(rc)),
				probe_cost    = rc.probe_cost,
				witness_hash  = rc.origin_and_witness,
				bound_lo_bits = transmute(u64)rc.bound_lo,
				bound_hi_bits = transmute(u64)rc.bound_hi,
				metric_a      = i64(adj.verdict),
				metric_b      = i64(adj.d_support_origins),
				metric_c      = i64(adj.modal_complement_skip),
			}
			return res
		}
		diss := base
		diss.origin_root = 202
		ws_e := [2]e4.Witness_Entry{
			{key = base, evidence = e4.Optic_Evidence{support_mask = 1, valid_mask = 1}},
			{key = diss, evidence = e4.Optic_Evidence{oppose_mask = 1, valid_mask = 1}},
		}
		adj_e := e4.adjudicate_optic_evidence(base, ws_e[:])
		wit := (0xD147 ~ input_tag) | 1
		rc, ok := e4.emit_dialectic_pair_receipt(1, 1.0, 1.5, 9, 3.0, 3.5, causal, wit, 4, 0x0F)
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Float64_Interval if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(ws_e) + size_of(adj_e) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = transmute(u64)rc.bound_lo,
			bound_hi_bits = transmute(u64)rc.bound_hi,
			metric_a      = i64(adj_e.verdict),
			metric_b      = i64(adj_e.d_support_origins),
			metric_c      = i64(adj_e.d_oppose_origins),
		}
		return res

	case 5: // Fiber_Time (Wave-1, Float64_Interval)
		root := (0xDEAD ~ input_tag) | 1
		causal := abi1.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = root}
		c_pair := [2]i64{10, 46 if alt else 34}
		r_pair := [2]i64{2, -1}
		w := e5.fate_cost_window(c_pair[:], r_pair[:], r_pair[:], 0)
		lo_v := f64(w.next_change_lo)
		hi_v := e5.f64_pos_inf() if corrupt else lo_v
		wit := (0xF501 ~ input_tag) | 1
		rc, ok := e5.emit_fiber_receipt(1, 2, lo_v, hi_v, causal, wit, .True, .Confirmed_Distinct, 5, 1)
		ok = ok && w.status == .Valid_Window
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Float64_Interval if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(w) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = transmute(u64)rc.bound_lo,
			bound_hi_bits = transmute(u64)rc.bound_hi,
			metric_a      = i64(w.next_change_lo),
			metric_b      = i64(w.winner_idx),
			metric_c      = i64(w.status),
		}
		return res

	case 6: // Physical_Page (Wave-1, Integer_Exact)
		msg := [4]u8{'N', 'O', 'V', 'B' if alt else 'A'}
		h32, ok_h := e6.blake3_hash_chunk(msg[:])
		page: e6.Galois_Page
		for i in 0 ..< e6.PAGE_ROWS {
			page.rows_mask[i] = u64(i + 1) | (0x100 if alt else 0)
			page.rows_val[i] = i64(i * 10 + (7 if alt else 3))
			page.rows_len[i] = u16(16 + i)
		}
		e6.galois_full_rebuild(&page)
		root := (0xCAFE ~ input_tag) | 1
		causal := abi1.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = root}
		if corrupt {
			causal = abi1.Causal_Stamp{source_epoch = 9, available_epoch = 5, origin_root = root}
		}
		val_i := i64(8) if alt else i64(4)
		h_lo := nov_u64_le8(h32[:8]) | 1
		rc, ok_r := e6.emit_physical_receipt(11, 77, f64(val_i), f64(val_i), causal, h_lo, .True, .Confirmed_Distinct, 4096, 8, 3)
		ok := ok_h && ok_r
		res = Eye_Gateway_Result{
			ocellus_kind  = u8(rc.ocellus),
			belnap        = u8(rc.belnap),
			identity      = u8(rc.identity),
			bound_kind    = .Integer_Exact if ok else .Refused_Closed,
			accepted      = ok,
			observed_b    = u32(size_of(msg) + size_of(page) + size_of(rc)),
			probe_cost    = rc.probe_cost,
			witness_hash  = rc.origin_and_witness,
			bound_lo_bits = u64(val_i) if ok else 0,
			bound_hi_bits = u64(val_i) if ok else 0,
			metric_a      = i64(h_lo & 0x7FFF_FFFF_FFFF_FFFF),
			metric_b      = page.header.val_lo,
			metric_c      = page.header.val_hi,
		}
		return res

	case 7: // Bionic_Chronos (Wave-2 DLL, Integer_Exact)
		w: W2_Eye_Output_64
		_ = w2_chronos_probe(input_tag, 1 if alt else 0, 1 if corrupt else 0, &w)
		return nov_w2_to_gateway(w)

	case 8: // Bionic_Penumbra (Wave-2 DLL, Float64_Interval)
		w: W2_Eye_Output_64
		_ = w2_penumbra_probe(input_tag, 1 if alt else 0, 1 if corrupt else 0, &w)
		return nov_w2_to_gateway(w)

	case 9: // Bionic_Metasurface (Wave-2 DLL, Integer_Exact)
		w: W2_Eye_Output_64
		_ = w2_metasurface_probe(input_tag, 1 if alt else 0, 1 if corrupt else 0, &w)
		return nov_w2_to_gateway(w)

	case 10: // Quantum_Mind (Wave-2 DLL, Float64_Interval)
		w: W2_Eye_Output_64
		_ = w2_quantum_mind_probe(input_tag, 1 if alt else 0, 1 if corrupt else 0, &w)
		return nov_w2_to_gateway(w)
	}

	// Unknown slot fails closed
	return Eye_Gateway_Result{
		ocellus_kind = eye_idx,
		belnap       = u8(abi1.Belnap_Val.Neither),
		identity     = u8(abi1.Identity_Status.Refused_Fail_Closed),
		bound_kind   = .Refused_Closed,
		accepted     = false,
	}
}

// Specifically verifies all 4 Quantum_Mind Belnap verdicts (alt_flag = 0, 1, 2, 3) plus lossy/+Inf refusal.
nov_verify_qm_four_verdicts :: proc(input_tag: u64) -> (all_ok: bool, verdicts: [4]u8, belnaps: [4]u8) {
	// Expected Triage_Verdict codes from quantum_mind_ocellus/src/types.odin:
	//   alt=0 -> Impossible_Tapestry_Certified (5), Belnap Contested (3)
	//   alt=1 -> Causal_Disturbance_Or_Drift   (1), Belnap False     (2)
	//   alt=2 -> Observer_Disturbance_Signaling(2), Belnap False     (2)
	//   alt=3 -> Hidden_History_Stratified     (3), Belnap False     (2)
	exp_verdict := [4]u8{5, 1, 2, 3}
	exp_belnap := [4]u8{3, 2, 2, 2}
	ok := true
	for v in u8(0) ..< 4 {
		w: W2_Eye_Output_64
		ret := w2_quantum_mind_probe(input_tag, v, 0, &w)
		verdicts[v] = w.verdict_code
		belnaps[v] = w.belnap
		if ret != 1 || w.accepted != 1 || w.ocellus_kind != 10 ||
		   w.verdict_code != exp_verdict[v] || w.belnap != exp_belnap[v] ||
		   w.identity != u8(abi1.Identity_Status.Confirmed_Distinct) {
			ok = false
		}
	}
	// Verify both lossy summary (corrupt=1) and +Inf (corrupt=2) refuse fail-closed
	w_lossy: W2_Eye_Output_64
	r_lossy := w2_quantum_mind_probe(input_tag, 0, 1, &w_lossy)
	w_inf: W2_Eye_Output_64
	r_inf := w2_quantum_mind_probe(input_tag, 0, 2, &w_inf)
	if r_lossy != 0 || w_lossy.accepted != 0 || w_lossy.refused_ok != 1 {
		ok = false
	}
	if r_inf != 0 || w_inf.accepted != 0 || w_inf.refused_ok != 1 {
		ok = false
	}
	return ok, verdicts, belnaps
}

// 5-way binding verification across all 11 eyes (0..10) + all 4 Quantum_Mind Belnap verdicts.
nov_verify_all_11_eyes :: proc() -> (checks: [NOV_NUM_EYES]Nov_Binding_Check) {
	for i in 0 ..< NOV_NUM_EYES {
		idx := u8(i)
		tag := u64(0x2026_1223_0000_0100) + u64(i) * 0x101
		exp_bk := NOV_EYE_BOUND_KINDS[i]

		ra := nov_ocelli_observe_eye(idx, tag, false, false)
		rb := nov_ocelli_observe_eye(idx, tag, true, false)
		ra2 := nov_ocelli_observe_eye(idx, tag, false, false)
		rbad := nov_ocelli_observe_eye(idx, tag, false, true)

		ha := nov_gateway_result_hash(ra)
		hb := nov_gateway_result_hash(rb)
		ha2 := nov_gateway_result_hash(ra2)

		nontriv := ra.accepted && ra.ocellus_kind == idx && ra.observed_b > 0 && ra.bound_kind == exp_bk
		paired := rb.accepted && rb.ocellus_kind == idx && rb.bound_kind == exp_bk && ha != hb
		repro := ra2.accepted && ha == ha2
		corrupt_ref := !rbad.accepted && rbad.bound_kind == .Refused_Closed &&
			rbad.identity == u8(abi1.Identity_Status.Refused_Fail_Closed)

		if idx == 10 {
			qm4_ok, _, _ := nov_verify_qm_four_verdicts(tag)
			nontriv = nontriv && qm4_ok
		}

		checks[i] = Nov_Binding_Check{
			name              = NOV_EYE_NAMES[i],
			category          = "eye",
			slot_or_id        = idx,
			bound_kind        = exp_bk,
			nontrivial_ok     = nontriv,
			paired_changed_ok = paired,
			reproducible_ok   = repro,
			corruption_ref_ok = corrupt_ref,
			observed_bytes    = ra.observed_b,
			out_a_hash        = ha,
			out_b_hash        = hb,
			all_ok            = nontriv && paired && repro && corrupt_ref && ra.observed_b > 0,
		}
	}
	return checks
}

// Hot-path zero-alloc sensory step using Blind_Scout + Folded_Motion integer-exact projection for the Orchard.
nov_ocelli_gateway_sense :: proc(cue: u8, tick: u64, epoch: u64, lineage_root: u64) -> (frame: Nov_Frame_64, eye_digest: u64) {
	// 1. Blind_Scout exact integer projection (zero heap alloc)
	ev := e3.Dark_Evidence_64{
		witness_num    = i64(cue) * 2 + 1,
		witness_den    = 2,
		void_mask      = u64(1) << (u64(cue) & 63),
		consult_mask   = 0x0000_0000_0000_000F,
		origin_root    = lineage_root | u64(1),
		ebch_syndrome  = u16(tick & 0xFFFF),
		h1_modulus     = 2,
		h1_residual    = u16(cue & 1),
		decoded_slot_a = cue & 63,
		decoded_slot_b = (cue + 7) & 63,
		probe_cost     = 2,
		reopen_bytes   = 0,
		kind           = .Dark_Linear_Decoded,
		cause_mask     = 0x01,
		belnap         = u8(abi1.Belnap_Val.True),
		flags          = e3.DARK_FLAG_TACTILE_ANCHOR,
		gen_epoch      = u32(epoch & 0xFFFF_FFFF),
	}
	r_dark, ok_d := e3.project_dark_to_ocellus(ev, epoch, epoch)

	// 2. Folded_Motion fast RN32 lane on stack-only side pool (zero heap alloc, exact integer checksum)
	backing: [2][ar.BIG_LIMBS]u64
	pool := e0.Exact_Side_Pool{limbs = backing[:], used = 0}
	q := NOV_FM_CUE_F32[cue & 3]
	x := [4]u32{0x3F00_0000, 0x3F00_0000, 0x3F00_0000, 0x3F00_0000}
	s_fm, err_fm := e0.eval_dot_two_speed(q[:], x[:], true, true, &pool)

	ok := ok_d && err_fm == .None
	lo_i := i64(r_dark.bound_lo) if ok_d else i64(cue)
	hi_i := i64(r_dark.bound_hi) if ok_d else i64(cue)

	frame = Nov_Frame_64{
		epoch        = epoch,
		tick         = tick,
		lineage_root = lineage_root,
		socket_id    = u8(Sock_Id.Ocelli),
		auth_bits    = AUTH_PRESET_LIVE,
		frame_ver    = NOV_FRAME_VER_V1,
		domain       = .Ocelli_Int_Exact,
		scale        = .Q0_Int,
		bound_kind   = .Integer_Exact if ok else .Refused_Closed,
		belnap       = u8(r_dark.belnap) if ok else u8(abi1.Belnap_Val.Neither),
		flags        = u8(r_dark.flags & 0xFF),
		payload      = [4]i64{
			i64(cue),
			lo_i,
			hi_i,
			i64(s_fm.flux_checksum & 0x7FFF_FFFF_FFFF_FFFF),
		},
	}

	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, r_dark.origin_and_witness)
	h = nov_mix64(h, s_fm.flux_checksum)
	h = nov_mix64(h, u64(s_fm.delivered_f32))
	h = nov_mix64(h, u64(cue) | (tick << 8))
	h = nov_mix64(h, epoch ~ lineage_root)
	return frame, h
}
