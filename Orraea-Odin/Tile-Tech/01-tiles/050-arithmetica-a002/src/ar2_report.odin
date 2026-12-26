package arithmetica_a002

// ============================================================================
// ARITHMETICA-a002 · Cold-H 0x00020500 Pack Export/Verify/Tamper
//                  + AR2-SUMMARY.json (incl. B2 per-fiber, B5 GEMINI traps)
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import bus "../../uni/uni_bus"
import w3  "../../uni/tile_w3_child"

AR2_Cold_Result :: struct {
	ok                        : bool,
	horizon                   : u32,
	envelope_abi              : u32,
	reopen_payload_bytes      : u64,
	reopen_payload_sha_checks : u64,
	max_live_handles          : u32,
	digest_hex                : [64]u8,
}

ar2_export_capsule_pack :: proc(pack_dir: string, boot: ^AR2_Quad_Boot, h_tag: u32, write_extras: bool) -> (res: AR2_Cold_Result) {
	if os.make_directory_all(pack_dir) != nil { return res }
	mother_lo := ar2_get_u32(([^]u8)(&boot.mother)[:64], 0)
	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 30 + h_tag,
		policy_id        = AR2_POLICY_ID,
		lineage_tag      = 0xA820_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = boot.ophione_core_fnv ~ boot.tenaea_core_fnv ~ boot.zenia_core_fnv ~ boot.ar1_pack_fnv,
	}
	wr := w3.w3_cold_write(pack_dir, &boot.mother, &cap_bus, h_tag)
	if !wr.ok { return res }

	if write_extras {
		names := [4]string{
			"ar2_latentia_lcm_cap.bin",
			"ar2_polyphase_fiber_cap.bin",
			"ar2_binomia_d2_cap.bin",
			"ar2_gemini_cert_cap.bin",
		}
		caps := [4]AR2_Capsule_64{
			{magic = 0x4332_5241, version = 1, kind_id = 3, domain_tag = 1, src_org = 3, dst_org = 2, flags = 0b111, modulus_u32 = 257, param_i32 = {3, 4, 0, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 16384, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 2, domain_tag = 2, src_org = 2, dst_org = 3, flags = 0b111, modulus_u32 = 3,   param_i32 = {1, 2, 3, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.ophione_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 2, domain_tag = 4, src_org = 3, dst_org = 2, flags = 0b111, modulus_u32 = 257, param_i32 = {2, 128, 16, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 16384, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 3, domain_tag = 5, src_org = 4, dst_org = 2, flags = 0b111, modulus_u32 = 1024, param_i32 = {0, 1, -6, 11, 3}, mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.zenia_core_fnv},
		}
		for i in 0 ..< 4 {
			c := caps[i]
			ar2_cap_seal(&c)
			if os.write_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), ([^]u8)(&c)[:64]) != nil {
				return res
			}
		}
	}
	res.ok = true; res.horizon = h_tag; res.envelope_abi = wr.envelope_abi; res.digest_hex = wr.digest_hex
	return res
}

