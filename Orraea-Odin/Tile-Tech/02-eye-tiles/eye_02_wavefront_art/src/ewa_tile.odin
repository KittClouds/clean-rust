package eye_wavefront_art

import abi "../../../orraea-eyes/ocellus_abi"
import wo "../../../orraea-eyes/wavefront_ocellus/src"

Ewa_Outcome :: struct {
	mother:              Ewa_Mother_64,
	receipt:             Ewa_Receipt_64,
	state:               Ewa_State_64,
	snap:                [8]u64,
	all_ok:              bool,
	donor_abi_ok:        bool,
	osa_ok:              bool,
	art_query_ok:        bool,
	twocell_ok:          bool,
	contested_ok:        bool,
	refused_ok:          bool,
	inf_refused:         bool,
	nb2_perm_ok:         bool,
	diff_skipped_ok:     bool,
	diff_ops_count:      u32,
	diff_skipped_count:  u32,
	dict_size:           u32,
	nodes_popped:        u32,
	slabs_verified:      u32,
}

ewa_run_tile :: proc() -> (out: Ewa_Outcome) {
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(wo.Slab_64) == 2048 &&
		align_of(wo.Slab_64) == 64 &&
		size_of(wo.Hyyro_State) == 40 &&
		u8(abi.Ocellus_Kind.Wavefront_Art) == EWA_OCELLUS_KIND

	cases: u32 = 0
	refusals: u32 = 0

	// 1. Restricted-OSA check: d_OSA("ca", "abc") == 3, d_OSA("ca", "ac") == 1.
	q_ca := []rune{'c', 'a'}
	k_abc := []rune{'a', 'b', 'c'}
	k_ac := []rune{'a', 'c'}
	qc_ca, ok_qca := wo.query_compile(q_ca, 2, .Osa)
	st_abc := wo.hyyro_init(qc_ca.len)
	for r in k_abc { wo.hyyro_osa_step(&st_abc, &qc_ca, r) }
	st_ac := wo.hyyro_init(qc_ca.len)
	for r in k_ac { wo.hyyro_osa_step(&st_ac, &qc_ca, r) }
	out.osa_ok = ok_qca && st_abc.score == 3 && st_ac.score == 1 &&
		wo.dp_distance_oracle(q_ca, k_abc, .Osa) == 3 &&
		wo.dp_distance_oracle(q_ca, k_ac, .Osa) == 1
	cases += 1

	// 2. Build real ART-CoW tree with fixed ASCII dictionary + Unicode word, run wavefront query.
	dict_words := []string{
		"", "a", "ab", "abc", "abcd", "abce", "abdc", "ac", "ca", "bac", "cab",
		"dragon", "dragonfly", "drgaonfly", "dragonfy", "dragnofly",
		"alpha", "alphe", "alphi", "alpa", "alpah", "bravo", "charlie", "delta",
	}
	tree := wo.art_init()
	defer wo.art_destroy(&tree)
	tx := wo.art_txn_begin(&tree)
	for w, i in dict_words {
		rs := make([dynamic]rune, 0, len(w))
		for r in w { append(&rs, r) }
		wo.art_txn_insert(&tx, rs[:], u64(i + 1))
		delete(rs)
	}
	// Populate 80 additional keys across multiple prefixes so ART splits past SLAB_CAP (64)
	// and exercises internal-node traversal plus O(1) unchanged-subtree skipping in art_diff.
	for i in 0 ..< 80 {
		k := [4]rune{rune('p' + (i / 20)), rune('0' + ((i / 10) % 10)), rune('0' + (i % 10)), 'z'}
		wo.art_txn_insert(&tx, k[:], u64(100 + i))
	}
	wo.art_txn_commit(&tx)
	out.dict_size = u32(len(dict_words) + 80)

	scratch := wo.wavefront_scratch_create(2048, 2048, wo.SLAB_CAP, 32)
	defer wo.wavefront_scratch_destroy(&scratch)

	it: wo.Wavefront_Iter
	q_df := []rune{'d', 'r', 'a', 'g', 'o', 'n', 'f', 'l', 'y'}
	qc_df, _ := wo.query_compile(q_df, 2, .Osa)
	wo.wavefront_reset(&it, &scratch, tree.root, qc_df)
	match_cnt: u32 = 0
	digest: u64 = 0xCBF2_9CE4_8422_2325
	first_dist: u8 = 255
	ordered := true
	prev_d: u8 = 0
	for {
		m, has := wo.wavefront_next(&it)
		if !has { break }
		if m.dist < prev_d { ordered = false }
		prev_d = m.dist
		if match_cnt == 0 { first_dist = m.dist }
		digest = (digest ~ (m.value << 8 | u64(m.dist))) * 0x100_0000_01B3
		match_cnt += 1
	}
	out.nodes_popped = it.nodes_popped
	out.slabs_verified = it.slabs_verified
	causal := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	r_match, ok_rm := wo.wavefront_emit_match_receipt(13, f64(first_dist), f64(first_dist), causal, &it)
	out.art_query_ok = it.status == .Complete && ordered && match_cnt >= 3 && first_dist == 0 &&
		ok_rm && r_match.ocellus == .Wavefront_Art && r_match.belnap == .True &&
		r_match.probe_cost == wo.wavefront_probe_cost(&it)
	cases += 1

	// 3. Structural diff check across snapshot A -> B.
	snap_a := wo.snapshot_acquire(&tree, 0)
	tx2 := wo.art_txn_begin(&tree)
	wo.art_txn_insert(&tx2, []rune{'a', 'b', 'c'}, 999)
	wo.art_txn_insert(&tx2, []rune{'n', 'e', 'w'}, 1001)
	_ = wo.art_txn_delete(&tx2, []rune{'b', 'r', 'a', 'v', 'o'})
	wo.art_txn_commit(&tx2)
	snap_b := wo.snapshot_acquire(&tree, 1)
	skipped := 0
	diffs := wo.art_diff(snap_a.root, snap_b.root, &skipped)
	out.diff_ops_count = u32(len(diffs))
	out.diff_skipped_count = u32(skipped)
	out.diff_skipped_ok = len(diffs) == 3 && skipped > 0
	wo.diff_destroy(diffs)
	wo.snapshot_release(&tree, snap_a)
	wo.snapshot_release(&tree, snap_b)
	cases += 1

	// 4. TwoCell ACL negative control (Blowup #2): tainted root blocked BEFORE summary read.
	w0 := wo.art_init(); defer wo.art_destroy(&w0)
	w1 := wo.art_init(); defer wo.art_destroy(&w1)
	REGION_P :: u32(0x1)
	REGION_H :: u32(0x2)
	txw0 := wo.art_txn_begin(&w0)
	txw1 := wo.art_txn_begin(&w1)
	for s in ([]string{"alpha", "alphe", "alphi", "bravo"}) {
		rs := make([dynamic]rune, 0, len(s))
		for r in s { append(&rs, r) }
		wo.art_txn_insert_region(&txw0, rs[:], 1, REGION_P)
		wo.art_txn_insert_region(&txw1, rs[:], 1, REGION_P)
		delete(rs)
	}
	wo.art_txn_insert_region(&txw1, []rune{'v', 'w', 'x', 'y', 'z', '1', '2', '3'}, 999, REGION_H)
	wo.art_txn_commit(&txw0)
	wo.art_txn_commit(&txw1)
	tc_q, _ := wo.query_compile([]rune{'v', 'w', 'x', 'y', 'z', '1', '2'}, 2, .Osa)
	ti0, ti1: wo.Wavefront_Iter
	wo.wavefront_reset(&ti0, &scratch, w0.root, tc_q)
	for { _, has := wo.wavefront_next(&ti0); if !has { break } }
	wo.wavefront_reset(&ti1, &scratch, w1.root, tc_q)
	for { _, has := wo.wavefront_next(&ti1); if !has { break } }
	v_ok := wo.TwoCell_View{permitted_view_p = REGION_P, consult_region_r = REGION_P, hidden_cells = REGION_H, strict_acl = true}
	wo.wavefront_reset(&ti1, &scratch, w1.root, tc_q, 0, 0, &v_ok)
	r_acl, ok_acl := wo.wavefront_emit_match_receipt(99, 0.0, 0.0, causal, &ti1)
	out.twocell_ok = ti0.slabs_verified == 0 && ti1.slabs_verified == 0 &&
		ti1.status == .Refused_Acl && ti1.acl_blocked_nodes == 1 && !ok_acl &&
		r_acl.identity == .Refused_Fail_Closed
	// Re-measure unguarded w1 slab count honestly.
	ti1u: wo.Wavefront_Iter
	wo.wavefront_reset(&ti1u, &scratch, w1.root, tc_q)
	for { _, has := wo.wavefront_next(&ti1u); if !has { break } }
	out.twocell_ok = out.twocell_ok && ti1u.slabs_verified > 0
	if out.twocell_ok { refusals += 1 }
	cases += 1

	// 5. Contested, Refused, +Inf refusal, and NB2-G1 match-compare invariance.
	r_con := wo.wavefront_emit_contested_receipt(7, 12, 5, REGION_P)
	r_ref := wo.wavefront_emit_refused_receipt(8, 12, 3, REGION_P)
	out.contested_ok = r_con.ocellus == .Wavefront_Art && r_con.belnap == .Contested && r_con.identity == .Refused_Fail_Closed
	out.refused_ok = r_ref.ocellus == .Wavefront_Art && r_ref.belnap == .Neither && r_ref.identity == .Refused_Fail_Closed
	if out.contested_ok { refusals += 1 }
	if out.refused_ok { refusals += 1 }

	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	r_inf, ok_inf := wo.wavefront_compare_matches_epistemic(1, 0.0, pos_inf, 2, 1.0, 1.0, causal, 0x55, 4, REGION_P)
	out.inf_refused = !ok_inf && r_inf.identity == .Refused_Fail_Closed
	if out.inf_refused { refusals += 1 }

	p0, op0 := wo.wavefront_compare_matches_epistemic(1, 1.0, 1.0, 2, 1.0, 1.0, causal, 0, 5, REGION_P)
	p1, op1 := wo.wavefront_compare_matches_epistemic(4100, 1.0, 1.0, 4200, 1.0, 1.0, causal, 0, 5, REGION_P)
	out.nb2_perm_ok = op0 && op1 && p0.identity == .Confirmed_Tie && abi.ocellus_epistemic_equal(p0, p1)

	out.all_ok = out.donor_abi_ok && out.osa_ok && out.art_query_ok && out.diff_skipped_ok &&
		out.twocell_ok && out.contested_ok && out.refused_ok && out.inf_refused && out.nb2_perm_ok

	flags := u32(0)
	if out.osa_ok { flags |= EWA_FLAG_OSA_OK }
	if out.art_query_ok { flags |= EWA_FLAG_ART_QUERY_OK }
	if out.twocell_ok { flags |= EWA_FLAG_TWOCELL_OK }
	if out.contested_ok { flags |= EWA_FLAG_CONTESTED_OK }
	if out.refused_ok && out.inf_refused { flags |= EWA_FLAG_REFUSED_OK }
	if out.nb2_perm_ok { flags |= EWA_FLAG_NB2_OK }

	out.mother = ewa_make_mother(flags)
	out.receipt = Ewa_Receipt_64{
		magic_ver           = EWA_MAGIC,
		belnap              = EWA_BELNAP_TRUE if out.all_ok else EWA_BELNAP_FALSE,
		ocellus_kind        = EWA_OCELLUS_KIND,
		ocellus_slots_added = 0,
		donor_receipt_bytes = 64,
		osa_ca_abc          = u32(st_abc.score),
		osa_ca_ac           = u32(st_ac.score),
		matches_emitted     = match_cnt,
		probe_cost_query    = r_match.probe_cost,
		refusals_verified   = refusals,
		acl_blocked_nodes   = ti1.acl_blocked_nodes,
		contested_belnap    = u8(r_con.belnap),
		refused_identity    = u8(r_ref.identity),
		twocell_leak_seen   = 1 if ti1u.slabs_verified > ti0.slabs_verified else 0,
		all_ok              = 1 if out.all_ok else 0,
		w0_slabs_verified   = ti0.slabs_verified,
		w1_slabs_verified   = ti1u.slabs_verified,
		match_digest_u64    = digest,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = ewa_crc32_bytes(raw_r[:60])

	out.state = Ewa_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EWA_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = digest,
		last_digest_hi      = u64(out.receipt.checksum_crc32),
		rng_state           = 0x4557_415F_3230_3236,
	}
	out.snap = [8]u64{
		digest,
		u64(st_abc.score),
		u64(st_ac.score),
		u64(match_cnt),
		u64(r_match.probe_cost),
		u64(out.diff_ops_count),
		u64(ti1u.slabs_verified),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
