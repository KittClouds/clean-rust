package ophione_r1

// ============================================================================
// OPHIONE-R1 · Cold-H 0x00020500 Frozen Capsule Export, Verify & 3/3 Tamper
// Uses read-only uni/tile_w3_child (pure Omega/Seeker lineage!).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import bus "../../uni/uni_bus"
import w3  "../../uni/tile_w3_child"
import mn  "../../mnemosyne-bc01/src"

OP1_R2_Capsule_64 :: struct #align(64) {
	magic      : u32, // "OP2C" = 0x4332_504F
	version    : u16,
	kind_id    : u8,  // 0=vault, 1=aculeus, 2=aba_lease, 3=sturmian
	flags      : u8,
	param_i32  : [6]i32,
	ep_count   : u32,
	lineage    : u64,
	core_hash  : u64,
	digest_u64 : u64,
}
#assert(size_of(OP1_R2_Capsule_64) == 64 && align_of(OP1_R2_Capsule_64) == 64)

op1_seal_r2_cap :: proc "contextless" (c: ^OP1_R2_Capsule_64) {
	raw := ([^]u8)(c)[:64]
	c.digest_u64 = op1_fnv_bytes(raw[0:56])
}

op1_cold_export_frozen :: proc(
	dir: string,
	mm: ^bus.Mother_Constitutional_State,
	core: ^Ophione_R1_Core_16384,
	r2_caps: ^[4]OP1_R2_Capsule_64,
	h_tag: u32,
	write_extras: bool,
) -> (ok: bool, cap_hex: [64]u8, core_sha_hex: [64]u8) {
	if os.make_directory_all(dir) != nil { return false, cap_hex, core_sha_hex }
	core_raw := ([^]u8)(core)[:size_of(Ophione_R1_Core_16384)]
	core_sha := op1_sha256_bytes(core_raw)
	core_sha_hex = bus.uni_hex32(core_sha)
	core_fnv := op1_fnv_bytes(core_raw)

	cap := bus.Childhood_Capsule_64{
		bias_packed = u32(0x1659), skill_slots = {1, 2, 3, 7},
		skill_cap = 4, skill_cnt = 4, faculty_flags = 0b1111,
		incarnation = 10 + h_tag, policy_id = OP1_POLICY_ID,
		lineage_tag = 0x0910_C0DE_0000_0000 | u64(h_tag),
		env_history_mask = core_fnv,
	}
	res := w3.w3_cold_write(dir, mm, &cap, h_tag)
	if !res.ok { return false, res.digest_hex, core_sha_hex }
	cap_hex = res.digest_hex

	if write_extras {
		if os.write_entire_file(fmt.tprintf("%s/ophione_r1_core_digest.bin", dir), core_sha[:]) != nil {
			return false, cap_hex, core_sha_hex
		}
		qs_raw := ([^]u8)(&core.page1.metanoia_qseeds[0])[:256]
		if os.write_entire_file(fmt.tprintf("%s/ophione_r1_question_seeds.bin", dir), qs_raw) != nil {
			return false, cap_hex, core_sha_hex
		}
		names := [4]string{
			"ophione_r2_vault_cap.bin", "ophione_r2_aculeus_cap.bin",
			"ophione_r2_aba_cap.bin", "ophione_r2_sturm_cap.bin",
		}
		for i in 0 ..< 4 {
			c := r2_caps[i]; c.core_hash = core_fnv; op1_seal_r2_cap(&c)
			raw := ([^]u8)(&c)[:64]
			if os.write_entire_file(fmt.tprintf("%s/%s", dir, names[i]), raw) != nil {
				return false, cap_hex, core_sha_hex
			}
		}
		mf := fmt.tprintf(
			"{{\n  \"schema\": \"ophione-r1-frozen-capsule-v1\",\n  \"abi\": \"0x00020500\",\n  \"core_bytes\": 16384,\n  \"core_sha256\": \"%s\",\n  \"cold_capsule_sha256\": \"%s\",\n  \"mother_sha256\": \"%s\",\n  \"h_tag\": %d,\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\"\n}}\n",
			string(core_sha_hex[:]), string(cap_hex[:]), OP1_MOTHER_HEX, h_tag,
		)
		if os.write_entire_file(fmt.tprintf("%s/OPHIONE-R1-CAPSULE-MANIFEST.json", dir), transmute([]u8)mf) != nil {
			return false, cap_hex, core_sha_hex
		}
	}
	return true, cap_hex, core_sha_hex
}