ar2_verify_capsule_pack :: proc(pack_dir: string, boot: ^AR2_Quad_Boot, h_tag: u32, check_extras: bool) -> (res: AR2_Cold_Result) {
	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 30 + h_tag,
		policy_id        = AR2_POLICY_ID,
		lineage_tag      = 0xA820_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = boot.ophione_core_fnv ~ boot.tenaea_core_fnv ~ boot.zenia_core_fnv ~ boot.ar1_pack_fnv,
	}
	vr := w3.w3_cold_verify(pack_dir, &boot.mother, &cap_bus, h_tag)
	res.horizon = h_tag; res.envelope_abi = vr.envelope_abi
	res.reopen_payload_bytes = vr.reopen_payload_bytes
	res.reopen_payload_sha_checks = vr.reopen_payload_sha_checks
	res.max_live_handles = vr.max_live_handles
	res.digest_hex = vr.digest_hex
	if !vr.ok || !vr.mother_ok || !vr.capsule_ok { return res }
	if vr.reopen_payload_bytes != 0 || vr.reopen_payload_sha_checks != 0 || vr.max_live_handles != 0 { return res }
	if check_extras {
		mother_lo := ar2_get_u32(([^]u8)(&boot.mother)[:64], 0)
		names := [4]string{
			"ar2_latentia_lcm_cap.bin",
			"ar2_polyphase_fiber_cap.bin",
			"ar2_binomia_d2_cap.bin",
			"ar2_gemini_cert_cap.bin",
		}
		for i in 0 ..< 4 {
			b, e := os.read_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), context.allocator)
			if e != nil || len(b) != 64 { if e == nil { delete(b) }; return res }
			c: AR2_Capsule_64; mem.copy(&c, raw_data(b), 64); delete(b)
			good, _, _ := ar2_cap_verify(&c, mother_lo)
			if !good { return res }
		}
	}
	res.ok = true
	return res
}

