package tenaea_r1

// ============================================================================
// TENAEA-R1 · Boot Capsule SHA-256 Verifier, Core Init & Cold-H 0x00020500 Seal
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import bus "../../victy/victy_bus"
import w3  "../../victy/tile_w3_child"

TN1_Boot_Pack :: struct {
	fg1_opt_cap   : [64]u8,
	fg1_fac_cap   : [64]u8,
	g1_curl_cap   : [64]u8,
	g2_sel_cap    : [64]u8,
	g3_gf257_cap  : [64]u8,
	g4_opchain_cap: [64]u8,
	g5_active_cap : [64]u8,
	fg1_cold_sha  : [64]u8,
	fg2_cold_sha  : [64]u8,
	all_ok        : bool,
	mother        : bus.Mother_Constitutional_State,
	mother_words  : [8]u64,
}

tn1_read_and_pin :: proc(path: string, expected_hex: string, expect_len: int, dst: []u8) -> (ok: bool, actual_hex: [64]u8) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false, actual_hex }
	defer delete(data)
	actual_hex = bus.victy_hex32(tn1_sha256_bytes(data))
	if expect_len > 0 && len(data) != expect_len { return false, actual_hex }
	if string(actual_hex[:]) != expected_hex { return false, actual_hex }
	if len(dst) > 0 && len(dst) == len(data) {
		mem.copy(raw_data(dst), raw_data(data), len(data))
	}
	return true, actual_hex
}

tn1_load_and_verify_boot_pack :: proc(seed_dir, bp_dir: string) -> (pack: TN1_Boot_Pack, err_msg: string) {
	pack.mother = tn1_make_mother()
	mhex := bus.victy_hex32(bus.victy_mother_sha256(&pack.mother))
	if string(mhex[:]) != TN1_MOTHER_HEX {
		return pack, "mother_sha256 mismatch"
	}
	pack.mother_words = tn1_mother_words(&pack.mother)

	ok: bool
	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_r1_opt_capsule.bin", seed_dir), TN1_PIN_FG1_OPT_SHA, 64, pack.fg1_opt_cap[:])
	if !ok { return pack, "fg1_opt_capsule sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_r1_faculty_capsule.bin", seed_dir), TN1_PIN_FG1_FAC_SHA, 64, pack.fg1_fac_cap[:])
	if !ok { return pack, "fg1_faculty_capsule sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_g1_curl_cap.bin", bp_dir), TN1_PIN_G1_CURL_SHA, 64, pack.g1_curl_cap[:])
	if !ok { return pack, "g1_curl_cap sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_g2_sel_cap.bin", bp_dir), TN1_PIN_G2_SEL_SHA, 64, pack.g2_sel_cap[:])
	if !ok { return pack, "g2_sel_cap sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_g3_gf257_cap.bin", bp_dir), TN1_PIN_G3_GF257_SHA, 64, pack.g3_gf257_cap[:])
	if !ok { return pack, "g3_gf257_cap sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_g4_opchain_cap.bin", bp_dir), TN1_PIN_G4_OPCH_SHA, 64, pack.g4_opchain_cap[:])
	if !ok { return pack, "g4_opchain_cap sha mismatch" }

	ok, _ = tn1_read_and_pin(fmt.tprintf("%s/tenaea_g5_active_cap.bin", bp_dir), TN1_PIN_G5_ACTIVE_SHA, 64, pack.g5_active_cap[:])
	if !ok { return pack, "g5_active_cap sha mismatch" }

	ok, pack.fg1_cold_sha = tn1_read_and_pin(fmt.tprintf("%s/gen_0000.cold_H.bin", seed_dir), TN1_PIN_FG1_COLD_SHA, 0, nil)
	if !ok { return pack, "fg1 gen_0000.cold_H.bin sha mismatch" }

	ok, pack.fg2_cold_sha = tn1_read_and_pin(fmt.tprintf("%s/gen_0000.cold_H.bin", bp_dir), TN1_PIN_FG2_COLD_SHA, 0, nil)
	if !ok { return pack, "fg2 gen_0000.cold_H.bin sha mismatch" }

	pack.all_ok = true
	return pack, ""
}

