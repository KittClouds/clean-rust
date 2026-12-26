package thinking_eye_a001

// Targeted Iris Companion Control (Owner Requirement):
// Separates the benefit of ACCESS to the coded aperture from the benefit of
// INTELLIGENTLY CHOOSING its queries, at strictly matched query budget Q = 7,
// charging BOTH coded_reads AND actual corner evaluations!
// ZERO access to ground-truth `s` inside any decoder.

@(private)
iris_f0 :: proc(x: u32) -> u8 {
	return 1 if (((x & 1) | ((x >> 1) & 1)) != 0) else 0
}

@(private)
iris_build_residual :: proc(n1: int, n2: int, n3: int) -> (r: [64]u8) {
	if n1 >= 0 { r[n1] ~= 1 }
	if n2 >= 0 { r[n2] ~= 1 }
	if n3 >= 0 { r[n3] ~= 1 }
	return r
}

@(private)
iris_parity_mask :: proc(r: ^[64]u8, mask: u64, corners: ^u32) -> u8 {
	p: u8 = 0
	for x := u32(0); x < 64; x += 1 {
		if ((mask >> x) & 1) != 0 {
			p ~= r[x]
			corners^ += 1
		}
	}
	return p
}

@(private)
iris_mask_bit :: proc(bit: u32) -> u64 {
	m: u64 = 0
	for x := u32(0); x < 64; x += 1 {
		if ((x >> bit) & 1) != 0 { m |= (u64(1) << x) }
	}
	return m
}

// Run one hypothesis through 7 queries under policy_id:
//   0 = PASSIVE  (raw point reads x = 0..6)
//   1 = RANDOM   (7 deterministic pseudo-random legal aperture masks)
//   2 = FIXED    (global parity + bit_0..bit_5 masks)
//   3 = ACTIVE   (PRISMATIC greedy 50/50 split over surviving <= 1 needle hypotheses)
iris_decode_65 :: proc(r: ^[64]u8, policy_id: u32, seed: u32) -> (pred: int, reads: u32, corners: u32) {
	// Hypotheses: 0..63 = single needle at s, 64 = ABSENT
	alive: [65]bool
	for h in 0 ..< 65 { alive[h] = true }
	rng := seed ~ 0x9123_4567
	if rng == 0 { rng = 1 }

	for q := u32(0); q < 7; q += 1 {
		mask: u64 = 0
		if policy_id == 0 {
			// PASSIVE: single corner x = q
			mask = u64(1) << q
		} else if policy_id == 1 {
			// RANDOM: uniform 64-bit aperture mask
			hi := te_lcg(&rng); lo := te_lcg(&rng)
			mask = (u64(hi) << 32) | u64(lo)
			if mask == 0 { mask = 1 }
		} else if policy_id == 2 {
			// FIXED: global parity then bit_0..bit_5
			mask = ~u64(0) if q == 0 else iris_mask_bit(q - 1)
		} else {
			// ACTIVE (PRISMATIC): pick minimal-corner mask splitting surviving set closest to 50/50
			// For <= 1 needle, the active binary-split mask over the remaining alive single-needle addresses
			// takes ONLY the first half of the surviving addresses (zero redundant corner reads!).
			n_alive := 0
			for h in 0 ..< 65 { if alive[h] { n_alive += 1 } }
			if n_alive <= 1 { break }
			if q == 0 {
				mask = ~u64(0) // check absent vs present first
			} else {
				half := (n_alive + 1) >> 1
				cnt := 0
				for h in 0 ..< 64 {
					if alive[h] && cnt < half {
						mask |= (u64(1) << u32(h))
						cnt += 1
					}
				}
			}
		}

		ans := iris_parity_mask(r, mask, &corners)
		reads += 1
		// Eliminate incompatible hypotheses
		for h in 0 ..< 64 {
			if alive[h] {
				exp_a := u8(1) if (((mask >> u32(h)) & 1) != 0) else u8(0)
				if exp_a != ans { alive[h] = false }
			}
		}
		if alive[64] && ans != 0 { alive[64] = false }
	}

	found := -1
	n_rem := 0
	for h in 0 ..< 65 {
		if alive[h] { found = h; n_rem += 1 }
	}
	if n_rem == 1 { return found, reads, corners }
	return -2, reads, corners // -2 = COLLISION / AMBIGUOUS (cannot uniquely certify)
}

te_run_iris_controls :: proc() -> [4]Iris_Policy_Report {
	names := [4]string{"I0_PASSIVE", "I1_RANDOM", "I2_FIXED", "I3_ACTIVE_PRISMATIC"}
	reports: [4]Iris_Policy_Report
	for pid := u32(0); pid < 4; pid += 1 {
		rep := Iris_Policy_Report{name = names[pid]}
		tot_reads: u64 = 0
		tot_corners: u64 = 0
		// Absent hypothesis (64)
		r_abs := iris_build_residual(-1, -1, -1)
		p, rd, cn := iris_decode_65(&r_abs, pid, 0x1001 + pid)
		if p == 64 { rep.exact_absent = 1; rep.exact_65 += 1 }
		tot_reads += u64(rd); tot_corners += u64(cn)

		// All 64 single needles (0..63)
		for s := 0; s < 64; s += 1 {
			rs := iris_build_residual(s, -1, -1)
			ps, rds, cns := iris_decode_65(&rs, pid, u32(0x2000 + s * 31 + int(pid)))
			if ps == s { rep.exact_64 += 1; rep.exact_65 += 1 }
			tot_reads += u64(rds); tot_corners += u64(cns)
		}
		rep.mean_reads = u32((tot_reads + 32) / 65)
		rep.mean_corners = u32((tot_corners + 32) / 65)

		// 2-needle collision test (first 256 pairs deterministically)
		pairs := 0
		for a := 0; a < 64 && pairs < 256; a += 4 {
			for b := a + 1; b < 64 && pairs < 256; b += 4 {
				r2 := iris_build_residual(a, b, -1)
				p2, _, _ := iris_decode_65(&r2, pid, u32(0x3000 + pairs))
				if p2 == -2 { rep.col2_caught += 1 }
				pairs += 1
			}
		}
		// 3-needle silent false-positive test (256 triples)
		tri := 0
		for a := 0; a < 32 && tri < 256; a += 4 {
			for b := a + 2; b < 48 && tri < 256; b += 6 {
				c := (a + b + 5) & 63
				if c == a || c == b { c = (c + 1) & 63 }
				r3 := iris_build_residual(a, b, c)
				p3, _, _ := iris_decode_65(&r3, pid, u32(0x4000 + tri))
				if p3 >= 0 && p3 < 64 { rep.col3_silent_fp += 1 }
				tri += 1
			}
		}
		reports[pid] = rep
	}
	return reports
}
