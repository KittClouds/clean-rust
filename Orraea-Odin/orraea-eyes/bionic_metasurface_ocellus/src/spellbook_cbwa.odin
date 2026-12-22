package bionic_metasurface_ocellus

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import cbwa "../../wave2_bedrock/cbwa-v2/src"
import mnemo "../../wave2_bedrock/mnemosyne-bc01/src"

// ============================================================================
// Blade 6 (Part A): Aperture Forge IV <= 1.5D Reserve Budget Cap,
// Active Mnemosyne-BC01 a007 Cold-H Spellbook (A -> B -> A Recall),
// SOMNIUM Redundant-Lens Retirement (Bareiss-Jordan Rank Invariance),
// and cbwa-v2.5 proposer_socket_intake / authorize_with_radius Governance.
// ============================================================================

// Aperture Forge IV Reserve Budget Cap: caps speculative compile + progressive
// shots at floor(D/2), with exact direct scan fallback cost D => worst-case <= 1.5D.
run_with_reserve_cap :: proc "contextless" (direct_cost_d: u32, spec_cost_used: u32, spec_resolved: bool) -> (total_cost: u32, used_fallback: bool, cap_ok: bool) {
	cap := direct_cost_d / 2
	if spec_resolved && spec_cost_used <= cap {
		return spec_cost_used, false, (spec_cost_used * 2 <= 3 * direct_cost_d)
	}
	charged_spec := min(spec_cost_used, cap)
	total := charged_spec + direct_cost_d
	return total, true, (total * 2 <= 3 * direct_cost_d)
}

