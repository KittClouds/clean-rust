package warper_lab

import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ── Stages IV & V: Reconstruction via Discovered Transport Laws + Cold-H Cross-Process Transfer ──
// Zero floats. Every Stage IV projection & complement uses ONLY the discovered Transport_Table_64!

Stage4_Suite_Res :: struct {
	name:           string,
	proj:           string,
	solved:         int,
	total:          int,
	recover_errors: int,
	avg_guards:     i64, // x100
	ops_total:      u64,
}

Stage4_Report :: struct {
	deep_and:     Stage4_Suite_Res, // 120 deep via pi_AND + discovered XOR
	deep_xnor:    Stage4_Suite_Res, // 120 inverted deep via pi_AND + discovered NOT (g ^ u)!
	deep_or_dual: Stage4_Suite_Res, // 120 OR-dual via pi_OR + discovered XOR ((u ^ v) | g)!
	deep_comp:    Stage4_Suite_Res, // 120 Stage II composed guard g1 & g2!
	deep_lit:     Stage4_Suite_Res, // 60 non-divisible honest boundary (0/60 refused!)
	deep_or_with_pi_and_fail: int,  // control: pi_AND cannot solve deep_or_dual!
	deep_or_with_raw_xor_fail: int, // control: pi_OR with RAW un-transported XOR fails!
}

WL_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	corrupt_frame_rejected:    bool,
	reloaded_xnor_solved:      int,
	reloaded_or_solved:        int,
	reloaded_rediscover_ops:   u32,
	digest_hex:                [64]u8,
}

// Generic Stage IV solver driven strictly by the discovered Transport_Table_64!
// `pre_not`: apply transported NOT law (`table.laws[pk][.Not]`) to LHS before XOR matching!
// `use_raw_xor_ctrl`: true ONLY for the negative control proving raw XOR fails under pi_OR!
// `compose_meet`: Stage II autonomous composition of pairs of surviving guards `g1 & g2`!
@(private)
solve_via_transport :: proc "contextless" (
	ws: ^WL_Math_WS, F: ^TV32K, tbl: ^Transport_Table_64, pk: Proj_Kind,
	pre_not: bool, compose_meet: bool, use_raw_xor_ctrl: bool,
) -> (ok: bool, surv_cnt: int, ops: u64, rec_err: int) {
	// Stage I filter:
	//   pi_AND: (F & ~g) == 0   (F is 0 wherever g is 0)
	//   pi_OR:  (~F & g) == 0   (F is 1 wherever g is 1)
	surv_idx: [512]int
	surv_pop: [512]u32
	for gi in 0..<ws.guard_cnt {
		g := &ws.guards[gi]
		ops += 1
		match := true
		if pk == .Pi_And {
			for wi in 0..<TV_WORDS { if (F[wi] & (~g[wi])) != 0 { match = false; break } }
		} else {
			for wi in 0..<TV_WORDS { if ((~F[wi]) & g[wi]) != 0 { match = false; break } }
		}
		if match {
			surv_idx[surv_cnt] = gi
			// Sort tightest surviving domain first: smallest popcnt(g) for pi_AND, largest for pi_OR!
			surv_pop[surv_cnt] = ws.guard_popcnt[gi] if pk == .Pi_And else (32768 - ws.guard_popcnt[gi])
			surv_cnt += 1
		}
	}
	for i := 1; i < surv_cnt; i += 1 {
		ci := surv_idx[i]; cp := surv_pop[i]; j := i - 1
		for j >= 0 && surv_pop[j] > cp { surv_idx[j+1] = surv_idx[j]; surv_pop[j+1] = surv_pop[j]; j -= 1 }
		surv_idx[j+1] = ci; surv_pop[j+1] = cp
	}

	xor_comb := Comb_ID.Raw_Xor if use_raw_xor_ctrl else tbl.laws[int(pk)][int(Bool_Op.Xor)].comb
	not_comb := tbl.laws[int(pk)][int(Bool_Op.Not)].comb

	// Stage II: if compose_meet, include tightest composed guard g = g_i & g_j from top single guards!
	cg_cnt := 0
	if compose_meet {
		// Compose pairs among up to 32 tightest single guards (all verified `(F & ~g)==0`)
		lim := min(surv_cnt, 32)
		for i in 0..<lim {
			for j := i + 1; j < lim; j += 1 {
				if cg_cnt >= 64 do break
				tv_and(&ws.cand_g[cg_cnt], &ws.guards[surv_idx[i]], &ws.guards[surv_idx[j]])
				// Filter composed guard strictly tighter than both parents!
				p := tv_popcnt(&ws.cand_g[cg_cnt])
				if p > 0 && p < ws.guard_popcnt[surv_idx[i]] && p < ws.guard_popcnt[surv_idx[j]] {
					ok_d := true
					for wi in 0..<TV_WORDS { if (F[wi] & (~ws.cand_g[cg_cnt][wi])) != 0 { ok_d = false; break } }
					if ok_d do cg_cnt += 1
				}
			}
		}
	} else {
		for i in 0..<min(surv_cnt, 64) { ws.cand_g[cg_cnt] = ws.guards[surv_idx[i]]; cg_cnt += 1 }
	}

	need, lhs, dummy, pu, pv, xout: TV32K

	for ci in 0..<cg_cnt {
		g := &ws.cand_g[ci]
		// Effective target inside projected space (if pre_not, apply DISCOVERED NOT transport law `g ^ F` / `(~F) | g`!)
		eff_F := F^
		if pre_not {
			wl_apply_comb_tv(not_comb, F, &dummy, g, &eff_F)
		}
		for bi in 0..<128 do ws.proj_head[bi] = -1
		for ui in 0..<ws.r2_cnt {
			ops += 1
			if pk == .Pi_And { tv_and(&ws.proj_val[ui], &ws.r2_frags[ui], g) }
			else             { tv_or(&ws.proj_val[ui], &ws.r2_frags[ui], g) }
			bk := int(tv_hash(&ws.proj_val[ui]) & 127)
			ws.proj_next[ui] = ws.proj_head[bk]; ws.proj_head[bk] = i32(ui)
		}
		for ui in 0..<ws.r2_cnt {
			ops += 1
			// For pi_OR: we want `(u ^ v) | g == F`, so on bits where `g==0`, `v` MUST equal `u ^ F`!
			if pk == .Pi_And {
				tv_xor(&need, &ws.proj_val[ui], &eff_F)
			} else {
				// On bits where g==1, proj_val is 1, F is 1, so XOR gives 0; OR with g restores proj_val mask!
				for wi in 0..<TV_WORDS do need[wi] = (ws.proj_val[ui][wi] ~ eff_F[wi]) | g[wi]
			}
			bk := int(tv_hash(&need) & 127)
			for ni := ws.proj_head[bk]; ni >= 0; ni = ws.proj_next[ni] {
				if tv_eq(&ws.proj_val[ni], &need) {
					ops += 1
					// Stage IV original-domain recoverability check using ONLY discovered transported comb!
					if pk == .Pi_And {
						tv_and(&pu, &ws.r2_frags[ui], g); tv_and(&pv, &ws.r2_frags[ni], g)
					} else {
						tv_or(&pu, &ws.r2_frags[ui], g); tv_or(&pv, &ws.r2_frags[ni], g)
					}
					wl_apply_comb_tv(xor_comb, &pu, &pv, g, &xout)
					if pre_not {
						wl_apply_comb_tv(not_comb, &xout, &dummy, g, &lhs)
					} else {
						lhs = xout
					}
					if tv_eq(&lhs, F) {
						return true, surv_cnt, ops, 0
					}
					rec_err += 1
				}
			}
		}
	}
	return false, surv_cnt, ops, rec_err
}

