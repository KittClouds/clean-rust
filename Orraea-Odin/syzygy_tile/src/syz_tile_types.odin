package syzygy_tile

import "core:crypto/hash"

SYZT_MAGIC :: u32(0x5359_4754) // "SYGT"
SYZT_MAX_DIM :: 64

Syz_Transform_Kind :: enum u8 {
	Perm_Xor            = 0,
	GF2_Linear          = 1,
	Orth_Signed_Hadamard= 2,
	Bit_Drop_Lossy      = 3,
}

Syz_Gauge_Verdict :: enum u8 {
	Admitted_Invertible    = 0,
	Refused_Lossy          = 1,
	Refused_Rank_Deficient = 2,
	Refused_Non_Orthogonal = 3,
	Refused_Stale_Gen      = 4,
	Refused_Dimension      = 5,
	Refused_Not_Bijection  = 6,
}

Syz_Belnap :: enum u8 {
	Neither   = 0,
	True      = 1,
	False     = 2,
	Contested = 3,
}

// Exact 64 B (1 cache line) Gauge-Transport & Invertibility Seam Frame (bus-ready!)
Syz_Seam_Frame_64 :: struct #align(64) {
	gauge_gen:      u64,
	cert_digest:    u64,
	src_tile_id:    u16,
	dst_tile_id:    u16,
	dim:            u8,
	rank:           u8,
	lost_bits:      u8,
	shift_log2:     u8,
	kind:           Syz_Transform_Kind,
	verdict:        Syz_Gauge_Verdict,
	belnap:         Syz_Belnap,
	is_involution:  u8,
	transport_ops:  u32,
	flags:          u32,
	checksum_crc32: u32,
	reserved0:      [24]u8,
}
#assert(size_of(Syz_Seam_Frame_64) == 64)
#assert(align_of(Syz_Seam_Frame_64) == 64)

Syz_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	ocellus_slots_added: u32, // MUST remain 0!
	flags:               u32,
	max_dim:             u16,
	max_gf2_bits:        u16,
	vespera_organs:      u16, // 4: BOLMO-ZF, HOLO, ATTENTION, CREDIT
	reserved0:           u16,
	seed_root:           u64,
	reserved1:           [32]u8,
}
#assert(size_of(Syz_Mother_64) == 64)

Syz_Receipt_64 :: struct #align(64) {
	magic:                   u32,
	abi_version:             u32,
	belnap:                  u8,
	reserved0:               u8,
	reserved1:               u16,
	f2b_inv_acc_permille:    i32,
	f2b_inv_collisions:      i32,
	f2b_lossy_refused_1024:  u32,
	f2b_lossy_admitted_1024: u32, // MUST be 0!
	gf2_invert_ok:           u32,
	gf2_1bit_loss_refused:   u32,
	orth_roundtrip_ok:       u32,
	vespera_with_syz_acc_pm: i32,
	vespera_no_syz_acc_pm:   i32,
	vespera_corrupt_writes:  u32, // MUST be 0!
	vespera_stale_refused:   u32,
	checksum_crc32:          u32,
	reserved2:               [4]u8,
}
#assert(size_of(Syz_Receipt_64) == 64)

Syz_State_64 :: struct #align(64) {
	live_gauge_gen:   u64,
	admitted_count:   u64,
	refused_count:    u64,
	transport_count:  u64,
	last_verdict:     u8,
	last_kind:        u8,
	reserved0:        u16,
	last_rank:        u8,
	last_lost_bits:   u8,
	reserved1:        u16,
	last_cert_digest: u64,
	rng_state:        u64,
	reserved2:        [8]u8,
}
#assert(size_of(Syz_State_64) == 64)

Syz_Rng :: struct { s: u64 }

syz_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Syz_Rng { return Syz_Rng{s = seed} }

syz_rng_u64 :: #force_inline proc "contextless" (r: ^Syz_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

syz_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	x := (h ~ v) + 0x9E37_79B9_7F4A_7C15
	x = (x ~ (x >> 30)) * 0xBF58_476D_1CE4_E5B9
	x = (x ~ (x >> 27)) * 0x94D0_49BB_1331_11EB
	return x ~ (x >> 31)
}

syz_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

syz_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

syz_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

syz_make_mother :: proc "contextless" () -> Syz_Mother_64 {
	return Syz_Mother_64{
		magic               = SYZT_MAGIC,
		abi_version         = 0x0002_0500,
		ocellus_slots_added = 0,
		flags               = 0x1F,
		max_dim             = SYZT_MAX_DIM,
		max_gf2_bits        = 64,
		vespera_organs      = 4,
		seed_root           = 0x5359_5A5F_3230_3236,
	}
}
