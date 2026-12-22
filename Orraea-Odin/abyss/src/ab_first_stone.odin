package abyss

// ── AB-01 · The First Stone (`Abyss-0` Raw Bytes -> `Abyss-1` -> `Abyss-2`) ──
// Cures BOTH the stride-4 BF16 aliasing trap AND the 256-bin Poisson L1 trap via `sub_ediff`!
// Pure zero-float byte-lane collision energy & biased-bit counting.

AB1_Format_Row :: struct {
	name:           string,
	expected_k:     u8,
	expected_lane:  u8,
	expected_class: u8,
	disc:           Format_Discovery_32,
	exact_match:    bool,
}

AB1_Report :: struct {
	rows:               [6]AB1_Format_Row,
	exact_6_of_6:       bool,
	bf16_gt_fp16_bias:  bool,
	w0_k:               u8,
	w1_k:               u8,
	w3_k:               u8,
	container_trap_ok:  bool, // W0, W1, W3 all return k*=2 (format != trained structure!)
	order_key_ok:       bool,
	raw_u16_sort_wrong: bool,
	neg_zero_canon_ok:  bool,
	holdout_exact_cnt:  int, // out of 6 seeds x 6 formats = 36
	holdout_total_cnt:  int,
}

ab_collision_energy_k :: proc "contextless" (raw: []u8, k: int, energies: ^[4]u16) -> (asym: u16, hi_lane: u8) {
	mn: u16 = 65535; mx: u16 = 0
	for r in 0..<k {
		hist: [256]u32
		n: u64 = 0
		for i := r; i < len(raw); i += k {
			hist[raw[i]] += 1
			n += 1
		}
		if n == 0 { energies[r] = 0; continue }
		sum_sq: u64 = 0
		for b in 0..<256 { c := u64(hist[b]); sum_sq += c * c }
		e := u16((1000 * sum_sq) / (n * n))
		energies[r] = e
		if e < mn do mn = e
		if e > mx { mx = e; hi_lane = u8(r) }
	}
	return (mx - mn), hi_lane
}

ab_count_biased_bits :: proc "contextless" (raw: []u8, k: int, lane: int) -> u8 {
	ones: [8]u32
	n: u32 = 0
	for i := lane; i < len(raw); i += k {
		bv := raw[i]
		for bit in 0..<8 { if ((bv >> uint(bit)) & 1) != 0 do ones[bit] += 1 }
		n += 1
	}
	if n == 0 do return 0
	bb: u8 = 0
	for bit in 0..<8 {
		diff := i32(2 * ones[bit]) - i32(n)
		if diff < 0 do diff = -diff
		if diff > i32(n / 3) do bb += 1
	}
	return bb
}

ab_discover_format :: proc "contextless" (raw: []u8) -> (d: Format_Discovery_32) {
	e2, e4: [4]u16
	a2, hl2 := ab_collision_energy_k(raw, 2, &e2)
	a4, hl4 := ab_collision_energy_k(raw, 4, &e4)
	d02 := i32(e4[0]) - i32(e4[2]); if d02 < 0 do d02 = -d02
	d13 := i32(e4[1]) - i32(e4[3]); if d13 < 0 do d13 = -d13
	sub_ediff := u16(d02 if d02 >= d13 else d13)

	d.asym2 = a2
	d.asym4 = a4
	d.sub_ediff = sub_ediff
	d.bytes_scanned = u32(len(raw))

	if a2 < 25 && a4 < 25 {
		d.stride_k = 1
		d.hi_lane = 0
		d.format_class = 0 // Flat / INT8 / Rand
		d.biased_bits = 0
	} else if a2 >= 25 && u32(sub_ediff) * 4 < u32(a4) {
		d.stride_k = 2
		d.hi_lane = hl2
		d.flags = 1 if hl2 == 0 else 0 // bit 0: big-endian
		bb := ab_count_biased_bits(raw, 2, int(hl2))
		d.biased_bits = bb
		// BF16 has wider exponent band (biased bits ~5) vs FP16 (~2)
		d.format_class = 2 if bb >= 4 else 1
	} else {
		d.stride_k = 4
		d.hi_lane = hl4
		d.biased_bits = ab_count_biased_bits(raw, 4, int(hl4))
		d.format_class = 3 // FP32
	}
	return d
}

