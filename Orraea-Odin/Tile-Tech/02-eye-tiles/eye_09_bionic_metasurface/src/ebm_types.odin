package eye_bionic_metasurface

import "core:crypto/hash"

EBM_MAGIC        :: u32(0x4542_4D31) // "EBM1"
EBM_ABI_VERSION  :: u32(0x0002_0500)
EBM_OCELLUS_KIND :: u8(9)            // ocellus_abi_v2.Ocellus_Kind.Bionic_Metasurface

EBM_BELNAP_UNKNOWN   :: u8(0)
EBM_BELNAP_TRUE      :: u8(1)
EBM_BELNAP_FALSE     :: u8(2)
EBM_BELNAP_CONTESTED :: u8(3)

EBM_FLAG_ZERO_FLOAT    :: u32(1 << 0)
EBM_FLAG_APERTURE_OK   :: u32(1 << 1)
EBM_FLAG_SIMD4_OK      :: u32(1 << 2)
EBM_FLAG_SPELLS_FOG_OK :: u32(1 << 3)
EBM_FLAG_FWHT_OK       :: u32(1 << 4)
EBM_FLAG_PALEY_OK      :: u32(1 << 5)
EBM_FLAG_ZI_NULL_OK    :: u32(1 << 6)
EBM_FLAG_ZOOM_OK       :: u32(1 << 7)
EBM_FLAG_ABI_RECEIPT   :: u32(1 << 8)
EBM_FLAG_REFUSAL_OK    :: u32(1 << 9)

Ebm_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // 9 = .Bionic_Metasurface
	aperture_channels:   u8,
	aperture_hyps:       u8,
	paley_primes_cnt:    u8,
	fwht_max_n:          u16,
	zoom_n:              u16,
	seed_root:           u64,
	donor_tag:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Ebm_Mother_64) == 64)
#assert(align_of(Ebm_Mother_64) == 64)

Ebm_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	abi_receipt_ok:      u8,
	refusal_ok:          u8,
	aperture_rows:       u8,
	simd4_rows_ok:       u8,
	spells_fog_ok:       u8,
	fwht_orders_ok:      u8,
	paley_mask:          u8, // bits 0..3 = p=11,19,23,31
	zi_pairs_ok:         u8,
	zoom_hits:           u8,
	zoom_shots:          u8,
	spell_w53_val:       i64,
	spell_lap_val:       i64,
	spell_haar_val:      i64,
	infeasible_ref_ok:   u8,
	stale_ref_ok:        u8,
	abi_receipt_size:    u8,
	fog_delta_mm:        u8,
	abi_witness_lo:      u32,
	checksum_crc32:      u32, // offset 48..52
	reserved0:           [12]u8,
}
#assert(size_of(Ebm_Receipt_64) == 64)
#assert(align_of(Ebm_Receipt_64) == 64)
#assert(offset_of(Ebm_Receipt_64, checksum_crc32) == 48)

Ebm_State_64 :: struct #align(64) {
	step_clk:            u64,
	abi_origin_witness:  u64,
	row0_pos_mask:       u64,
	row0_neg_mask:       u64,
	flags:               u32,
	dead_halo_lo:        u32,
	spell_w53_fog_val:   i64,
	spell_lap_fog_val:   i64,
	spell_haar_fog_val:  i64,
}
#assert(size_of(Ebm_State_64) == 64)
#assert(align_of(Ebm_State_64) == 64)

ebm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ebm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ebm_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ebm_rng_u64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

ebm_make_mother :: proc "contextless" (flags: u32) -> Ebm_Mother_64 {
	return Ebm_Mother_64{
		magic               = EBM_MAGIC,
		abi_version         = EBM_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EBM_OCELLUS_KIND,
		aperture_channels   = 32,
		aperture_hyps       = 12,
		paley_primes_cnt    = 4,
		fwht_max_n          = 64,
		zoom_n              = 64,
		seed_root           = 0x4542_4D5F_3230_3236,
		donor_tag           = 0x4D45_5441_5355_5246,
	}
}
