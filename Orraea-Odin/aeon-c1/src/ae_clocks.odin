package aeon_c1

// ── Deliverable B · C1-03: The Missing Beat (All 6,530 Sturmian Clocks) ─────
// Pure integer zero-float enumeration over 0 < p/q < 1, q in 2..31, b in 0..q-1.

Clock_Spec :: struct {
	p: int,
	q: int,
	b: int,
}

Clocks_Report :: struct {
	total_configs:          u32,
	stride1_errors:         u32,
	stride2_errors:         u32,
	stride6_errors:         u32,
	gcd2_count:             u32,
	gcd6_count:             u32,
	fixed_lcm23_fails:      u32,
	witness_160_fails:      bool,
	interleave_s2_errors:   u32,
	interleave_s6_errors:   u32,
	fw_err_58:              u32,
	fw_err_59:              u32,
	fw_err_60:              u32,
	fw_err_61:              u32,
	fw_err_62:              u32,
	noise1_exact_fails:     u32,
	noise1_majority_fails:  u32,
	// Logged exploration bonus: 2-bit-flip noise ceiling at L=93
	noise2_majority_fails:  u32,
}

@(private)
sturmian_bit :: #force_inline proc "contextless" (p, q, b, t: int) -> u8 {
	return u8(((p * (t + 1) + b) / q) - ((p * t + b) / q))
}

@(private)
fill_sturmian :: proc "contextless" (p, q, b, length, stride, offset: int, out: []u8) {
	for k in 0..<length {
		out[k] = sturmian_bit(p, q, b, offset + k * stride)
	}
}

ae_min_period :: proc "contextless" (seq: []u8, max_q: int) -> int {
	L := len(seq)
	lim := max_q if max_q < L else L
	for q in 1..=lim {
		ok := true
		for i := q; i < L; i += 1 {
			if seq[i] != seq[i - q] { ok = false; break }
		}
		if ok do return q
	}
	return -1
}

ae_min_period_majority :: proc "contextless" (seq: []u8, max_q: int, max_mismatch: int) -> (q_hat: int, p_hat: int) {
	L := len(seq)
	lim := max_q if max_q < (L / 2) else (L / 2)
	for q in 2..=lim {
		mism := 0
		ps := 0
		for r in 0..<q {
			ones := 0
			cnt := 0
			for i := r; i < L; i += q {
				ones += int(seq[i])
				cnt += 1
			}
			zeros := cnt - ones
			if ones >= zeros {
				ps += 1
				mism += zeros
			} else {
				mism += ones
			}
			if mism > max_mismatch do break
		}
		if mism <= max_mismatch {
			return q, ps
		}
	}
	return -1, -1
}

@(private)
check_interleave :: proc "contextless" (p, q, b, stride, per_off: int) -> bool {
	buf: [128]u8
	sub: [64]u8
	for off in 0..<stride {
		fill_sturmian(p, q, b, per_off, stride, off, sub[:per_off])
		for k in 0..<per_off {
			buf[off + k * stride] = sub[k]
		}
	}
	total := stride * per_off
	qh := ae_min_period(buf[:total], 31)
	if qh != q do return false
	ps := 0
	for i in 0..<qh do ps += int(buf[i])
	return ps == p
}

run_ae1_g3_clocks :: proc "contextless" () -> (rep: Clocks_Report) {
	buf:  [96]u8
	buf2: [96]u8
	rng: u64 = 20261220

	// Explicit minimal witness (1, 6, 0) for fixed-start coprime (s=2, s=3) LCM
	fill_sturmian(1, 6, 0, 62, 2, 0, buf[:62])
	fill_sturmian(1, 6, 0, 62, 3, 0, buf2[:62])
	w2 := ae_min_period(buf[:62], 31)
	w3 := ae_min_period(buf2[:62], 31)
	rep.witness_160_fails = (w2 == 1 && w3 == 1 && ae_lcm(w2, w3) == 1)

	for q in 2..=31 {
		for p in 1..<q {
			if ae_gcd(p, q) != 1 do continue
			for b in 0..<q {
				rep.total_configs += 1
				if ae_gcd(2, q) > 1 do rep.gcd2_count += 1
				if ae_gcd(6, q) > 1 do rep.gcd6_count += 1

				// Single-stride checks (L = 93)
				fill_sturmian(p, q, b, 93, 1, 0, buf[:93])
				q1 := ae_min_period(buf[:93], 31)
				ps1 := 0; if q1 > 0 { for i in 0..<q1 do ps1 += int(buf[i]) }
				if q1 != q || ps1 != p do rep.stride1_errors += 1

				// Fine-Wilf tight length sweep on exact same stride-1 sequence!
				for L in ([5]int{58, 59, 60, 61, 62}) {
					qL := ae_min_period(buf[:L], 31)
					psL := 0; if qL > 0 { for i in 0..<qL do psL += int(buf[i]) }
					if qL != q || psL != p {
						switch L {
						case 58: rep.fw_err_58 += 1
						case 59: rep.fw_err_59 += 1
						case 60: rep.fw_err_60 += 1
						case 61: rep.fw_err_61 += 1
						case 62: rep.fw_err_62 += 1
						}
					}
				}

				// 1-bit-flip noise check (L = 93)
				copy(buf2[:93], buf[:93])
				fi1 := int(ae_rng_next(&rng) % 93)
				buf2[fi1] ~= 1
				if ae_min_period(buf2[:93], 31) != q do rep.noise1_exact_fails += 1
				qm1, pm1 := ae_min_period_majority(buf2[:93], 31, 1)
				if qm1 != q || pm1 != p do rep.noise1_majority_fails += 1

				// Bonus: 2-bit-flip noise ceiling (L = 93, max_mismatch = 2)
				fi2 := int(ae_rng_next(&rng) % 93)
				if fi2 == fi1 do fi2 = (fi2 + 1) % 93
				buf2[fi2] ~= 1
				qm2, pm2 := ae_min_period_majority(buf2[:93], 31, 2)
				if qm2 != q || pm2 != p do rep.noise2_majority_fails += 1

				// Single-stride s=2 and s=6 (L = 93)
				fill_sturmian(p, q, b, 93, 2, 0, buf[:93])
				q2 := ae_min_period(buf[:93], 31)
				ps2 := 0; if q2 > 0 { for i in 0..<q2 do ps2 += int(buf[i]) }
				if q2 != q || ps2 != p do rep.stride2_errors += 1

				fill_sturmian(p, q, b, 93, 6, 0, buf[:93])
				q6 := ae_min_period(buf[:93], 31)
				ps6 := 0; if q6 > 0 { for i in 0..<q6 do ps6 += int(buf[i]) }
				if q6 != q || ps6 != p do rep.stride6_errors += 1

				// Fixed-start coprime (s=2, s=3) LCM refutation (L = 62)
				fill_sturmian(p, q, b, 62, 2, 0, buf[:62])
				fill_sturmian(p, q, b, 62, 3, 0, buf2[:62])
				l2 := ae_min_period(buf[:62], 31)
				l3 := ae_min_period(buf2[:62], 31)
				if l2 <= 0 || l3 <= 0 || ae_lcm(l2, l3) != q {
					rep.fixed_lcm23_fails += 1
				}

				// Phase-Offset Interleaving cures (0 / 6,530!)
				if !check_interleave(p, q, b, 2, 31) do rep.interleave_s2_errors += 1
				if !check_interleave(p, q, b, 6, 11) do rep.interleave_s6_errors += 1
			}
		}
	}
	return rep
}