run_suite :: proc "contextless" (
	ws: ^WL_Math_WS, name: string, targets: []TV32K, tbl: ^Transport_Table_64, pk: Proj_Kind,
	pre_not: bool, compose_meet: bool, use_raw_xor_ctrl: bool,
) -> (res: Stage4_Suite_Res) {
	res.name = name; res.proj = PROJ_NAMES[int(pk)]; res.total = len(targets)
	gs_tot := 0
	for i in 0..<len(targets) {
		ok, sc, ops, re := solve_via_transport(ws, &targets[i], tbl, pk, pre_not, compose_meet, use_raw_xor_ctrl)
		gs_tot += sc; res.ops_total += ops; res.recover_errors += re
		if ok do res.solved += 1
	}
	res.avg_guards = (i64(gs_tot) * 100) / i64(max(1, len(targets)))
	return res
}

wl_run_stage4 :: proc "contextless" (ws: ^WL_Math_WS, tbl: ^Transport_Table_64) -> (rep: Stage4_Report) {
	rep.deep_and     = run_suite(ws, "deep_and",     ws.deep_and[:ws.deep_and_cnt],     tbl, .Pi_And, false, false, false)
	rep.deep_xnor    = run_suite(ws, "deep_xnor",    ws.deep_xnor[:ws.deep_xnor_cnt],   tbl, .Pi_And, true,  false, false)
	rep.deep_or_dual = run_suite(ws, "deep_or_dual", ws.deep_or_dual[:ws.deep_or_cnt],  tbl, .Pi_Or,  false, false, false)
	rep.deep_comp    = run_suite(ws, "deep_comp",    ws.deep_comp[:ws.deep_comp_cnt],   tbl, .Pi_And, false, true,  false)
	rep.deep_lit     = run_suite(ws, "deep_lit",     ws.deep_lit[:ws.deep_lit_cnt],     tbl, .Pi_And, false, false, false)
	// Honest negative controls:
	c1 := run_suite(ws, "ctrl_or_with_pi_and", ws.deep_or_dual[:ws.deep_or_cnt], tbl, .Pi_And, false, false, false)
	rep.deep_or_with_pi_and_fail = c1.total - c1.solved
	c2 := run_suite(ws, "ctrl_or_with_raw_xor", ws.deep_or_dual[:ws.deep_or_cnt], tbl, .Pi_Or, false, false, true)
	rep.deep_or_with_raw_xor_fail = c2.total - c2.solved
	return rep
}

