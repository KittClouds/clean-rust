package eye_bionic_penumbra

import "core:crypto/hash"

EBP_MAGIC        :: u32(0x4542_5031) // "EBP1"
EBP_ABI_VERSION  :: u32(0x0002_0500)
EBP_OCELLUS_KIND :: u8(8)            // ocellus_abi_v2.Ocellus_Kind.Bionic_Penumbra

EBP_BELNAP_UNKNOWN   :: u8(0)
EBP_BELNAP_TRUE      :: u8(1)
EBP_BELNAP_FALSE     :: u8(2)
EBP_BELNAP_CONTESTED :: u8(3)

EBP_FLAG_CRT_BM_OK     :: u32(1 << 0)
EBP_FLAG_FP_BUDGET_OK  :: u32(1 << 1)
EBP_FLAG_MEALY_OK      :: u32(1 << 2)
EBP_FLAG_PRONY2_OK     :: u32(1 << 3)
EBP_FLAG_V2_BLOCK2_OK  :: u32(1 << 4)
EBP_FLAG_V2_PRONY4_OK  :: u32(1 << 5)
EBP_FLAG_V2_HOMING_OK  :: u32(1 << 6)
EBP_FLAG_V2_MINIMAX_OK :: u32(1 << 7)
EBP_FLAG_ABI_RECEIPT   :: u32(1 << 8)
EBP_FLAG_INF_REFUSAL   :: u32(1 << 9)

Ebp_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // 8 = .Bionic_Penumbra
	crt_primes:          u8,
	mealy_horizon:       u8,
	minimax_max_f:       u8,
	prony4_samples:      u16,
	prony4_k_confirm:    u16,
	seed_root:           u64,
	donor_tag:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Ebp_Mother_64) == 64)
#assert(align_of(Ebp_Mother_64) == 64)

Ebp_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	abi_receipt_ok:      u8,
	inf_refusal_ok:      u8,
	crt_deg:             u8,
	crt_denom:           u8,
	crt_pred_hits:       u8,
	crt7_ok:             u8,
	mealy_states:        u8,
	mealy_dp_val:        i16,
	block2_denom:        u8,
	block2_pred_hits:    u8,
	homing_len:          u8,
	homing_ok:           u8,
	abi_receipt_size:    u8,
	prony4_snr_x100:     u32,
	prony4_rel_err_1e6:  u32,
	prony4_locked:       u8,
	prony2_locked:       u8,
	feint_refusal_ok:    u8,
	fp_k16_refused:      u8,
	minimax_f0:          i32,
	minimax_f1:          i32,
	minimax_f2:          i32,
	checksum_crc32:      u32, // offset 48..52
	reserved0:           [12]u8,
}
#assert(size_of(Ebp_Receipt_64) == 64)
#assert(align_of(Ebp_Receipt_64) == 64)
#assert(offset_of(Ebp_Receipt_64, checksum_crc32) == 48)

Ebp_State_64 :: struct #align(64) {
	step_clk:            u64,
	abi_origin_witness:  u64,
	mealy_queries:       u64,
	flags:               u32,
	prony2_snr_x100:     u32,
	prony2_rel_err_1e6:  u32,
	homing_word_packed:  u32,
	block2_m1_00:        i16,
	block2_m1_01:        i16,
	block2_m1_10:        i16,
	block2_m1_11:        i16,
	reserved0:           [16]u8,
}
#assert(size_of(Ebp_State_64) == 64)
#assert(align_of(Ebp_State_64) == 64)

ebp_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

ebp_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ebp_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ebp_rng_u64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

ebp_make_mother :: proc "contextless" (flags: u32) -> Ebp_Mother_64 {
	return Ebp_Mother_64{
		magic               = EBP_MAGIC,
		abi_version         = EBP_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EBP_OCELLUS_KIND,
		crt_primes          = 4,
		mealy_horizon       = 12,
		minimax_max_f       = 2,
		prony4_samples      = 40,
		prony4_k_confirm    = 8,
		seed_root           = 0x4542_505F_3230_3236,
		donor_tag           = 0x5045_4E55_4D42_5241,
	}
}