// Pure-integer checkpoint generators for all 6 numeric formats (ZERO floats!)
@(private)
gen_bf16_buf :: proc "contextless" (seed: u64, n_vals: int, big_endian: bool, out: []u8) {
	rng := ab_rng_init(seed)
	for i in 0..<n_vals {
		s := u16(bm_pick_sign(&rng))
		// Normal trained-weight exponent band around 120..127 (0.004..1.0)
		e := u16(120 + ab_rng_range(&rng, 8))
		m := u16(ab_rng_range(&rng, 128))
		w := (s << 15) | (e << 7) | m
		if big_endian { out[i*2] = u8(w >> 8); out[i*2+1] = u8(w) }
		else          { out[i*2] = u8(w); out[i*2+1] = u8(w >> 8) }
	}
}
@(private)
bm_pick_sign :: #force_inline proc "contextless" (rng: ^AB_Rng) -> int { return ab_rng_range(rng, 2) }

@(private)
gen_fp16_buf :: proc "contextless" (seed: u64, n_vals: int, out: []u8) {
	rng := ab_rng_init(seed)
	for i in 0..<n_vals {
		s := u16(ab_rng_range(&rng, 2))
		// FP16 biased-15 normal exponent band 11..14 (matching trained-weight concentration -> asym2 ~ 28, biased_bits ~ 2-3)
		e := u16(11 + ab_rng_range(&rng, 4))
		m := u16(ab_rng_range(&rng, 1024))
		w := (s << 15) | (e << 10) | m
		out[i*2] = u8(w); out[i*2+1] = u8(w >> 8)
	}
}

@(private)
gen_fp32_buf :: proc "contextless" (seed: u64, n_vals: int, out: []u8) {
	rng := ab_rng_init(seed)
	for i in 0..<n_vals {
		s := u32(ab_rng_range(&rng, 2))
		e := u32(120 + ab_rng_range(&rng, 8))
		m := u32(ab_rng_range(&rng, 1 << 23))
		w := (s << 31) | (e << 23) | m
		ab_put_u32(out, i*4, w)
	}
}

@(private)
gen_int8_buf :: proc "contextless" (seed: u64, n_bytes: int, out: []u8) {
	rng := ab_rng_init(seed)
	for i in 0..<n_bytes { out[i] = u8(ab_rng_range(&rng, 256)) }
}