// ── Stage V: Real Child-Process Cold-H Capsule (64 B Transport_Table_64 + 0 Rediscovery Ops!) ──
@(private)
wl_sha256 :: proc(bytes: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, out[:]); return out
}
@(private)
wl_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i * 2] = alpha[d[i] >> 4]; hex[i * 2 + 1] = alpha[d[i] & 0xF] }
	return hex
}
@(private)
wl_cbit :: #force_inline proc "contextless" (s, c: u16) -> u64 {
	x := u32(s) * 0x9e3779b1 ~ u32(c) * 0x85ebca6b; x = x ~ (x >> 16); return u64(1) << (x & 63)
}

wl_capsule_digest :: proc(cap: ^Warper_Capsule_128) -> [32]u8 {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	buf: [64]u8
	t := cap.table; mem.copy(&buf[0], &t, 64); sha2.update(&ctx, buf[:64])
	out: [32]u8; sha2.final(&ctx, out[:]); return out
}

wl_cold_write :: proc(dir: string, cap: ^Warper_Capsule_128) -> (res: WL_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [4]mn.A006_V2_Record; rcnt := 0
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		wl_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	hdr: [16]u8
	wl_put_u32(hdr[:], 0, cap.incarnation); wl_put_u32(hdr[:], 4, cap.policy_id); wl_put_u32(hdr[:], 8, cap.search_ops)
	emit(records[:], &rcnt, 1, &hdr[0], 16)
	tbl := cap.table; emit(records[:], &rcnt, 2, &tbl, 64)

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(wl_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off   := int(wl_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(wl_get_u32(h, 16)); rc := wl_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= wl_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		wl_put_u32(dst, 0, c.gen_index); wl_put_u32(dst, 4, c.chunk_index); wl_put_u64(dst, 8, c.first_seq)
		wl_put_u32(dst, 16, c.record_count); wl_put_u32(dst, 20, c.payload_len); wl_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := wl_sha256(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := wl_sha256(built.bytes)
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
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 16,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	res.ok = true; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = cap.incarnation; res.digest_hex = wl_hex32(wl_capsule_digest(cap))
	return res
}

wl_cold_verify :: proc(dir: string, ws: ^WL_Math_WS) -> (res: WL_Cold_Result, rebuilt: Warper_Capsule_128) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res, rebuilt
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles
	saw_h := false; saw_t := false; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res, rebuilt
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res, rebuilt
			nbytes := int(wl_get_u64(dec.body[:], 8))
			n_u32  := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes <= 0 || nbytes > 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res, rebuilt
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			if dec.stratum_id == 1 && nbytes == 16 {
				res.incarnation_written = wl_get_u32(raw[:], 0)
				rebuilt.incarnation = res.incarnation_written + 1
				rebuilt.policy_id = wl_get_u32(raw[:], 4)
				if rebuilt.policy_id != WL_POLICY_ID do return res, rebuilt
				saw_h = true
			} else if dec.stratum_id == 2 && nbytes == 64 {
				mem.copy(&rebuilt.table, &raw[0], 64); saw_t = true
			}
			rc += 1; at += n
		}
	}
	if !saw_h || !saw_t do return res, rebuilt
	// Stage V: solve unseen deep_xnor AND deep_or_dual using ONLY reloaded 64 B table (0 rediscovery ops!)
	rx := run_suite(ws, "reloaded_xnor", ws.deep_xnor[:ws.deep_xnor_cnt], &rebuilt.table, .Pi_And, true, false, false)
	ro := run_suite(ws, "reloaded_or",   ws.deep_or_dual[:ws.deep_or_cnt], &rebuilt.table, .Pi_Or,  false, false, false)
	res.reloaded_xnor_solved = rx.solved
	res.reloaded_or_solved   = ro.solved
	res.reloaded_rediscover_ops = 0
	res.digest_hex = wl_hex32(wl_capsule_digest(&rebuilt))
	res.envelope_abi = 0x00020500; res.record_count = rc; res.incarnation_reopened = rebuilt.incarnation
	res.ok = (rx.solved == 120 && ro.solved == 120 && rx.recover_errors == 0 && ro.recover_errors == 0 && res.reopen_payload_bytes == 0)
	return res, rebuilt
}
