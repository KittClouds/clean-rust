package phase_warper_tile

// 56 B GF(2) Involution Register (G^2 = I) for linear coordinate-frame transport
// plus 3-way causal attribution (.Frame_Warped vs .Environment_Shifted vs .Circuit_Mutated)!

GF2_Gauge_56 :: struct {
	rows:      [8]u8,  //  0..8  (up to 8-bit linear matrix G over GF(2))
	xor_bias:  u8,     //  8     (affine XOR mask when involutive: G(xor_bias) == xor_bias!)
	width:     u8,     //  9     (1..8 active bits)
	is_invol:  u8,     // 10     (1 iff verified G(G(x)) == x across full domain!)
	pad0:      u8,     // 11
	gauge_id:  u16,    // 12..14
	pad1:      u16,    // 14..16
	inv_lut:   [32]u8, // 16..48 (compact verification/provenance digest space)
	frame_gen: u64,    // 48..56 (coupled to warp_gen!)
}
#assert(size_of(GF2_Gauge_56) == 56)

pwt_gf2_apply :: #force_inline proc "contextless" (g: ^GF2_Gauge_56, x: u8) -> u8 {
	y: u8 = 0
	for r in uint(0) ..< uint(g.width) {
		p := g.rows[r] & x
		par: u8 = 0
		for b in uint(0) ..< uint(g.width) { par ~= (p >> b) & 1 }
		y |= par << r
	}
	return y ~ g.xor_bias
}

pwt_gf2_verify_involution :: proc "contextless" (g: ^GF2_Gauge_56) -> bool {
	if g.width == 0 || g.width > 8 { return false }
	lim := u32(1) << uint(g.width)
	for x in u32(0) ..< lim {
		ux := u8(x)
		if pwt_gf2_apply(g, pwt_gf2_apply(g, ux)) != ux { return false }
	}
	return true
}

// Build a canonical GF(2) involution: swap bit pairs + symmetric XOR bias (satisfies G^2 == I!)
pwt_gf2_make_swap_involution :: proc "contextless" (width: u8, swap_mask: u8, bias: u8, id: u16, gen: u64) -> (g: GF2_Gauge_56) {
	g.width = width
	g.gauge_id = id
	g.frame_gen = gen
	// Start with identity matrix
	for r in uint(0) ..< uint(width) { g.rows[r] = u8(1) << r }
	// Apply disjoint adjacent swaps (0<->1, 2<->3, ...) where bit in swap_mask is set
	for pair in uint(0) ..< uint(width / 2) {
		if ((swap_mask >> pair) & 1) != 0 {
			r0 := pair * 2; r1 := r0 + 1
			g.rows[r0], g.rows[r1] = g.rows[r1], g.rows[r0]
		}
	}
	// Ensure G(bias) == bias by mirroring swapped bits in bias!
	nb := bias
	for pair in uint(0) ..< uint(width / 2) {
		if ((swap_mask >> pair) & 1) != 0 {
			r0 := pair * 2; r1 := r0 + 1
			b0 := (nb >> r0) & 1
			nb &~= u8(1) << r1
			nb |= b0 << r1
		}
	}
	g.xor_bias = nb
	g.is_invol = 1 if pwt_gf2_verify_involution(&g) else 0
	return g
}

// 3-Way Causal Attribution: separates frame warp from genuine world shift or internal mutation!
pwt_classify_attribution :: #force_inline proc "contextless" (
	raw_ok: bool,
	canon_ok: bool,
	prev_circuit_hash: u64,
	curr_circuit_hash: u64,
) -> Causal_Attribution {
	if curr_circuit_hash != prev_circuit_hash { return .Circuit_Mutated }
	if !raw_ok && canon_ok { return .Frame_Warped }
	if !canon_ok { return .Environment_Shifted }
	return .None
}

// Emit a complete 64 B footer-conserving Warp_Bus_Frame_64!
pwt_emit_bus_frame :: proc "contextless" (
	tokens: []u16,
	ft: ^Consequence_Footer,
	gauge: ^GF2_Gauge_56,
	warp_gen: u32,
	last_arrival: u64,
	deadline: u64,
	attr: Causal_Attribution,
	ofa_applied: bool,
	gauge_applied: bool,
) -> (fr: Warp_Bus_Frame_64) {
	nt := min(len(tokens), 8)
	fr.token_count = u8(nt)
	for i in 0 ..< nt { fr.canonical_tokens[i] = tokens[i] }
	fr.raw_t_arrival = last_arrival
	fr.t_min = ft.t_min
	fr.t_max = ft.t_max
	// CRITICAL OVER-WARPING GUARD: preserve exact last raw gap inside delta_t!
	fr.delta_t = u32(ft.last_gap)
	fr.warp_gen = warp_gen
	fr.p_scale = u16(ft.p_scale)
	fr.q_scale = u16(ft.q_scale)
	fr.gauge_id = gauge.gauge_id
	fr.max_jitter = u8(ft.max_jitter)
	fr.clock_mode = ft.mode
	flags := PWT_FF_HAS_FOOTER | PWT_FF_GAP_CONSERVED
	if ofa_applied   { flags |= PWT_FF_OFA_APPLIED }
	if gauge_applied { flags |= PWT_FF_GAUGE_APPLIED }
	if ft.mode == .Clock_Fault { flags |= PWT_FF_CLOCK_FAULT }
	fr.footer_flags = flags
	fr.causal_attr = attr
	fr.deadline_verdict = pwt_deadline_verdict(deadline, ft.t_min, ft.t_max)
	return fr
}
