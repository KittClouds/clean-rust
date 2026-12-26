package arithmetica_a003

// ARITHMETICA-a003 · Cold-H 0x00020500 Pack Export/Verify/Tamper

import "core:fmt"
import "core:mem"
import "core:os"
import bus "../../uni/uni_bus"
import w3  "../../uni/tile_w3_child"

A3_Cold_Result :: struct {
	ok                        : bool,
	horizon                   : u32,
	envelope_abi              : u32,
	reopen_payload_bytes      : u64,
	reopen_payload_sha_checks : u64,
	max_live_handles          : u32,
	digest_hex                : [64]u8,
}

a3_export_capsule_pack :: proc(pack_dir: string, boot: ^A3_Quad_Boot, h_tag: u32, write_extras: bool) -> (res: A3_Cold_Result) {
	if os.make_directory_all(pack_dir) != nil { return res }
	mother_lo := a3_get_u32(([^]u8)(&boot.mother)[:64], 0)
	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 30 + h_tag,
		policy_id        = A3_POLICY_ID,
		lineage_tag      = 0xA830_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = boot.ophione_core_fnv ~ boot.tenaea_core_fnv ~ boot.zenia_core_fnv ~ boot.ar1_pack_fnv,
	}
	wr := w3.w3_cold_write(pack_dir, &boot.mother, &cap_bus, h_tag)
	if !wr.ok { return res }

	if write_extras {
		names := [4]string{
			"a3_polyphase_cap.bin",
			"a3_sampling_cap.bin",
			"a3_logospectra_cap.bin",
			"a3_dependency_cap.bin",
		}
		caps := [4]A3_Capsule_64{
			{magic = 0x4332_5241, version = 1, kind_id = 3, domain_tag = 1, src_org = 3, dst_org = 2, flags = 0b111, modulus_u32 = 257, param_i32 = {3, 4, 0, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 16384, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 2, domain_tag = 2, src_org = 2, dst_org = 3, flags = 0b111, modulus_u32 = 3,   param_i32 = {1, 2, 3, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.ophione_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 2, domain_tag = 4, src_org = 3, dst_org = 2, flags = 0b111, modulus_u32 = 257, param_i32 = {2, 128, 16, 0, 0}, mother_lo_u32 = mother_lo, ep_count = 16384, core_hash = boot.tenaea_core_fnv},
			{magic = 0x4332_5241, version = 1, kind_id = 3, domain_tag = 5, src_org = 4, dst_org = 2, flags = 0b111, modulus_u32 = 1024, param_i32 = {0, 1, -6, 11, 3}, mother_lo_u32 = mother_lo, ep_count = 20480, core_hash = boot.zenia_core_fnv},
		}
		for i in 0 ..< 4 {
			c := caps[i]
			a3_cap_seal(&c)
			if os.write_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), ([^]u8)(&c)[:64]) != nil {
				return res
			}
		}
	}
	res.ok = true; res.horizon = h_tag; res.envelope_abi = wr.envelope_abi; res.digest_hex = wr.digest_hex
	return res
}

a3_verify_capsule_pack :: proc(pack_dir: string, boot: ^A3_Quad_Boot, h_tag: u32, check_extras: bool) -> (res: A3_Cold_Result) {
	cap_bus := bus.Childhood_Capsule_64{
		bias_packed      = u32(0x1659),
		skill_slots      = {1, 2, 3, 7},
		skill_cap        = 4,
		skill_cnt        = 4,
		faculty_flags    = 0b1111,
		incarnation      = 30 + h_tag,
		policy_id        = A3_POLICY_ID,
		lineage_tag      = 0xA830_C0DE_0000_0000 | u64(h_tag),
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
		mother_lo := a3_get_u32(([^]u8)(&boot.mother)[:64], 0)
		names := [4]string{
			"a3_polyphase_cap.bin",
			"a3_sampling_cap.bin",
			"a3_logospectra_cap.bin",
			"a3_dependency_cap.bin",
		}
		for i in 0 ..< 4 {
			b, e := os.read_entire_file(fmt.tprintf("%s/%s", pack_dir, names[i]), context.allocator)
			if e != nil || len(b) != 64 { if e == nil { delete(b) }; return res }
			c: A3_Capsule_64; mem.copy(&c, raw_data(b), 64); delete(b)
			good, _, _ := a3_cap_verify(&c, mother_lo)
			if !good { return res }
		}
	}
	res.ok = true
	return res
}

a3_tamper_capsule_pack :: proc(pack_dir: string, boot: ^A3_Quad_Boot) -> (refused, total: int) {
	total = 3
	cases := [3]struct{fn: string, off: int, xor_v: u8, extras: bool}{
		{"gen_0000.cold_H.bin", 396, 0xFF, false},
		{"a3_polyphase_cap.bin", 16, 0x55, true},
		{"MANIFEST.active", 24, 0xA5, false},
	}
	for cs in cases {
		p := fmt.tprintf("%s/%s", pack_dir, cs.fn)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) > cs.off {
			orig := d[cs.off]; d[cs.off] = orig ~ cs.xor_v
			if os.write_entire_file(p, d) == nil {
				vr := a3_verify_capsule_pack(pack_dir, boot, 0, cs.extras)
				if !vr.ok { refused += 1 }
				d[cs.off] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	return refused, total
}

