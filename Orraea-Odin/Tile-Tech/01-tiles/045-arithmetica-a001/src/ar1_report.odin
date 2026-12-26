package arithmetica_a001

// ============================================================================
// ARITHMETICA-a001 · Cold-H 0x00020500 Capsule Pack Export, Verify & Tamper
//                  + JSON Summary Writer (AR1-SUMMARY.json)
// Uses read-only uni/tile_w3_child (supports H=0/1/32 cleanly).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import bus "../../uni/uni_bus"
import w3  "../../uni/tile_w3_child"

AR1_Cold_Result :: struct {
	ok                        : bool,
	horizon                   : u32,
	envelope_abi              : u32,
	reopen_payload_bytes      : u64,
	reopen_payload_sha_checks : u64,
	max_live_handles          : u32,
	cold_sha_hex              : [64]u8,
	digest_hex                : [64]u8,
}

ar1_export_capsule_pack :: proc(
	pack_dir: string,
	boot: ^AR1_Triple_Boot,
	h_tag: u32,
	write_extras: bool,
) -> (res: AR1_Cold_Result) {
	if os.make_directory_all(pack_dir) != nil { return res }
	mother_lo := ar1_get_u32(([^]u8)(&boot.mother)[:64], 0)

	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 20 + h_tag,
		policy_id        = AR1_POLICY_ID,
		lineage_tag      = 0xA817_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = boot.ophione_core_fnv ~ boot.tenaea_core_fnv ~ boot.zenia_core_fnv,
	}
	wr := w3.w3_cold_write(pack_dir, &boot.mother, &cap_bus, h_tag)
	if !wr.ok { return res }

	if write_extras {
		names := [4]string{
			"arith_fib_bm257_cap.bin",
			"arith_wheel_210_cap.bin",
			"arith_semiprime_order_cap.bin",
			"arith_zeta_qseed_cap.bin",
		}
		caps := [4]AR1_Capsule_64{
			{magic = 0x4331_5241, version = 1, kind_id = 0, domain_tag = 1, src_org = AR1_ORG_TENAEA,  dst_org = AR1_ORG_OPHIONE, flags = 0b111, modulus_u32 = 257,   param_i32 = {2, 1, 1, 40, 0},     mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4331_5241, version = 1, kind_id = 1, domain_tag = 2, src_org = AR1_ORG_TENAEA,  dst_org = AR1_ORG_OPHIONE, flags = 0b111, modulus_u32 = 210,   param_i32 = {771, 0, 2, 3, 5},    mother_lo_u32 = mother_lo, ep_count = 25600, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4331_5241, version = 1, kind_id = 2, domain_tag = 3, src_org = AR1_ORG_ZENIA,   dst_org = AR1_ORG_TENAEA,  flags = 0b111, modulus_u32 = 35,    param_i32 = {12, 6, 384, 0, 0},   mother_lo_u32 = mother_lo, ep_count = 1024,  core_hash = boot.zenia_core_fnv},
			{magic = 0x4331_5241, version = 1, kind_id = 3, domain_tag = 4, src_org = AR1_ORG_OPHIONE, dst_org = AR1_ORG_TENAEA,  flags = 0b111, modulus_u32 = 65536, param_i32 = {122, 373, 725, 1177, 0}, mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.ophione_core_fnv},
		}
		for i in 0 ..< 4 {
			c := caps[i]
			ar1_cap_seal(&c)
			raw := ([^]u8)(&c)[:64]
			if os.write_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), raw) != nil {
				return res
			}
		}
		cold_b, ce := os.read_entire_file(fmt.tprintf("%s/gen_0000.cold_H.bin", pack_dir), context.allocator)
		if ce == nil {
			res.cold_sha_hex = ar1_hex32(ar1_sha256_bytes(cold_b))
			delete(cold_b)
		}
	}

	res.ok = true
	res.horizon = h_tag
	res.envelope_abi = wr.envelope_abi
	res.digest_hex = wr.digest_hex
	return res
}