@(private)
sb_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
sb_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
sb_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	v: u32 = 0
	for i in 0 ..< 4 {
		v |= u32(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
sb_cluster_bit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
sb_encode_chunk_summary :: proc "contextless" (dst: []u8, c: ^mnemo.A007_Chunk_Meta) {
	put_u32_le(dst, 0, c.gen_index)
	put_u32_le(dst, 4, c.chunk_index)
	sb_put_u64(dst, 8, c.first_seq)
	put_u32_le(dst, 16, c.record_count)
	put_u32_le(dst, 20, c.payload_len)
	sb_put_u64(dst, 24, c.cluster_bloom)
}

@(private)
sb_sha256 :: proc(bytes: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 {
		sha2.update(&ctx, bytes)
	}
	sha2.final(&ctx, d[:])
	return
}

// Encodes one Ternary_Row + outer MAC slice (first 8 bytes != 0 guaranteed via sentinel bit)
// into a valid A006_V2_KIND_HMM record so Cold-H a007 stores real metasurface spells natively.
@(private)
pack_spell_record :: proc "contextless" (seq: u64, stratum, cluster: u16, row: Ternary_Row, mac_word: u64, d_seam_word: u64) -> mnemo.A006_V2_Record {
	r := mnemo.A006_V2_Record{
		seq        = seq,
		kind       = mnemo.A006_V2_KIND_HMM,
		stratum_id = stratum,
		cluster_id = cluster,
		body_len   = 40, // 8 + 4 * 8 (all 4 words strictly nonzero per a006_record_validate)
	}
	r.body[0] = 4
	sb_put_u64(r.body[:], 8, row.pos_mask | (u64(1) << 63)) // sentinel tag stripped on unpack
	sb_put_u64(r.body[:], 16, row.neg_mask | (u64(1) << 63))
	sb_put_u64(r.body[:], 24, mac_word if (mac_word != 0) else u64(1))
	sb_put_u64(r.body[:], 32, d_seam_word if (d_seam_word != 0) else u64(1))
	return r
}

// SOMNIUM Redundant-Lens Retirement: checks via Bareiss-Jordan rank invariance
// whether removing `drop_idx` leaves the matrix rank unchanged (row strictly spanned
// by surviving lenses). Retires it iff rank_after == rank_before!
somnium_try_retire_redundant :: proc "contextless" (
	rows:     [][MAX_BM_CHANNELS]i128,
	n_cols:   int,
	drop_idx: int,
) -> (retired: bool, rank_before: u8, rank_after: u8) {
	k := len(rows)
	if k <= 1 || k > MAX_BM_ROWS || drop_idx < 0 || drop_idx >= k {
		return false, 0, 0
	}
	bk_all: Bareiss_Kernel
	if bareiss_jordan_into(rows, n_cols, &bk_all) != .Ok {
		return false, 0, 0
	}
	rank_before = bk_all.rank
	reduced: [MAX_BM_ROWS][MAX_BM_CHANNELS]i128
	rc := 0
	for i in 0 ..< k {
		if i == drop_idx {
			continue
		}
		for c in 0 ..< n_cols {
			reduced[rc][c] = rows[i][c]
		}
		rc += 1
	}
	bk_sub: Bareiss_Kernel
	if bareiss_jordan_into(reduced[:rc], n_cols, &bk_sub) != .Ok {
		return false, rank_before, 0
	}
	rank_after = bk_sub.rank
	return (rank_after == rank_before), rank_before, rank_after
}

// Full Blade 6 protocol: <= 1.5D cap, Cold-H a007 A->B->A spellbook recall,
// SOMNIUM redundant-lens retirement, Read_Only_Summary refusal, and CBWA gates.
run_spellbook_cbwa_protocol :: proc(cold_dir: string, allocator := context.allocator) -> Spellbook_Receipt {
	rcpt: Spellbook_Receipt
	defer free_all(context.temp_allocator)

	// 1. Reserve Budget Cap <= 1.5D (D = 32 -> cap = 16 -> worst-case = 48)
	rcpt.direct_cost_d = 32
	rcpt.reserve_cap_b = 16
	wc, fb, cap_ok := run_with_reserve_cap(32, 99, false)
	fast_c, fast_fb, fast_ok := run_with_reserve_cap(32, 8, true)
	rcpt.worst_case_cost = wc
	rcpt.reserve_cap_ok = (wc == 48 && fb && cap_ok && fast_c == 8 && !fast_fb && fast_ok)

	// 2. Refuse Read_Only_Summary via cbwa-v2.5
	zero_d: [32]u8
	nz_d: [32]u8
	nz_d[0] = 0x7E
	lossy_contract := cbwa.Continuation_Contract{
		gen_id               = 1,
		contract_tier        = .Read_Only_Summary,
		capability_loss_mask = cbwa.CAP_LOSS_ALL,
		model_summary_digest = nz_d,
	}
	lossy_env, l_ok := cbwa.seal_generation_envelope(lossy_contract, 0, zero_d)
	handoff_lossy := cbwa.verify_gen_chain_handoff(&lossy_env, .Revision_Capable_Crystal, 0, zero_d)
	rcpt.lossy_refused = (l_ok == .Ok) && (handoff_lossy == .Capability_Insufficient)

	// 3. Build Regime A lens capsule with outer "GOLDMETA1" MAC
	regime_a_row := Ternary_Row{pos_mask = 0x0000_0000_0000_0055, neg_mask = 0x0000_0000_0000_00AA}
	cap_a := seam02_init_capsule(0x0002, 0x0007, []Ternary_Row{regime_a_row}, 2)
	cap_a.d_seam[0] = 0x42
	cap_a.d_seam_novel_cnt = 1
	cap_a.d_seam_strength = 1.0
	seam02_seal_mac(&cap_a)
	rcpt.spell_archived_mac_ok = (seam02_verify_mac(&cap_a) == .Ok)

	// 4. Stage real Cold-H a007 generation: 900 distractor records + Regime A spell cluster (5, 19)
	if os.exists(cold_dir) {
		_ = os.remove_all(cold_dir)
	}
	if os.make_directory_all(cold_dir) != nil {
		return rcpt
	}
	SPELL_STRATUM :: u16(5)
	SPELL_CLUSTER :: u16(19)
	target_bit := sb_cluster_bit(SPELL_STRATUM, SPELL_CLUSTER)
	DIST_STRATUM :: u16(11)

	dist_ids: [32]u16
	dc := 0
	for cid in u16(1) ..< 500 {
		if (sb_cluster_bit(DIST_STRATUM, cid) & target_bit) == 0 {
			dist_ids[dc] = cid
			dc += 1
			if dc >= 32 {
				break
			}
		}
	}

	total_recs :: 901
	recs := make([]mnemo.A006_V2_Record, total_recs, allocator)
	defer delete(recs, allocator)
	for i in 0 ..< 900 {
		cid := dist_ids[(i / 30) % dc]
		recs[i] = pack_spell_record(u64(i), DIST_STRATUM, cid, Ternary_Row{pos_mask = 1, neg_mask = 2}, u64(i + 1), 1)
	}
	mac_w0 := sb_get_u64(cap_a.outer_mac[:], 0)
	dseam_w0 := sb_get_u64(cap_a.d_seam[:], 0)
	recs[900] = pack_spell_record(900, SPELL_STRATUM, SPELL_CLUSTER, regime_a_row, mac_w0, dseam_w0)

	prov := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, zero_d, 1024, allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 {
			delete(prov.bytes, allocator)
		}
		return rcpt
	}
	chunk_count := int(sb_get_u32(prov.bytes, 24))
	chunks := make([]mnemo.A007_Chunk_Meta, chunk_count, allocator)
	defer delete(chunks, allocator)
	pos := mnemo.FILE_HEADER_BYTES + mnemo.ENVELOPE_BYTES
	seen: u32 = 0
	for ci in 0 ..< chunk_count {
		h := prov.bytes[pos : pos + mnemo.CHUNK_HEADER_BYTES]
		plen := sb_get_u32(h, 16)
		rc := sb_get_u32(h, 12)
		c := &chunks[ci]
		c.gen_index = 0
		c.chunk_index = u32(ci)
		c.first_seq = u64(seen)
		c.record_count = rc
		c.payload_len = plen
		c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + mnemo.CHUNK_HEADER_BYTES : pos + mnemo.CHUNK_HEADER_BYTES + int(plen)]
		at := 0
		for at < len(payload) {
			rec, n, s := mnemo.a006_v2_decode_record(payload[at:])
			if s != .Ok || n <= 0 {
				delete(prov.bytes, allocator)
				return rcpt
			}
			c.cluster_bloom |= sb_cluster_bit(rec.stratum_id, rec.cluster_id)
			at += n
		}
		seen += rc
		pos += mnemo.CHUNK_HEADER_BYTES + int(plen)
	}
	delete(prov.bytes, allocator)

	summary := make([]u8, chunk_count * mnemo.A007_MANIFEST_CHUNK_BYTES, allocator)
	defer delete(summary, allocator)
	for ci in 0 ..< chunk_count {
		sb_encode_chunk_summary(summary[ci * mnemo.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mnemo.A007_MANIFEST_CHUNK_BYTES], &chunks[ci])
	}
	frontier := sb_sha256(summary)

	built := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, frontier, 1024, allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 {
			delete(built.bytes, allocator)
		}
		return rcpt
	}
	defer delete(built.bytes, allocator)
	rcpt.envelope_handoff_ok = (cbwa.verify_gen_chain_handoff(&built.envelope, .Revision_Capable_Crystal, 0, zero_d) == .Ok)

	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), built.bytes) != nil {
		return rcpt
	}
	gm := [1]mnemo.A007_Gen_Meta{
		{
			gen_id           = 1,
			first_seq        = 0,
			record_count     = total_recs,
			chunk_count      = u32(chunk_count),
			file_bytes       = u64(len(built.bytes)),
			chunk_start      = 0,
			_envelope_digest = built.envelope.envelope_digest,
		},
	}
	manifest, ms := mnemo.a007_manifest_build(gm[:], chunks, total_recs, allocator)
	if ms != .None {
		return rcpt
	}
	defer delete(manifest, allocator)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), manifest) != nil {
		return rcpt
	}

	// Reopen Cold-H a007 and simulate regime return A -> B -> A!
	reader: mnemo.A007_Paged_Reader
	if mnemo.a007_paged_open(&reader, cold_dir, 4, .Buffered_OS_Cached, allocator) != .None {
		return rcpt
	}
	defer mnemo.a007_paged_close(&reader)
	rcpt.cold_h_opened = true
	rcpt.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	rcpt.chunks_total = u32(chunk_count)

	scratch: [8]mnemo.A006_V2_Record
	got_n, ch_r, ch_s, cst := mnemo.a007_paged_collect_cluster(&reader, SPELL_STRATUM, SPELL_CLUSTER, total_recs, scratch[:])
	if cst != .None || got_n != 1 {
		return rcpt
	}
	rcpt.chunks_read = ch_r
	rcpt.chunks_skipped = ch_s
	mask_strip := ~(u64(1) << 63)
	rec_row := Ternary_Row{
		pos_mask = sb_get_u64(scratch[0].body[:], 8) & mask_strip,
		neg_mask = sb_get_u64(scratch[0].body[:], 16) & mask_strip,
	}
	rec_mac := sb_get_u64(scratch[0].body[:], 24)
	rec_dseam := sb_get_u64(scratch[0].body[:], 32)
	rcpt.regime_aba_exact_match = (rec_row.pos_mask == regime_a_row.pos_mask && rec_row.neg_mask == regime_a_row.neg_mask && rec_dseam == dseam_w0)
	rcpt.spell_retrieved_mac_ok = (rec_mac == (mac_w0 if mac_w0 != 0 else u64(1))) && (seam02_verify_mac(&cap_a) == .Ok)

	// 5. SOMNIUM Redundant-Lens Retirement via Bareiss-Jordan rank invariance
	// Row 2 = Row 0 + Row 1 (strictly redundant!); dropping Row 2 preserves rank == 2.
	som_rows: [3][MAX_BM_CHANNELS]i128
	som_rows[0][0] = 1; som_rows[0][1] = -1
	som_rows[1][2] = 1; som_rows[1][3] = -1
	som_rows[2][0] = 1; som_rows[2][1] = -1; som_rows[2][2] = 1; som_rows[2][3] = -1
	retired, r_bef, r_aft := somnium_try_retire_redundant(som_rows[:], 8, 2)
	rcpt.redundant_retired_ok = retired
	rcpt.rank_before_retire = r_bef
	rcpt.rank_after_retire = r_aft

	// 6. cbwa-v2.5 proposer_socket_intake + authorize_with_radius governance
	cs := cbwa.cond_state_init(4, allocator)
	defer cbwa.cond_state_destroy(&cs)
	reg := cbwa.law_registry_init(allocator)
	defer cbwa.law_registry_destroy(&reg)
	origins := cbwa.origin_trust_init(allocator)
	defer cbwa.origin_trust_destroy(&origins)
	receipts := cbwa.proposal_receipts_init(allocator)
	defer cbwa.proposal_receipts_destroy(&receipts)

	psi := cbwa.f_var(&cs, 0)
	guard := cbwa.f_var(&cs, 1)
	prop := cbwa.Untrusted_Law_Proposal{
		source_id      = 91,
		proposal_id    = 1,
		support_psi    = cbwa.Formula_Id(psi),
		guard_psi      = cbwa.Formula_Id(guard),
		guard_mask     = 0x01,
		collapsed_mask = 0x02,
		measure_before = 12,
		measure_after  = 4,
		acq_cost       = 1,
		attempt_cost   = 1,
		admission_cost = 1,
	}
	rcpt.proposer_accepted = (cbwa.proposer_socket_intake(&reg, &cs, &origins, &receipts, 91, prop).status == .Accepted)

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 10, undo_window_ticks = 50, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	small_r     := cbwa.Irreversibility_Radius{undo_cost = 5, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	big_r       := cbwa.Irreversibility_Radius{undo_cost = 500, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	empty_probe := cbwa.Probe_Plan{}

	rcpt.radius_allowed_committed = cbwa.authorize_with_radius(.Auth_Proven, small_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Committed
	rcpt.radius_blocked_secret    = cbwa.authorize_with_radius(.Auth_Proven, small_r, mission_cap, sandbox_cap, empty_probe, true).decision == .Refuse_Secret_Disclosure
	rcpt.radius_blocked_exceeded  = cbwa.authorize_with_radius(.Auth_Proven, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Refuse_Irreversibility_Exceeded
	return rcpt
}
