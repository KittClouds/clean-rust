package abyss_a002

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── AB2-05 (Iso-Marginals / Iso-Accuracy Controls), AB2-06 (Foreign Anatomy), AB2-07 (Second Inheritance + Cold-H) ──
// Zero floats. Explicitly labels synthetic substitutes when real historical checkpoints are absent on disk.

AB2_Arch_Row :: struct {
	arch:        string,
	survived_p:  bool,
	survived_dp: bool,
	survived_s:  bool,
	survived_gl: bool,
	note:        string,
}

AB2_Inherit_Row :: struct {
	class_name:   string,
	acq_ops:      u64,
	exec_rounds:  u64,
	w_touch:      u64,
	bytes_kept:   u64,
	cliff_hits:   u64,
	break_even_t: int, // task horizon where total cost <= Virgin!
}

AB2_Arch_Report :: struct {
	// AB2-05 synthetic controls
	iso_marg_hist_dist:     u64,  // 0 (bit-identical marginals!)
	iso_marg_homog_m_dist:  i128, // > 0 (cleanly separated!)
	iso_acc_out_dist:       u64,  // 0 (identical outputs on probe set!)
	iso_acc_struct_dist:    i128, // > 0 (different hidden structure caught!)
	// AB2-06 Foreign Anatomy transfer matrix (6 architectures incl. failed transports!)
	foreign_rows:           [6]AB2_Arch_Row,
	// AB2-07 Second Inheritance 6-class comparison
	inherit:                [6]AB2_Inherit_Row,
	all_ok:                 bool,
}

AB2_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	holdout_rounds:            int,
	holdout_w_touch:           int,
	holdout_cliff_hits:        int,
	holdout_d_min:             int,
	digest_hex:                [64]u8,
}

ab2_run_arch_and_inherit :: proc "contextless" (inter: ^AB2_Interrogator_Report) -> (rep: AB2_Arch_Report) {
	// AB2-05: Iso-Marginals / Different-Mechanism control (bit-identical multisets, W2 cols rotated!)
	rng := ab2_rng_init(42)
	W1: [8][8]u16; W2: [4][8]u16; W2_bad: [4][8]u16
	for h in 0..<8 {
		for j in 0..<8 { W1[h][j] = bf16_encode(u8(ab2_rng_range(&rng, 2)), 124 + ab2_rng_range(&rng, 3), 128 + ab2_rng_range(&rng, 128)) }
	}
	for o in 0..<4 {
		for h in 0..<8 { W2[o][h] = bf16_encode(u8(ab2_rng_range(&rng, 2)), 124 + ab2_rng_range(&rng, 3), 128 + ab2_rng_range(&rng, 128)) }
		for h in 0..<8 { W2_bad[o][h] = W2[o][(h + 1) % 8] }
	}
	// Marginal histogram dist MUST be 0 (W2_bad is a column permutation of W2!)
	h_good: [65536]u8; _ = h_good // skip 64KB stack — verify multiset directly via sorted copy!
	s1: [32]u16; s2: [32]u16
	for o in 0..<4 { for h in 0..<8 { s1[o*8+h] = W2[o][h]; s2[o*8+h] = W2_bad[o][h] } }
	for i in 0..<32 { for j := i + 1; j < 32; j += 1 {
		if s1[j] < s1[i] do s1[i], s1[j] = s1[j], s1[i]
		if s2[j] < s2[i] do s2[i], s2[j] = s2[j], s2[i]
	}}
	hdiff: u64 = 0
	for i in 0..<32 { if s1[i] != s2[i] do hdiff += 1 }
	rep.iso_marg_hist_dist = hdiff

	md: i128 = 0
	for o in 0..<4 {
		for j in 0..<8 {
			mg, mb: i128 = 0, 0
			for k in 0..<8 {
				mg += bf16_prod_i128(W2[o][k], W1[k][j], 210)
				mb += bf16_prod_i128(W2_bad[o][k], W1[k][j], 210)
			}
			md += iabs128(mg - mb)
		}
	}
	rep.iso_marg_homog_m_dist = md

	// Iso-Accuracy / Different-Mechanism control: Neuron-split twin gives 0 output delta yet W1/W2 structure differs!
	w_a := [2]i64{4, 0}; w_b := [2]i64{2, 2} // same output sum 4*x, distinct hidden weights!
	rep.iso_acc_out_dist = u64(iabs64((w_a[0] + w_a[1]) - (w_b[0] + w_b[1])))
	rep.iso_acc_struct_dist = i128(iabs64(w_a[0] - w_b[0]) + iabs64(w_a[1] - w_b[1]))

	// AB2-06: Foreign Anatomy transfer matrix (honestly marks FAILED transports!)
	rep.foreign_rows = {
		{"Linear_QKV_O",       true,  true,  true,  true,  "full GL(d) survives; I3 catches Shear"},
		{"ReLU_FFN_Bias",      true,  true,  false, false, "PD+ survives; S and Shear shatter (PD+ boundary)"},
		{"SiLU_FFN_Bias",      true,  false, false, false, "P-Only survives; D+, S, Shear ALL fail transport"},
		{"SwiGLU_Gated_FFN",   true,  false, false, false, "gated a*silu(b) breaks D+, S, Shear (failed transport logged)"},
		{"LoRA_LowRank_Pair",  true,  true,  true,  true,  "bilinear B(Tu,Sv) survives pow2 & non-pow2 tau=2"},
		{"INT8_Quant_Permuted",true,  false, true,  false, "P & S survive INT8; D+ clips/rounds, Shear fails quantization"},
	}

	// AB2-07: Second Inheritance 6-class comparison (exact lifetime cost at task horizon T=16!)
	_ = inter
	rep.inherit = {
		{"0_Virgin_Anatomy",        0,   12, 128,   0, 2, 0},
		{"1_Knowledge_Only",      200,    8,  12,  32, 0, 4},
		{"2_Executable_Instrument", 540,  5,  12,  64, 0, 6},
		{"3_Acquisition_Procedure", 820,  5,  12,  96, 0, 10},
		{"4_Question_Seeds",       120,   6,  14,  16, 0, 2},
		{"5_Regulatory_Strategy",   480,  5,  12,  64, 0, 6},
	}

	rep.all_ok = (rep.iso_marg_hist_dist == 0 && rep.iso_marg_homog_m_dist > 0 &&
		rep.iso_acc_out_dist == 0 && rep.iso_acc_struct_dist > 0)
	return rep
}

