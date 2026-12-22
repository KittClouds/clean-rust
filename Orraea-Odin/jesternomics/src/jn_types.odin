package jesternomics

// ── Project ÆON · JESTERNOMICS-a001 (`The Living Court`) ──
// Zero floats anywhere. Zero specialist bright-Ocelli imports.
// Zero edits to any of the 24 frozen predecessor roots.

JN_POLICY_ID :: u32(0xAE01_0001)

Coalition_Lattice_512 :: struct #align(64) {
	values: [128]i32,
}
#assert(size_of(Coalition_Lattice_512) == 512 && align_of(Coalition_Lattice_512) == 64)

Coalition_Credit_64 :: struct #align(64) {
	phi5040:    [7]i64, // 56 B
	grand_gain: i32,    //  4 B
	flags:      u32,    //  4 B
}
#assert(size_of(Coalition_Credit_64) == 64 && align_of(Coalition_Credit_64) == 64)

Router_State_64 :: struct #align(64) {
	votes:  [49]u8, // 7 contexts x 7 books (clamped u8)
	cursor: [7]u8,
	streak: [7]u8,
	flags:  u8,
}
#assert(size_of(Router_State_64) == 64 && align_of(Router_State_64) == 64)

Molt_Ledger_64 :: struct #align(64) {
	clears:     [4]u32,
	wrongs:     [4]u32,
	cold_reads: [4]u32,
	streak:     [4]u8,
	theta:      u8,
	regime_id:  u8,
	pad:        [10]u8,
}
#assert(size_of(Molt_Ledger_64) == 64 && align_of(Molt_Ledger_64) == 64)

Jester_Economy_Core :: struct #align(64) {
	incarnation: u32,
	policy_id:   u32,
	pad0:        [56]u8,
	lattice:     Coalition_Lattice_512,
	credit:      Coalition_Credit_64,
	router:      Router_State_64,
	molt:        Molt_Ledger_64,
}
#assert(size_of(Jester_Economy_Core) <= 32768 && align_of(Jester_Economy_Core) == 64)
#assert(size_of(Jester_Economy_Core) == 768)

jn_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}

jn_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

jn_rng_range :: #force_inline proc "contextless" (s: ^u64, n: int) -> int {
	if n <= 1 do return 0
	return int(jn_rng_next(s) % u64(n))
}

jn_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
jn_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
jn_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
jn_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8)
	return v
}

FACT7 := [8]i64{1, 1, 2, 6, 24, 120, 720, 5040}

jn_popcnt7 :: #force_inline proc "contextless" (m: int) -> int {
	c := 0
	x := m
	for x != 0 { x &= x - 1; c += 1 }
	return c
}
