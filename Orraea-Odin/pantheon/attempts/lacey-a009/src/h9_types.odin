package lacey_a009

// ============================================================================
// PANTHEON-LACEY-a009 · HEREDITAS Core Types
// Isolated namespace: pantheon-lacey-hereditas-a009
// Four-component adaptive state: (K, R, G, W)
// Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye deps.
// ============================================================================

Transform_Family :: enum u8 {
	Identity           = 0,
	Cyclic_C8          = 1,
	Signed_Perm        = 2,
	GF2_Basis_6x6      = 3,
	Affine_XOR         = 4,
	OCTAVA_Signed_Rot8 = 5,
	Out_Of_Family      = 6,
}

// 4-component state (K, R, G, W) for a descendant node
Hereditas_Node :: struct {
	K_ancestor:   u64,   // Authoritative shared knowledge (immutable when versioned!)
	ancestor_ver: u32,
	R_residual:   u64,   // Local exact XOR residual specialization
	G_family:     Transform_Family,
	G_param:      u8,    // shift/mask index
	G_sign:       u8,    // optional polarity flip (0/1)
	W_surviving:  u32,   // Surviving hypothesis bitmask (0 => MODEL_EXHAUSTED!)
	active_bits:  u64,   // Realized lookup table f(x) = (g(K) ^ R)
	cert_valid:   bool,
	dormant:      bool,
}

Rng :: struct { s: u64 }
rng_seed :: #force_inline proc "contextless" (seed: u64) -> Rng { return Rng{s = seed if seed != 0 else 0x9E37_79B9_7F4A_7C15} }
rng_u64 :: #force_inline proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15; z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB; return z ~ (z >> 31)
}
rng_bound :: #force_inline proc "contextless" (r: ^Rng, m: u32) -> u32 {
	if m == 0 { return 0 }; return u32((u128(u32(rng_u64(r))) * u128(m)) >> 32)
}
pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	return int((((v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F) * 0x0101_0101_0101_0101) >> 56)
}
fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x1000_0000_01B3 }
row_mask_of :: #force_inline proc "contextless" (r: int) -> u64 { return u64(0xFF) << uint(r * 8) }
sat_add :: #force_inline proc "contextless" (dst: ^i64, inc: i64, ov: ^u32) {
	if inc > 0 && dst^ > (max(i64) - inc) { dst^ = max(i64); ov^ |= 1; return }
	dst^ += inc
}