ar2_tamper_capsule_pack :: proc(pack_dir: string, boot: ^AR2_Quad_Boot) -> (refused, total: int) {
	total = 3
	cases := [3]struct{fn: string, off: int, xor_v: u8, extras: bool}{
		{"gen_0000.cold_H.bin", 396, 0xFF, false},
		{"ar2_latentia_lcm_cap.bin", 16, 0x55, true},
		{"MANIFEST.active", 24, 0xA5, false},
	}
	for cs in cases {
		p := fmt.tprintf("%s/%s", pack_dir, cs.fn)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) > cs.off {
			orig := d[cs.off]; d[cs.off] = orig ~ cs.xor_v
			if os.write_entire_file(p, d) == nil {
				vr := ar2_verify_capsule_pack(pack_dir, boot, 0, cs.extras)
				if !vr.ok { refused += 1 }
				d[cs.off] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	return refused, total
}

ar2_compute_b2_per_fiber_sample :: proc "contextless" (c_val: u64) -> (stats: [3]AR2_Fiber_Stat, m_fib: int) {
	m_fib = int(c_val)
	seq_b: [96]u8
	pm, _ := ar2_metallic_floor(7, c_val)
	for i in 0 ..< 96 {
		cm, _ := ar2_metallic_floor(8 + u64(i), c_val)
		seq_b[i] = u8(cm - pm); pm = cm
	}
	_, lp, lq, hp, hq := ar2_interval_eye_width_q16(seq_b[0:48])
	mp := lp + hp; mq := lq + hq
	for r in 0 ..< m_fib {
		f_seq: [96]u8
		fl := 0
		pos := r
		for pos < 96 { f_seq[fl] = seq_b[pos]; fl += 1; pos += m_fib }
		tr := fl >> 1
		ho := fl - tr
		hits: i32 = 0
		for j in tr ..< fl {
			idx_t := r + j * m_fib
			f1 := ar2_div_i128_pos(i128(8 + u64(idx_t)) * i128(mp), i128(mq))
			f0 := ar2_div_i128_pos(i128(7 + u64(idx_t)) * i128(mp), i128(mq))
			if u8(1 if f1 > f0 else 0) == f_seq[j] { hits += 1 }
		}
		stats[r] = AR2_Fiber_Stat{train_len_r = i32(tr), heldout_cont_len_r = i32(ho), exact_hits_r = hits}
	}
	return stats, m_fib
}

ar2_write_summary_json :: proc(
	out_dir: string,
	boot: ^AR2_Quad_Boot,
	hashes: [6][64]u8,
	counts: [6]int,
	mother_ok_cnt, b6_corrupt, b1_false_auth, b4_torsion_cnt: int,
) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	total := 0
	for c in counts { total += c }
	trap_on  := ar2_gemini_unit_circle_cert("on_circle_0_1", 0, 1)
	trap_hyp := ar2_gemini_unit_circle_cert("hyperbolic_-6_11", -6, 11)
	trap_cpx := ar2_gemini_unit_circle_cert("complex_u_0_3", 0, 3)

	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"arithmetica-a002-summary-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&sb, "  \"run\": \"arithmetica-a002\",\n")
	fmt.sbprintf(&sb, "  \"attempt\": \"a002\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"behavioral_passing_gates\": 0,\n")
	fmt.sbprintf(&sb, "  \"mother_sha256\": \"%s\",\n", string(boot.mother_sha_hex[:]))
	fmt.sbprintf(&sb, "  \"mother_ok\": %d,\n", mother_ok_cnt)
	fmt.sbprintf(&sb, "  \"total_episodes\": %d,\n", total)
	fmt.sbprintf(&sb, "  \"total_bytes\": %d,\n", total * 64)
	fmt.sbprintf(&sb, "  \"b1_false_auth_total\": %d,\n", b1_false_auth)
	fmt.sbprintf(&sb, "  \"b4_torsion_ambig_flagged\": %d,\n", b4_torsion_cnt)
	fmt.sbprintf(&sb, "  \"b6_lossy_corrupt_writes\": %d,\n", b6_corrupt)
	fmt.sbprintf(&sb, "  \"b2_per_fiber_reference\": {{\n")
	for c_idx in 0 ..< 3 {
		st, mf := ar2_compute_b2_per_fiber_sample(u64(c_idx + 1))
		cname := "Golden_c1" if c_idx == 0 else ("Silver_c2_m2" if c_idx == 1 else "Bronze_c3_m3")
		fmt.sbprintf(&sb, "    \"%s\": [", cname)
		for r in 0 ..< mf {
			cc := "," if r + 1 < mf else ""
			fmt.sbprintf(&sb, "{{\"fiber\": %d, \"train_len_r\": %d, \"heldout_cont_len_r\": %d, \"exact_hits_r\": %d}}%s",
				r, st[r].train_len_r, st[r].heldout_cont_len_r, st[r].exact_hits_r, cc)
		}
		ec := "," if c_idx < 2 else ""
		fmt.sbprintf(&sb, "]%s\n", ec)
	}
	fmt.sbprintf(&sb, "  }},\n")
	fmt.sbprintf(&sb, "  \"b5_gemini_spectral_gate_checks\": [\n")
	traps := [3]AR2_Gemini_Trap{trap_on, trap_hyp, trap_cpx}
	for i in 0 ..< 3 {
		tr := traps[i]
		ec := "," if i < 2 else ""
		fmt.sbprintf(&sb, "    {{\"name\": \"%s\", \"c1\": %d, \"c2\": %d, \"d\": %d, \"disc_ok\": %v, \"pos_ok\": %v, \"neg_ok\": %v, \"bound_ok\": %v, \"authorized\": %v}}%s\n",
			tr.name, tr.c1, tr.c2, tr.d_val, tr.ineq_disc, tr.ineq_pos, tr.ineq_neg, tr.ineq_bound, tr.authorized, ec)
	}
	fmt.sbprintf(&sb, "  ],\n")
	names := [6]string{"b1", "b2", "b3", "b4", "b5", "b6"}
	fmt.sbprintf(&sb, "  \"blocks\": {{\n")
	for i in 0 ..< 6 {
		hx := hashes[i]
		ec := "," if i < 5 else ""
		fmt.sbprintf(&sb, "    \"%s\": {{\"episodes\": %d, \"bytes\": %d, \"sha256\": \"%s\"}}%s\n",
			names[i], counts[i], counts[i] * 64, string(hx[:]), ec)
	}
	fmt.sbprintf(&sb, "  }}\n")
	fmt.sbprintf(&sb, "}}\n")
	txt := strings.to_string(sb)
	return os.write_entire_file(fmt.tprintf("%s/AR2-SUMMARY.json", out_dir), transmute([]u8)txt) == nil
}