ar1_verify_capsule_pack :: proc(pack_dir: string, boot: ^AR1_Triple_Boot, h_tag: u32, check_extras: bool) -> (res: AR1_Cold_Result) {
	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 20 + h_tag,
		policy_id        = AR1_POLICY_ID,
		lineage_tag      = 0xA817_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = boot.ophione_core_fnv ~ boot.tenaea_core_fnv ~ boot.zenia_core_fnv,
	}
	vr := w3.w3_cold_verify(pack_dir, &boot.mother, &cap_bus, h_tag)
	res.horizon = h_tag
	res.envelope_abi = vr.envelope_abi
	res.reopen_payload_bytes = vr.reopen_payload_bytes
	res.reopen_payload_sha_checks = vr.reopen_payload_sha_checks
	res.max_live_handles = vr.max_live_handles
	res.digest_hex = vr.digest_hex
	if !vr.ok || !vr.mother_ok || !vr.capsule_ok { return res }
	if vr.reopen_payload_bytes != 0 || vr.reopen_payload_sha_checks != 0 || vr.max_live_handles != 0 {
		return res
	}
	if check_extras {
		mother_lo := ar1_get_u32(([^]u8)(&boot.mother)[:64], 0)
		names := [4]string{
			"arith_fib_bm257_cap.bin",
			"arith_wheel_210_cap.bin",
			"arith_semiprime_order_cap.bin",
			"arith_zeta_qseed_cap.bin",
		}
		for i in 0 ..< 4 {
			b, e := os.read_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), context.allocator)
			if e != nil || len(b) != 64 {
				if e == nil { delete(b) }
				return res
			}
			c: AR1_Capsule_64
			mem.copy(&c, raw_data(b), 64)
			delete(b)
			good, _, _ := ar1_cap_verify(&c, mother_lo)
			if !good { return res }
		}
	}
	res.ok = true
	return res
}

