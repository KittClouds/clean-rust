package eye_bionic_chronos

import "core:crypto/hash"

EBC_MAGIC        :: u32(0x4542_4331) // "EBC1"
EBC_ABI_VERSION  :: u32(0x0002_0500)
EBC_OCELLUS_KIND :: u8(7)            // ocellus_abi_v2.Ocellus_Kind.Bionic_Chronos

EBC_BELNAP_UNKNOWN   :: u8(0)
EBC_BELNAP_TRUE      :: u8(1)
EBC_BELNAP_FALSE     :: u8(2)
EBC_BELNAP_CONTESTED :: u8(3)

EBC_FLAG_ZERO_FLOAT    :: u32(1 << 0)
EBC_FLAG_DVS_TTFS_OK   :: u32(1 << 1)
EBC_FLAG_JEFFRESS_OK   :: u32(1 << 2)
EBC_FLAG_SACCADE_OK    :: u32(1 << 3)
EBC_FLAG_LOOMING_OK    :: u32(1 << 4)
EBC_FLAG_V2_J2D_OK     :: u32(1 << 5)
EBC_FLAG_V2_RSTDP_OK   :: u32(1 << 6)
EBC_FLAG_V2_MULTIT_OK  :: u32(1 << 7)
EBC_FLAG_ABI_RECEIPT   :: u32(1 << 8)
EBC_FLAG_REFUSAL_OK    :: u32(1 << 9)

Ebc_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // 7 = .Bionic_Chronos
	retina_w:            u8,
	retina_h:            u8,
	jeffress_channels:   u8,
	j2d_bins:            u16,
	rstdp_train_eps:     u16,
	seed_root:           u64,
	donor_tag:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Ebc_Mother_64) == 64)
#assert(align_of(Ebc_Mother_64) == 64)

Ebc_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	abi_receipt_ok:      u8,
	refusal_ok:          u8,
	dvs_stasis_skips:    u32,
	jeffress_tau_q8:     i32,
	j2d_tau_x_q8:        i32,
	j2d_tau_y_q8:        i32,
	rstdp_hits:          u16,
	rstdp_w00:           i16,
	rstdp_w01:           i16,
	rstdp_w10:           i16,
	rstdp_w11:           i16,
	multi_locked_mask:   u8,
	noise_refused:       u8,
	ttfs_scale_ok:       u8,
	saccade_exo_caught:  u8,
	abi_receipt_size:    u8,
	reserved_pad:        u8,
	looming_ttc_ticks:   i32,
	reserved_pad2:       u32,
	checksum_crc32:      u32, // offset 48..52
	reserved0:           [12]u8,
}
#assert(size_of(Ebc_Receipt_64) == 64)
#assert(align_of(Ebc_Receipt_64) == 64)
#assert(offset_of(Ebc_Receipt_64, checksum_crc32) == 48)

Ebc_State_64 :: struct #align(64) {
	step_clk:            u64,
	epoch_digest:        u64,
	abi_origin_witness:  u64,
	flags:               u32,
	dvs_scale_checks:    u16,
	rstdp_eval_trials:   u16,
	saccade_static_cnt:  u16,
	saccade_exo_cnt:     u16,
	j2d_votes_x:         u32,
	j2d_votes_y:         u32,
	multi_ttc_1:         i32,
	reserved0:           [16]u8,
}
#assert(size_of(Ebc_State_64) == 64)
#assert(align_of(Ebc_State_64) == 64)

ebc_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

ebc_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

ebc_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

ebc_rng_u64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

ebc_make_mother :: proc "contextless" (flags: u32) -> Ebc_Mother_64 {
	return Ebc_Mother_64{
		magic               = EBC_MAGIC,
		abi_version         = EBC_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EBC_OCELLUS_KIND,
		retina_w            = 8,
		retina_h            = 8,
		jeffress_channels   = 16,
		j2d_bins            = 9,
		rstdp_train_eps     = 80,
		seed_root           = 0x4542_435F_3230_3236,
		donor_tag           = 0x4348_524F_4E4F_5332,
	}
}
