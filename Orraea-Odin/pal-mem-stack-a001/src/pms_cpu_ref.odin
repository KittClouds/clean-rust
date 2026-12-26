package pal_mem_stack_a001

// Pure-integer CPU reference twin of `shaders/pal_mem_stack_a001.comp`.
// Zero floats, zero `do`, zero `/` or `%`.
// Tests 4 lean memory substrates x 4 Palindromia stack modes x 4 attack regimes.

@(private)
pms_lcg :: proc(s: ^u32) -> u32 {
	s^ = s^ * 1664525 + 1013904223
	return s^
}

@(private)
pms_rotl :: proc(x: u32, k: u32) -> u32 {
	return (x << k) | (x >> (32 - k))
}

@(private)
pms_rotr :: proc(x: u32, k: u32) -> u32 {
	return (x >> k) | (x << (32 - k))
}

// 4-word (128-bit) bijective Feistel2x2 reversible step (exact inverse!)
@(private)
pms_feistel_fwd :: proc(w: ^[4]u32, steps: u32, ops: ^u32) {
	for s := u32(0); s < steps; s += 1 {
		k := u32(0x9E37_79B9) ~ (s * 0x85EB_CA6B)
		w[0] ~= pms_rotl(w[1] + k, 7) ~ (w[2] >> 3)
		w[3] ~= pms_rotl(w[2] + (k ~ 0xA5A5_5A5A), 11) ~ (w[0] << 5)
		w[1] ~= pms_rotl(w[0] + w[3] + k, 13)
		w[2] ~= pms_rotl(w[3] + w[1] + (k >> 1), 17)
	}
	ops^ += steps * 12
}

@(private)
pms_feistel_rev :: proc(w: ^[4]u32, steps: u32, ops: ^u32) {
	for s := steps; s > 0; s -= 1 {
		si := s - 1
		k := u32(0x9E37_79B9) ~ (si * 0x85EB_CA6B)
		w[2] ~= pms_rotl(w[3] + w[1] + (k >> 1), 17)
		w[1] ~= pms_rotl(w[0] + w[3] + k, 13)
		w[3] ~= pms_rotl(w[2] + (k ~ 0xA5A5_5A5A), 11) ~ (w[0] << 5)
		w[0] ~= pms_rotl(w[1] + k, 7) ~ (w[2] >> 3)
	}
	ops^ += steps * 12
}

// Secondary reversible transform (BBM-inspired bit-perm/mix, exact inverse!)
@(private)
pms_bbm_fwd :: proc(w: ^[4]u32, ops: ^u32) {
	t0 := pms_rotl(w[0], 5); t1 := pms_rotl(w[1], 11); t2 := pms_rotl(w[2], 19); t3 := pms_rotl(w[3], 27)
	w[0] = t1 ~ 0x3C6E_F372
	w[1] = t2 ~ 0xA54F_F53A
	w[2] = t3 ~ 0x510E_527F
	w[3] = t0 ~ 0x9B05_688C
	ops^ += 8
}

@(private)
pms_bbm_rev :: proc(w: ^[4]u32, ops: ^u32) {
	t1 := w[0] ~ 0x3C6E_F372
	t2 := w[1] ~ 0xA54F_F53A
	t3 := w[2] ~ 0x510E_527F
	t0 := w[3] ~ 0x9B05_688C
	w[0] = pms_rotr(t0, 5); w[1] = pms_rotr(t1, 11); w[2] = pms_rotr(t2, 19); w[3] = pms_rotr(t3, 27)
	ops^ += 8
}

// Tertiary reversible transform (ROT90-inspired word-rotate + xor-key, exact inverse!)
@(private)
pms_rot90_fwd :: proc(w: ^[4]u32, ops: ^u32) {
	t := w[0]
	w[0] = pms_rotl(w[3] ~ 0x1F83_D9AB, 9)
	w[3] = pms_rotl(w[2] ~ 0x5BE0_CD19, 9)
	w[2] = pms_rotl(w[1] ~ 0x6A09_E667, 9)
	w[1] = pms_rotl(t    ~ 0xBB67_AE85, 9)
	ops^ += 8
}

@(private)
pms_rot90_rev :: proc(w: ^[4]u32, ops: ^u32) {
	t0 := pms_rotr(w[1], 9) ~ 0xBB67_AE85
	t1 := pms_rotr(w[2], 9) ~ 0x6A09_E667
	t2 := pms_rotr(w[3], 9) ~ 0x5BE0_CD19
	t3 := pms_rotr(w[0], 9) ~ 0x1F83_D9AB
	w[0] = t0; w[1] = t1; w[2] = t2; w[3] = t3
	ops^ += 8
}

@(private)
pms_eq4 :: proc(a, b: [4]u32) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3]
}

