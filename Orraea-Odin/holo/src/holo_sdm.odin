package holo

// ============================================================================
// A04 · HOLO-SDM16: Payload-Isolated Hadamard-128 Bank Router
//   16 banks x 896 i16 accumulators = 28,672 B
//   Hadamard-128 router table       =    256 B (16 x [2]u64, d_H == 64 exact!)
//   16 x u32 committed write clocks =     64 B
//   Nominal subtotal                = 28,992 B (verified at compile time!)
// Words [0..1] (128 bits) strictly isolated from 896-bit binding payload!
// ============================================================================

Holo_Had128_Row :: [2]u64 // 16 B

Holo_SDM16 :: struct {
	payload:     [HOLO_BANKS][HOLO_PAY_DIM]i16, // 28,672 B
	had_tbl:     [HOLO_BANKS]Holo_Had128_Row,   //    256 B
	write_clock: [HOLO_BANKS]u32,               //     64 B
}

#assert(size_of(Holo_SDM16) == 28992)

holo_build_had128_table :: proc "contextless" () -> (tbl: [HOLO_BANKS]Holo_Had128_Row) {
	for b in 0 ..< HOLO_BANKS {
		w0: u64 = 0
		w1: u64 = 0
		for j in 0 ..< 64 {
			if (holo_pop64(u64(b & j)) & 1) != 0 { w0 |= u64(1) << uint(j) }
			if (holo_pop64(u64(b & (j + 64))) & 1) != 0 { w1 |= u64(1) << uint(j) }
		}
		tbl[b] = Holo_Had128_Row{w0, w1}
	}
	return tbl
}

holo_sdm16_init :: proc "contextless" (s: ^Holo_SDM16) {
	s^ = {}
	s.had_tbl = holo_build_had128_table()
}

// 32 XNOR+POPCNT ops, 0 div!
holo_sdm16_route :: proc "contextless" (s: ^Holo_SDM16, key: Holo_Vec) -> (best_b: int, best_ag: int, runner_ag: int) {
	k0 := key[0]; k1 := key[1]
	best_ag = -1; runner_ag = -1
	for b in 0 ..< HOLO_BANKS {
		h := s.had_tbl[b]
		ag := holo_pop64(~(k0 ~ h[0])) + holo_pop64(~(k1 ~ h[1]))
		if ag > best_ag { runner_ag = best_ag; best_ag = ag; best_b = b }
		else if ag > runner_ag { runner_ag = ag }
	}
	return
}

holo_extract_payload :: #force_inline proc "contextless" (v: Holo_Vec) -> (p: Holo_PayVec) {
	for i in 0 ..< HOLO_PAY_WORDS { p[i] = v[i + 2] }
	return p
}

holo_sdm16_store :: proc "contextless" (s: ^Holo_SDM16, bank: int, key: Holo_Vec, val: Holo_Vec, weight: i32, k_decay: uint) {
	if k_decay > 0 {
		holo_decay_vdc_i16(s.payload[bank][:], s.write_clock[bank], k_decay)
	}
	kp := holo_rot_left_14(holo_extract_payload(key), 1)
	vp := holo_extract_payload(val)
	pair: Holo_PayVec
	for i in 0 ..< HOLO_PAY_WORDS { pair[i] = kp[i] ~ vp[i] }
	_ = holo_add_hv_i16_sat(s.payload[bank][:], pair[:], weight)
	s.write_clock[bank] += 1
}

holo_sdm16_query :: proc "contextless" (
	s: ^Holo_SDM16,
	key: Holo_Vec,
	cb: []Holo_Vec,
	tau_sq: u64,
) -> (admitted: bool, best_i: int, best_s: i64, bank: int) {
	b, _, _ := holo_sdm16_route(s, key)
	bank = b
	kp := holo_rot_left_14(holo_extract_payload(key), 1)
	ub: [HOLO_PAY_DIM]i32
	e: u128 = 0
	for w in 0 ..< HOLO_PAY_WORDS {
		kw := kp[w]
		base := w << 6
		for j in 0 ..< 64 {
			mv := i32(s.payload[b][base + j])
			iv := i64(mv)
			e += u128(iv * iv)
			ub[base + j] = -mv if ((kw >> uint(j)) & 1) != 0 else mv
		}
	}
	best_s = min(i64)
	for i in 0 ..< len(cb) {
		vp := holo_extract_payload(cb[i])
		sc: i64 = 0
		for w in 0 ..< HOLO_PAY_WORDS {
			vw := vp[w]
			base := w << 6
			for j in 0 ..< 64 {
				if ((vw >> uint(j)) & 1) != 0 { sc -= i64(ub[base + j]) }
				else { sc += i64(ub[base + j]) }
			}
		}
		if sc > best_s { best_s = sc; best_i = i }
	}
	admitted = holo_energy_admit_nodiv(best_s, e, tau_sq)
	return
}