// inc_mode: 0=Virgin_NoCaps, 1=FG1_Only(2), 2=FG1+FG2_Seeded(7), 3=Seeded+HEPAR_Shelved(7)
tn1_init_core :: proc "contextless" (core: ^Tenaea_R1_Core_16384, pack: ^TN1_Boot_Pack, inc_mode: u8) {
	core^ = Tenaea_R1_Core_16384{}
	core.page0.mother_anchor_64 = pack.mother
	// Copy mother pre-digest marker words (full SHA-256 verified at pack load & episode gate)
	for i in 0 ..< 8 {
		w := pack.mother_words[i]
		for b in 0 ..< 4 {
			core.page0.mother_sha_pre[i * 4 + b] = u8(w >> uint(b * 8))
			core.page0.mother_sha_post[i * 4 + b] = u8(w >> uint(b * 8))
		}
	}
	tn1_gf257_init_lut(&core.page2.gf257_inv_lut)
	if inc_mode >= 1 {
		core.page3.fg1_opt_cap = pack.fg1_opt_cap
		core.page3.fg1_fac_cap = pack.fg1_fac_cap
		core.page3.capsule_bank[0] = pack.fg1_opt_cap
		core.page3.capsule_bank[1] = pack.fg1_fac_cap
	}
	if inc_mode >= 2 {
		core.page2.g1_curl_cap = pack.g1_curl_cap
		core.page3.g2_sel_cap = pack.g2_sel_cap
		core.page2.g3_gf257_cap = pack.g3_gf257_cap
		core.page1.g4_opchain_cap = pack.g4_opchain_cap
		core.page1.g5_active_cap = pack.g5_active_cap
		core.page3.capsule_bank[2] = pack.g1_curl_cap
		core.page3.capsule_bank[3] = pack.g2_sel_cap
		core.page3.capsule_bank[4] = pack.g3_gf257_cap
		core.page3.capsule_bank[5] = pack.g4_opchain_cap
		core.page3.capsule_bank[6] = pack.g5_active_cap
	}
	if inc_mode == 3 {
		// Initialize HEPAR catalytic rent / shelf metadata for the 7 donor capsules
		for i in 0 ..< 7 {
			core.page3.hepar_liver[i][0] = 1 // resident
			core.page3.hepar_liver[i][1] = 2 // catalytic priority
			core.page3.hepar_liver[i][2] = 0 // shelf=0 (hot)
		}
	}
}

tn1_core_mother_ok :: #force_inline proc "contextless" (core: ^Tenaea_R1_Core_16384, anchor: ^[8]u64) -> bool {
	w := tn1_mother_words(&core.page0.mother_anchor_64)
	return tn1_mother_eq(&w, anchor)
}

// ── Rung-2 Distilled Seed Capsule Header (64 B) ─────────────────────────────
TN1_R2_Capsule_64 :: struct #align(64) {
	magic      : u32, // "TR2C" = 0x4332_5254
	version    : u16,
	kind_id    : u8,  // 0=opt, 1=alg, 2=seam, 3=credit
	flags      : u8,
	param_i32  : [6]i32,
	ep_count   : u32,
	lineage    : u64,
	core_hash  : u64,
	digest_u64 : u64,
}
#assert(size_of(TN1_R2_Capsule_64) == 64 && align_of(TN1_R2_Capsule_64) == 64)

tn1_seal_r2_cap :: proc "contextless" (c: ^TN1_R2_Capsule_64) {
	raw := ([^]u8)(c)[:64]
	c.digest_u64 = tn1_fnv_bytes(raw[0:56])
}

tn1_cold_export_frozen :: proc(
	dir: string,
	pack: ^TN1_Boot_Pack,
	core: ^Tenaea_R1_Core_16384,
	r2_caps: ^[4]TN1_R2_Capsule_64,
	h_tag: u32,
	write_extras: bool,
) -> (ok: bool, cap_hex: [64]u8, core_sha_hex: [64]u8) {
	if os.make_directory_all(dir) != nil { return false, cap_hex, core_sha_hex }
	core_raw := ([^]u8)(core)[:size_of(Tenaea_R1_Core_16384)]
	core_sha := tn1_sha256_bytes(core_raw)
	core_sha_hex = bus.victy_hex32(core_sha)
	core_fnv := tn1_fnv_bytes(core_raw)

	cap := bus.Childhood_Capsule_64{
		bias_packed = u32(0x1659),
		skill_slots = {1, 2, 3, 5},
		skill_cap = 4, skill_cnt = 4, faculty_flags = 0b1111,
		incarnation = 10 + h_tag,
		policy_id = TN1_POLICY_ID,
		lineage_tag = 0x544E_5231_C0DE_0000 | u64(h_tag),
		env_history_mask = core_fnv,
	}
	res := w3.w3_cold_write(dir, &pack.mother, &cap)
	if !res.ok { return false, res.capsule_hex, core_sha_hex }
	cap_hex = res.capsule_hex

	if write_extras {
		// Frozen 16 KiB core digest (32 B raw SHA-256)
		if os.write_entire_file(fmt.tprintf("%s/tenaea_r1_core_digest.bin", dir), core_sha[:]) != nil {
			return false, cap_hex, core_sha_hex
		}
		// Question_Seed_16 vault (256 B)
		qs_raw := ([^]u8)(&core.page1.question_seed_vault[0])[:256]
		if os.write_entire_file(fmt.tprintf("%s/tenaea_r1_question_seeds.bin", dir), qs_raw) != nil {
			return false, cap_hex, core_sha_hex
		}
		// 4 distilled Rung-2 seed capsules (4 x 64 B)
		names := [4]string{
			"tenaea_r2_opt_cap.bin",
			"tenaea_r2_alg_cap.bin",
			"tenaea_r2_seam_cap.bin",
			"tenaea_r2_credit_cap.bin",
		}
		for i in 0 ..< 4 {
			c := r2_caps[i]
			c.core_hash = core_fnv
			tn1_seal_r2_cap(&c)
			raw := ([^]u8)(&c)[:64]
			if os.write_entire_file(fmt.tprintf("%s/%s", dir, names[i]), raw) != nil {
				return false, cap_hex, core_sha_hex
			}
		}
		mf := fmt.tprintf(
			"{{\n  \"schema\": \"tenaea-r1-frozen-capsule-v1\",\n  \"abi\": \"0x00020500\",\n  \"core_bytes\": 16384,\n  \"core_sha256\": \"%s\",\n  \"cold_capsule_sha256\": \"%s\",\n  \"mother_sha256\": \"%s\",\n  \"h_tag\": %d,\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\"\n}}\n",
			string(core_sha_hex[:]), string(cap_hex[:]), TN1_MOTHER_HEX, h_tag,
		)
		if os.write_entire_file(fmt.tprintf("%s/TENAEA-R1-CAPSULE-MANIFEST.json", dir), transmute([]u8)mf) != nil {
			return false, cap_hex, core_sha_hex
		}
	}
	return true, cap_hex, core_sha_hex
}