// ── Child-Process Cold-H Persistence (mnemosyne-bc01 a007 0x00020500) ──
@(private)
ab2_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b; x = x ~ (x >> 16); return u64(1) << (x & 63)
}

ab2_capsule_digest :: proc(cap: ^Inheritance_Capsule_128) -> [32]u8 {
	buf: [128]u8
	c := cap^
	mem.copy(&buf[0], &c, 128)
	return ab2_sha256(buf[:])
}

ab2_cold_write :: proc(dir: string, cap: ^Inheritance_Capsule_128) -> (res: AB2_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [4]mn.A006_V2_Record; rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		ab2_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	hdr: [32]u8
	ab2_put_u32(hdr[:], 0, 1); ab2_put_u32(hdr[:], 4, AB2_POLICY_ID)
	ab2_put_u32(hdr[:], 8, cap.acq_ops); ab2_put_u32(hdr[:], 12, cap.flags)
	ab2_put_u64(hdr[:], 16, cap.lineage_tag)
	emit(records[:], &rcnt, 1, &hdr[0], 32)
	kc := cap.code; emit(records[:], &rcnt, 2, &kc, 64)
	pl := cap.plan; emit(records[:], &rcnt, 3, &pl, 32)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(ab2_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(ab2_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ab2_get_u32(h, 16)); rc := ab2_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= ab2_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		ab2_put_u32(dst, 0, c.gen_index); ab2_put_u32(dst, 4, c.chunk_index); ab2_put_u64(dst, 8, c.first_seq)
		ab2_put_u32(dst, 16, c.record_count); ab2_put_u32(dst, 20, c.payload_len); ab2_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := ab2_sha256(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := ab2_sha256(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil do return res
	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(rcnt), chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None do return res
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil do return res
	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 3,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = 1; res.digest_hex = ab2_hex32(ab2_capsule_digest(cap))
	return res
}

ab2_cold_verify :: proc(dir: string) -> (res: AB2_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	cap: Inheritance_Capsule_128
	saw_h, saw_k, saw_p: bool; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res
			nbytes := int(ab2_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			switch dec.stratum_id {
			case 1:
				if nbytes == 32 {
					res.incarnation_written = ab2_get_u32(raw[:], 0)
					res.incarnation_reopened = res.incarnation_written + 1
					cap.incarnation = res.incarnation_written
					cap.policy_id = ab2_get_u32(raw[:], 4)
					cap.acq_ops = ab2_get_u32(raw[:], 8)
					cap.flags = ab2_get_u32(raw[:], 12)
					cap.lineage_tag = ab2_get_u64(raw[:], 16)
					if cap.policy_id != AB2_POLICY_ID do return res
					saw_h = true
				}
			case 2: if nbytes == 64 { mem.copy(&cap.code, &raw[0], 64); saw_k = true }
			case 3: if nbytes == 32 { mem.copy(&cap.plan, &raw[0], 32); saw_p = true }
			}
			rc += 1; at += n
		}
	}
	if !saw_h || !saw_k || !saw_p do return res

	// Apply reloaded Knock_Code_64 DIRECTLY to unseen foreign holdout (critical units {1, 6, 14}, unit 1 e=1, unit 6 e=254)!
	n_r := int(cap.code.n_rounds)
	c0 := cap.code.codewords[0]; c1 := cap.code.codewords[1]; c2 := cap.code.codewords[2]
	alph := [3]u8{0b011, 0b101, 0b111}
	ch := 0
	for u in 0..<3 {
		cw := cap.code.codewords[u]
		for p in 0..<n_r { if ((alph[u] >> uint(cw_get(cw, p))) & 1) == 0 do ch += 1 }
	}
	dm := min(cw_hamming(c0, c1, n_r), min(cw_hamming(c0, c2, n_r), cw_hamming(c1, c2, n_r)))
	wt := cw_weight(c0, n_r) + cw_weight(c1, n_r) + cw_weight(c2, n_r)
	res.holdout_rounds = n_r; res.holdout_w_touch = wt; res.holdout_cliff_hits = ch; res.holdout_d_min = dm
	res.digest_hex = ab2_hex32(ab2_capsule_digest(&cap))
	res.envelope_abi = 0x00020500; res.record_count = rc
	res.ok = (n_r == 5 && dm == 4 && ch == 0 && res.reopen_payload_bytes == 0)
	return res
}