ab1_run_all :: proc "contextless" () -> (rep: AB1_Report) {
	buf: [2048]u8
	N_B :: 1024 // 512 u16 or 256 u32 or 1024 u8
	DEV_SEED :: u64(210000)

	specs := [6]struct{ name: string, k: u8, lane: u8, cls: u8 }{
		{"BF16_LE", 2, 1, 2},
		{"BF16_BE", 2, 0, 2},
		{"FP16_LE", 2, 1, 1},
		{"FP32_LE", 4, 3, 3},
		{"INT8",    1, 0, 0},
		{"Rand",    1, 0, 0},
	}
	all_ok := true
	for si in 0..<6 {
		switch si {
		case 0: gen_bf16_buf(DEV_SEED + 1, N_B / 2, false, buf[:N_B])
		case 1: gen_bf16_buf(DEV_SEED + 1, N_B / 2, true,  buf[:N_B])
		case 2: gen_fp16_buf(DEV_SEED + 2, N_B / 2, buf[:N_B])
		case 3: gen_fp32_buf(DEV_SEED + 3, N_B / 4, buf[:N_B])
		case 4: gen_int8_buf(DEV_SEED + 4, N_B, buf[:N_B])
		case 5: gen_int8_buf(DEV_SEED + 5, N_B, buf[:N_B])
		}
		d := ab_discover_format(buf[:N_B])
		ok := (d.stride_k == specs[si].k && d.hi_lane == specs[si].lane && d.format_class == specs[si].cls)
		if !ok do all_ok = false
		rep.rows[si] = AB1_Format_Row{specs[si].name, specs[si].k, specs[si].lane, specs[si].cls, d, ok}
	}
	rep.exact_6_of_6 = all_ok
	rep.bf16_gt_fp16_bias = (rep.rows[0].disc.biased_bits > rep.rows[2].disc.biased_bits)

	// Container-trap audit: W0 (untrained init), W1 (trained), W3 (scrambled) ALL yield k*=2!
	w0, w1, w3: [512]u8
	gen_bf16_buf(30001, 256, false, w0[:])
	gen_bf16_buf(30002, 256, false, w1[:])
	// Scramble W1 2-byte elements preserving exact marginal distribution!
	copy(w3[:], w1[:])
	srng := ab_rng_init(30003)
	for i := 255; i > 0; i -= 1 {
		j := ab_rng_range(&srng, i + 1)
		w3[i*2], w3[j*2] = w3[j*2], w3[i*2]
		w3[i*2+1], w3[j*2+1] = w3[j*2+1], w3[i*2+1]
	}
	rep.w0_k = ab_discover_format(w0[:]).stride_k
	rep.w1_k = ab_discover_format(w1[:]).stride_k
	rep.w3_k = ab_discover_format(w3[:]).stride_k
	rep.container_trap_ok = (rep.w0_k == 2 && rep.w1_k == 2 && rep.w3_k == 2)

	// bf16_order_key & -0.0 canon verification!
	vals := [5]u16{
		bf16_from_int_pow2(-4, 0), // -4.0
		bf16_from_int_pow2(-1, 0), // -1.0
		0x8000,                    // -0.0
		bf16_from_int_pow2(1, 0),  // +1.0
		bf16_from_int_pow2(4, 0),  // +4.0
	}
	ok_ord := true
	for i in 0..<4 {
		if !(bf16_order_key(vals[i]) < bf16_order_key(vals[i+1])) do ok_ord = false
	}
	rep.order_key_ok = ok_ord
	rep.raw_u16_sort_wrong = (vals[0] > vals[4]) // raw u16 puts -4.0 > +4.0!
	d_nz := bf16_decode(0x8000)
	rep.neg_zero_canon_ok = (bf16_canon(0x8000) == 0 && d_nz.sign == 0 && d_nz.exp == 0 && d_nz.sig == 0)

	// Holdout 6 seeds x 6 formats = 36 checks (seeds from AB1-HOLDOUT-LOCK.json!)
	hseeds := [6]u64{710101, 710102, 710103, 710104, 710105, 710106}
	for hs in hseeds {
		for si in 0..<6 {
			switch si {
			case 0: gen_bf16_buf(hs + 1, N_B / 2, false, buf[:N_B])
			case 1: gen_bf16_buf(hs + 1, N_B / 2, true,  buf[:N_B])
			case 2: gen_fp16_buf(hs + 2, N_B / 2, buf[:N_B])
			case 3: gen_fp32_buf(hs + 3, N_B / 4, buf[:N_B])
			case 4: gen_int8_buf(hs + 4, N_B, buf[:N_B])
			case 5: gen_int8_buf(hs + 5, N_B, buf[:N_B])
			}
			d := ab_discover_format(buf[:N_B])
			rep.holdout_total_cnt += 1
			if d.stride_k == specs[si].k && d.hi_lane == specs[si].lane && d.format_class == specs[si].cls {
				rep.holdout_exact_cnt += 1
			}
		}
	}
	return rep
}