tn1_cold_verify_frozen :: proc(dir: string, check_extras: bool) -> (ok: bool, rb, sc: u64, hd: u32, ch, mh: [64]u8) {
	r := w3.w3_cold_load(dir)
	if !r.ok { return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex }
	if string(r.mother_hex[:]) != TN1_MOTHER_HEX {
		return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
	}
	if check_extras {
		names := [4]string{
			"tenaea_r2_opt_cap.bin",
			"tenaea_r2_alg_cap.bin",
			"tenaea_r2_seam_cap.bin",
			"tenaea_r2_credit_cap.bin",
		}
		for i in 0 ..< 4 {
			b, e := os.read_entire_file(fmt.tprintf("%s/%s", dir, names[i]), context.allocator)
			if e != nil || len(b) != 64 {
				if e == nil { delete(b) }
				return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
			}
			c: TN1_R2_Capsule_64
			mem.copy(&c, raw_data(b), 64)
			good := (c.magic == 0x4332_5254 && c.digest_u64 == tn1_fnv_bytes(b[0:56]))
			delete(b)
			if !good {
				return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
			}
		}
		qsb, qe := os.read_entire_file(fmt.tprintf("%s/tenaea_r1_question_seeds.bin", dir), context.allocator)
		if qe != nil || len(qsb) != 256 {
			if qe == nil { delete(qsb) }
			return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
		}
		qs: Question_Seed_16
		mem.copy(&qs, raw_data(qsb), 16)
		q_ok := tn1_qseed_verify(&qs)
		delete(qsb)
		if !q_ok {
			return false, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
		}
	}
	return true, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
}

tn1_cold_tamper_3of3 :: proc(dir: string) -> (refused: int, total: int) {
	total = 3
	// Case 1: flip byte inside gen_0000.cold_H.bin
	{
		p := fmt.tprintf("%s/gen_0000.cold_H.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) >= 64 {
			orig := d[len(d) / 2]
			d[len(d) / 2] = orig ~ 0xFF
			if os.write_entire_file(p, d) == nil {
				r := w3.w3_cold_load(dir)
				if !r.ok { refused += 1 }
				d[len(d) / 2] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 2: flip byte inside tenaea_r2_opt_cap.bin
	{
		p := fmt.tprintf("%s/tenaea_r2_opt_cap.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) == 64 {
			orig := d[12]
			d[12] = orig ~ 0x55
			if os.write_entire_file(p, d) == nil {
				ok, _, _, _, _, _ := tn1_cold_verify_frozen(dir, true)
				if !ok { refused += 1 }
				d[12] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	// Case 3: flip byte inside tenaea_r1_question_seeds.bin
	{
		p := fmt.tprintf("%s/tenaea_r1_question_seeds.bin", dir)
		d, e := os.read_entire_file(p, context.allocator)
		if e == nil && len(d) == 256 {
			orig := d[4]
			d[4] = orig ~ 0xA5
			if os.write_entire_file(p, d) == nil {
				ok, _, _, _, _, _ := tn1_cold_verify_frozen(dir, true)
				if !ok { refused += 1 }
				d[4] = orig
				_ = os.write_entire_file(p, d)
			}
			delete(d)
		}
	}
	return refused, total
}