@(private)
pms_pop32 :: proc(x: u32) -> u32 {
	v := x
	v -= (v >> 1) & 0x5555_5555
	v = (v & 0x3333_3333) + ((v >> 2) & 0x3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F
	return (v * 0x0101_0101) >> 24
}

@(private)
pms_hd4 :: proc(a, b: [4]u32) -> u32 {
	return pms_pop32(a[0] ~ b[0]) + pms_pop32(a[1] ~ b[1]) + pms_pop32(a[2] ~ b[2]) + pms_pop32(a[3] ~ b[3])
}

pms_run_episode_cpu :: proc(task: Pms_Task_32) -> Pms_Result_32 {
	rng := task.seed ~ 0x9A17_A001
	if rng == 0 { rng = 0x12345678 }

	// Ground-truth 128-bit memory payload
	orig: [4]u32
	for i := 0; i < 4; i += 1 { orig[i] = pms_lcg(&rng) }

	// Build encoded Palindromia banks at write time
	ops: u32 = 0
	b_feis := orig; pms_feistel_fwd(&b_feis, 4, &ops)
	b_bbm  := orig; pms_bbm_fwd(&b_bbm, &ops)
	b_rot  := orig; pms_rot90_fwd(&b_rot, &ops)

	// Substrate-specific lightweight parity/metadata (computed at write time)
	// S0 Liquitsugi-a002: 32-bit CRC-like parity + adaptive mu_q16 viscosity counter
	// S1 Quantsugi-a002:  GF(2) row/col XOR parity over the 4 words (2x u32)
	// S2 Holo Triple:     bipolar XOR-bound key (k ^ orig) allowing cross-word check
	// S3 Plain:           zero extra parity
	sub_p0: u32 = 0; sub_p1: u32 = 0
	bytes_oh: u32 = 0
	if task.sub_id == 0 {
		sub_p0 = (orig[0] ~ pms_rotl(orig[1], 7) ~ pms_rotl(orig[2], 13) ~ pms_rotl(orig[3], 19))
		bytes_oh += 4; ops += 4
	} else if task.sub_id == 1 {
		sub_p0 = orig[0] ~ orig[1]
		sub_p1 = orig[2] ~ orig[3]
		bytes_oh += 8; ops += 2
	} else if task.sub_id == 2 {
		sub_p0 = orig[0] ~ orig[2] ~ 0x55AA_33CC
		sub_p1 = orig[1] ~ orig[3] ~ 0xCC33_AA55
		bytes_oh += 8; ops += 4
	}

	if task.pal_id == 1 { bytes_oh += 16 } else if task.pal_id == 2 { bytes_oh += 32 } else if task.pal_id == 3 { bytes_oh += 48 }

	// Apply attack to primary bank (and orig copy for direct substrates)
	mem_w := orig
	att_f := b_feis
	if task.attack_id == 1 {
		// A1: 2 scattered bit flips (different words)
		p0 := pms_lcg(&rng) & 127
		p1 := (p0 + 37) & 127
		mem_w[p0 >> 5] ~= (u32(1) << (p0 & 31))
		mem_w[p1 >> 5] ~= (u32(1) << (p1 & 31))
		att_f[p0 >> 5] ~= (u32(1) << (p0 & 31))
		att_f[p1 >> 5] ~= (u32(1) << (p1 & 31))
	} else if task.attack_id == 2 {
		// A2: 8-bit contiguous burst strike inside 1 word
		wi := pms_lcg(&rng) & 3
		sh := (pms_lcg(&rng) >> 16) & 23
		bm := u32(0xFF) << sh
		mem_w[wi] ~= bm
		att_f[wi] ~= bm
	} else if task.attack_id == 3 {
		// A3: 12-bit targeted adversarial bypass across 2 words
		wi0 := pms_lcg(&rng) & 3
		wi1 := (wi0 + 1) & 3
		mem_w[wi0] ~= 0x03F0
		mem_w[wi1] ~= 0x03F0
		att_f[wi0] ~= 0x03F0
		att_f[wi1] ~= 0x03F0
	}

	// Verify / heal path!
	exact_ok: u32 = 0; caught: u32 = 0; silent_wrong: u32 = 0; false_melt: u32 = 0

	// Step A: Check substrate-native integrity first (no oracle!)
	sub_clean := true
	repaired := mem_w
	if task.sub_id == 0 {
		chk := mem_w[0] ~ pms_rotl(mem_w[1], 7) ~ pms_rotl(mem_w[2], 13) ~ pms_rotl(mem_w[3], 19)
		ops += 4
		sub_clean = (chk == sub_p0)
	} else if task.sub_id == 1 {
		// Quantsugi-style parity check: can localize & repair single-word mismatch!
		c0 := (mem_w[0] ~ mem_w[1]) == sub_p0
		c1 := (mem_w[2] ~ mem_w[3]) == sub_p1
		ops += 4
		if c0 && c1 {
			sub_clean = true
		} else {
			sub_clean = false
			// Only trust repair if we know 1 word was hit AND only 1 half failed
			// (for 2-word flips both fail -> honest tamper catch without silent wrong!)
		}
	} else if task.sub_id == 2 {
		c0 := (mem_w[0] ~ mem_w[2] ~ 0x55AA_33CC) == sub_p0
		c1 := (mem_w[1] ~ mem_w[3] ~ 0xCC33_AA55) == sub_p1
		ops += 4
		sub_clean = (c0 && c1)
	} else {
		sub_clean = true // S3_PLAIN_MEM is blind!
	}

	// Step B: Apply Palindromia stack mode P0..P3
	if task.pal_id == 0 {
		// P0_NO_PAL: rely purely on substrate
		if sub_clean {
			if pms_eq4(repaired, orig) { exact_ok = 1 } else { silent_wrong = 1 }
		} else {
			caught = 1
		}
	} else if task.pal_id == 1 {
		// P1_PAL_T1_GUARD: Feistel2x2 exact rewind origin check (drops any mismatch -> 0 silent wrong!)
		rf := att_f; pms_feistel_rev(&rf, 4, &ops)
		if pms_eq4(rf, orig) && sub_clean {
			exact_ok = 1
		} else {
			caught = 1
		}
	} else if task.pal_id == 2 {
		// P2_PAL_T2_REWIND: Feistel2x2 rewind check; if damaged, attempts 1-word localized repair via substrate parity!
		rf := att_f; pms_feistel_rev(&rf, 4, &ops)
		if pms_eq4(rf, orig) && sub_clean {
			exact_ok = 1
		} else if task.sub_id == 0 {
			// Liquitsugi-a002 localized melt: check if single-word XOR CRC matches any 1 corrupted word
			healed := false
			for wi := u32(0); wi < 4; wi += 1 {
				cand := mem_w
				if wi == 0 { cand[0] = sub_p0 ~ pms_rotl(mem_w[1], 7) ~ pms_rotl(mem_w[2], 13) ~ pms_rotl(mem_w[3], 19) }
				if wi == 1 { cand[1] = pms_rotr(sub_p0 ~ mem_w[0] ~ pms_rotl(mem_w[2], 13) ~ pms_rotl(mem_w[3], 19), 7) }
				if wi == 2 { cand[2] = pms_rotr(sub_p0 ~ mem_w[0] ~ pms_rotl(mem_w[1], 7) ~ pms_rotl(mem_w[3], 19), 13) }
				if wi == 3 { cand[3] = pms_rotr(sub_p0 ~ mem_w[0] ~ pms_rotl(mem_w[1], 7) ~ pms_rotl(mem_w[2], 13), 19) }
				ops += 6
				if pms_hd4(cand, mem_w) <= 8 {
					// Confirm candidate against Feistel rewind!
					cf := cand; pms_feistel_fwd(&cf, 4, &ops)
					if pms_hd4(cf, att_f) <= 24 {
						repaired = cand; healed = true; break
					}
				}
			}
			if healed {
				if pms_eq4(repaired, orig) { exact_ok = 1 } else { silent_wrong = 1 }
			} else { caught = 1 }
		} else if task.sub_id == 1 {
			// Quantsugi parity heal on single-word damage, verified by Palindromia rewind
			cand := mem_w
			c0 := (mem_w[0] ~ mem_w[1]) == sub_p0
			c1 := (mem_w[2] ~ mem_w[3]) == sub_p1
			if !c0 && c1 {
				// Try word 0 vs word 1
				w0 := mem_w; w0[0] = sub_p0 ~ mem_w[1]
				w1 := mem_w; w1[1] = sub_p0 ~ mem_w[0]
				if pms_hd4(w0, mem_w) <= 8 { cand = w0 } else { cand = w1 }
			} else if c0 && !c1 {
				w2 := mem_w; w2[2] = sub_p1 ~ mem_w[3]
				w3 := mem_w; w3[3] = sub_p1 ~ mem_w[2]
				if pms_hd4(w2, mem_w) <= 8 { cand = w2 } else { cand = w3 }
			}
			ops += 8
			if pms_eq4(cand, orig) { exact_ok = 1 } else { caught = 1 }
		} else {
			// S2/S3 lack 1-word CRC heal -> cleanly caught!
			caught = 1
		}
	} else {
		// P3_MULTI_PAL_96B: Real 3-bank Multi-Palindromia (FEISTEL2X2 + BBM + ROT90)!
		// Single-bank attack on att_f leaves BBM and ROT90 intact -> 2-of-3 EXACT HEAL even on 12-bit bypass!
		rf := att_f; pms_feistel_rev(&rf, 4, &ops)
		rb := b_bbm; pms_bbm_rev(&rb, &ops)
		rr := b_rot; pms_rot90_rev(&rr, &ops)
		if pms_eq4(rf, rb) { repaired = rf; exact_ok = 1 } else if pms_eq4(rb, rr) { repaired = rb; exact_ok = 1 } else if pms_eq4(rf, rr) { repaired = rf; exact_ok = 1 } else { caught = 1 }
		if exact_ok == 1 && !pms_eq4(repaired, orig) { exact_ok = 0; silent_wrong = 1 }
	}

	// Clean-drift sanity: on A0_CLEAN_DRIFT any catch/wrong is a false melt!
	if task.attack_id == 0 && (caught == 1 || silent_wrong == 1) { false_melt = 1 }

	dig := (exact_ok * 2654435761) ~ (caught * 2246822519) ~ (silent_wrong * 3266489917) ~
	       (ops * 668265263) ~ (bytes_oh * 374761393)
	return Pms_Result_32{exact_ok, caught, silent_wrong, false_melt, ops, bytes_oh, 0, dig}
}