op1_cold_verify_frozen :: proc(dir: string, check_extras: bool) -> (ok: bool, rb, sc: u64, hd: u32, ch, mh: [64]u8) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None { return }
	defer mn.a007_paged_close(&reader)
	rb = reader.telemetry.reopen_payload_bytes
	sc = reader.telemetry.reopen_payload_sha_checks
	hd = reader.telemetry.max_live_handles
	saw_c, saw_m: bool
	mm: bus.Mother_Constitutional_State; cc: bus.Childhood_Capsule_64
	for ci in 0 ..< reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { return }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 { return }
			nbytes := int(bus.uni_get_u64(dec.body[:], 8)); n_u32 := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) >> 2 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 { return }
			raw: [64]u8
			for i in 0 ..< n_u32 { off := 16 + i * 8; for b in 0 ..< 4 { idx := i * 4 + b; if idx < nbytes { raw[idx] = dec.body[off + b] } } }
			if dec.stratum_id == 1 { mem.copy(&cc, &raw[0], 64); saw_c = true }
			else if dec.stratum_id == 2 { mem.copy(&mm, &raw[0], 64); saw_m = true }
			at += n
		}
	}
	if !saw_c || !saw_m { return }
	ch = bus.uni_hex32(op1_sha256_bytes(([^]u8)(&cc)[:64]))
	mh = bus.uni_hex32(bus.uni_mother_sha256(&mm))
	if string(mh[:]) != OP1_MOTHER_HEX { return }
	if rb != 0 || sc != 0 || hd != 0 { return }
	if check_extras {
		names := [4]string{
			"ophione_r2_vault_cap.bin", "ophione_r2_aculeus_cap.bin",
			"ophione_r2_aba_cap.bin", "ophione_r2_sturm_cap.bin",
		}
		for i in 0 ..< 4 {
			b, e := os.read_entire_file(fmt.tprintf("%s/%s", dir, names[i]), context.allocator)
			if e != nil || len(b) != 64 { if e == nil { delete(b) }; return false, rb, sc, hd, ch, mh }
			c: OP1_R2_Capsule_64; mem.copy(&c, raw_data(b), 64)
			good := (c.magic == 0x4332_504F && c.digest_u64 == op1_fnv_bytes(b[0:56]))
			delete(b)
			if !good { return false, rb, sc, hd, ch, mh }
		}
		qsb, qe := os.read_entire_file(fmt.tprintf("%s/ophione_r1_question_seeds.bin", dir), context.allocator)
		if qe != nil || len(qsb) != 256 { if qe == nil { delete(qsb) }; return false, rb, sc, hd, ch, mh }
		qs: OP1_Question_Seed_16; mem.copy(&qs, raw_data(qsb), 16)
		q_ok := op1_qseed_verify(&qs)
		delete(qsb)
		if !q_ok { return false, rb, sc, hd, ch, mh }
	}
	return true, rb, sc, hd, ch, mh
}

op1_cold_tamper_3of3 :: proc(dir: string) -> (refused: int, total: int) {
	total = 3
	// Case 1: gen_0000.cold_H.bin
	{
		p := fmt.tprintf("%s/gen_0000.cold_H.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) >= 64 {
			orig := d[len(d) / 2]; d[len(d) / 2] = orig ~ 0xFF
			if os.write_entire_file(p, d) == nil {
				ok, _, _, _, _, _ := op1_cold_verify_frozen(dir, false); if !ok { refused += 1 }
				d[len(d) / 2] = orig; _ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 2: ophione_r2_vault_cap.bin
	{
		p := fmt.tprintf("%s/ophione_r2_vault_cap.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) == 64 {
			orig := d[12]; d[12] = orig ~ 0x55
			if os.write_entire_file(p, d) == nil {
				ok, _, _, _, _, _ := op1_cold_verify_frozen(dir, true); if !ok { refused += 1 }
				d[12] = orig; _ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 3: ophione_r1_question_seeds.bin
	{
		p := fmt.tprintf("%s/ophione_r1_question_seeds.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) == 256 {
			orig := d[4]; d[4] = orig ~ 0xA5
			if os.write_entire_file(p, d) == nil {
				ok, _, _, _, _, _ := op1_cold_verify_frozen(dir, true); if !ok { refused += 1 }
				d[4] = orig; _ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	return refused, total
}