ar1_tamper_capsule_pack :: proc(pack_dir: string, boot: ^AR1_Triple_Boot) -> (refused: int, total: int) {
	total = 3
	// Case 1: flip byte in gen_0000.cold_H.bin
	{
		p := fmt.tprintf("%s/gen_0000.cold_H.bin", pack_dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) >= 64 {
			orig := d[len(d) >> 1]; d[len(d) >> 1] = orig ~ 0xFF
			if os.write_entire_file(p, d) == nil {
				vr := ar1_verify_capsule_pack(pack_dir, boot, 0, false)
				if !vr.ok { refused += 1 }
				d[len(d) >> 1] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 2: flip byte in arith_fib_bm257_cap.bin
	{
		p := fmt.tprintf("%s/arith_fib_bm257_cap.bin", pack_dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) == 64 {
			orig := d[12]; d[12] = orig ~ 0x55
			if os.write_entire_file(p, d) == nil {
				vr := ar1_verify_capsule_pack(pack_dir, boot, 0, true)
				if !vr.ok { refused += 1 }
				d[12] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 3: flip byte in MANIFEST.active
	{
		p := fmt.tprintf("%s/MANIFEST.active", pack_dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) >= 32 {
			orig := d[24]; d[24] = orig ~ 0xA5
			if os.write_entire_file(p, d) == nil {
				vr := ar1_verify_capsule_pack(pack_dir, boot, 0, false)
				if !vr.ok { refused += 1 }
				d[24] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	return refused, total
}

ar1_write_summary_json :: proc(
	out_dir: string,
	boot: ^AR1_Triple_Boot,
	hashes: [6][64]u8,
	counts: [6]int,
	mother_ok_cnt: int,
	corrupt_writes: int,
	norm_viols_zenia: int,
	qseeds_emitted: int,
) -> bool {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	total := 0
	for c in counts { total += c }
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"arithmetica-a001-summary-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&sb, "  \"run\": \"arithmetica\",\n")
	fmt.sbprintf(&sb, "  \"attempt\": \"arithmetica-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"behavioral_passing_gates\": 0,\n")
	fmt.sbprintf(&sb, "  \"mother_sha256\": \"%s\",\n", string(boot.mother_sha_hex[:]))
	fmt.sbprintf(&sb, "  \"mother_ok\": %d,\n", mother_ok_cnt)
	fmt.sbprintf(&sb, "  \"total_episodes\": %d,\n", total)
	fmt.sbprintf(&sb, "  \"total_bytes\": %d,\n", total * 64)
	fmt.sbprintf(&sb, "  \"corrupt_writes_a6_controls\": %d,\n", corrupt_writes)
	fmt.sbprintf(&sb, "  \"zenia_norm_violations\": %d,\n", norm_viols_zenia)
	fmt.sbprintf(&sb, "  \"qseeds_emitted\": %d,\n", qseeds_emitted)
	fmt.sbprintf(&sb, "  \"triple_boot\": {{\n")
	fmt.sbprintf(&sb, "    \"ophione_r1_cold_sha256\": \"%s\",\n", string(boot.ophione_cold_hex[:]))
	fmt.sbprintf(&sb, "    \"ophione_r1_core_sha256\": \"%s\",\n", string(boot.ophione_core_hex[:]))
	fmt.sbprintf(&sb, "    \"ophione_reopen_bytes\": %d,\n", boot.ophione_reopen_b)
	fmt.sbprintf(&sb, "    \"ophione_reopen_sha_checks\": %d,\n", boot.ophione_reopen_sha)
	fmt.sbprintf(&sb, "    \"ophione_max_handles\": %d,\n", boot.ophione_max_handles)
	fmt.sbprintf(&sb, "    \"tenaea_r1_cold_sha256\": \"%s\",\n", string(boot.tenaea_cold_hex[:]))
	fmt.sbprintf(&sb, "    \"tenaea_r1_core_sha256\": \"%s\",\n", string(boot.tenaea_core_hex[:]))
	fmt.sbprintf(&sb, "    \"tenaea_reopen_bytes\": %d,\n", boot.tenaea_reopen_b)
	fmt.sbprintf(&sb, "    \"tenaea_reopen_sha_checks\": %d,\n", boot.tenaea_reopen_sha)
	fmt.sbprintf(&sb, "    \"tenaea_max_handles\": %d,\n", boot.tenaea_max_handles)
	fmt.sbprintf(&sb, "    \"zenia_r1_cold_sha256\": \"%s\",\n", string(boot.zenia_cold_hex[:]))
	fmt.sbprintf(&sb, "    \"zenia_reopen_bytes\": %d,\n", boot.zenia_reopen_b)
	fmt.sbprintf(&sb, "    \"zenia_reopen_sha_checks\": %d,\n", boot.zenia_reopen_sha)
	fmt.sbprintf(&sb, "    \"zenia_max_handles\": %d\n", boot.zenia_max_handles)
	fmt.sbprintf(&sb, "  }},\n")
	names := [6]string{"a1", "a2", "a3", "a4", "a5", "a6"}
	fmt.sbprintf(&sb, "  \"blocks\": {{\n")
	for i in 0 ..< 6 {
		comma := "," if i < 5 else ""
		hx := hashes[i]
		fmt.sbprintf(&sb, "    \"%s\": {{\"episodes\": %d, \"bytes\": %d, \"sha256\": \"%s\"}}%s\n",
			names[i], counts[i], counts[i] * 64, string(hx[:]), comma)
	}
	fmt.sbprintf(&sb, "  }}\n")
	fmt.sbprintf(&sb, "}}\n")
	txt := strings.to_string(sb)
	return os.write_entire_file(fmt.tprintf("%s/AR1-SUMMARY.json", out_dir), transmute([]u8)txt) == nil
}
