package ten_tile_drive_a001

// ============================================================================
// TEN-TILE-DRIVE-A001 · Shared Types & Strictly Division-Free Integer Math
//   Live 10-donor integration test drive importing unmodified frozen packages:
//     1. glasswing-phoenix-a001  (PHX_WingV3)
//     2. phantomwing-a003        (PW4 6-wire RM(2) & phase-invariant stream)
//     3. mimesis                 (Box/Mind black-box reverse-engineering)
//     4. blastema-a002           (Mood-driven stem tissue + Nemesis jobs)
//     5. symphonia               (Entrainment anti-alias rhythm locker)
//     6. proteus-a002            (10-gene morphogenic Echo Arena)
//     7. stem-cell-a004          (Reversible retained-K living tissue)
//     8. yggdrasil               (AEGIS 43-bit ECC + receipt lineage chain)
//     9. eye_10_quantum_mind     (4-verdict contextuality + Clifford/Tableau)
//    10. cbwa-v2                 (GF(2) XOR #SAT + shared-origin/nuisance)
//   Our own src/*.odin: zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

TTD_MAGIC :: u32(0x5454_4401) // "TTD" v1

Ttd_Receipt_64 :: struct #align(64) {
	metric_a:    u64,
	metric_b:    u64,
	metric_c:    u64,
	metric_d:    u64,
	state_epoch: u64,
	origin_root: u64,
	ops_u32:     u32,
	track_id:    u32,
	status:      u32,
	magic:       u32,
}
#assert(size_of(Ttd_Receipt_64) == 64 && align_of(Ttd_Receipt_64) == 64)

ttd_fnv_mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

ttd_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num < den { return 0 }
	q: u64 = 0
	r: u64 = 0
	for shift := uint(63); ; shift -= 1 {
		r = (r << 1) | ((num >> shift) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << shift)
		}
		if shift == 0 { break }
	}
	return q
}

ttd_permille :: #force_inline proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	return u32(ttd_div_u64(num * 1000, den))
}
