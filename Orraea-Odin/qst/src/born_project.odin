package qst

sm64 :: proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// Measures the symbol lane >> group_shift. Symbol k is drawn when rand / 2^64 falls into its share of the norm, compared
// in whole numbers; every other symbol's lanes become zero. A refusal leaves the state as it was.
born_sample_and_project_subspace :: proc "contextless" (re, im: ^Lanes, group_shift: uint, rand_u64: u64) -> (sym: u8, total, chosen: u64, status: Qst_Status) {
	if max_abs_amp_zi(re, im) > SAFE_AMP_CEIL { return 0, 0, 0, .REFUSED_OVERFLOW }
	shift := min(group_shift, 4)
	mag: [N]u64
	for i in 0 ..< uint(N) {
		m := u64(re[i] * re[i] + im[i] * im[i])
		mag[i >> shift] += m
		total += m
	}
	if total == 0 { return 0, 0, 0, .REFUSED_ZERO_NORM }
	target := u128(rand_u64) * u128(total)
	sum := u64(0)
	for m, k in mag {
		sum += m
		if target < u128(sum) << 64 { // always true by the last symbol: rand < 2^64
			sym, chosen = u8(k), m
			break
		}
	}
	for i in 0 ..< uint(N) {
		if i >> shift != uint(sym) { re[i], im[i] = 0, 0 }
	}
	gcd2_shrink_zi(re, im)
	return sym, total, chosen, .COHERENT_ACTIVE
}

qst_born_step :: proc "contextless" (re, im: ^Lanes, chain: ^Qst_Chain, group_shift: uint, rand_u64: u64) -> (r: Qst_Receipt_64) {
	sym, total, chosen, status := born_sample_and_project_subspace(re, im, group_shift, rand_u64)
	r = {mode = .BORN_PROJECT, status = status, result_u64 = u64(sym), emitted_sym_u8 = sym, aux_u64 = rand_u64, norm_sq_u64 = total, peak_mag_u64 = chosen}
	seal(&r, chain)
	return
}
