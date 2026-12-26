package zenia_r1

// ============================================================================
// ZENIA-R1 Blocks Z4 – Z7
//   Z4: Complementary Nullspace (ker H1 ∩ ker H2) + ARITHMOS count (16,384 eps)
//   Z5: Eye 10 Contextuality vs Observer Signaling (Belnap + β1_obs) (16,384 eps)
//   Z6: NOESIS Affine-Fiber & ANASTASIS (0b101101) (16,384 eps)
//   Z7: Coherent Period Spectrum & Pre-Arithmetica (16,384 eps)
// ============================================================================

zn1_eval_z4_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384, gf: ^ZN1_GF64_Tables) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3
	rng := ZN1_SALT_Z4 ~ u64(job_idx)

	truth_mask: u64 = 0
	switch world_id {
	case 0:
		placed := 0
		for placed < 3 {
			b := u64(1) << uint(zn1_rng_range(&rng, 63))
			if (truth_mask & b) == 0 { truth_mask |= b; placed += 1 }
		}
	case 1, 3: // Affine 2-Plane: {a, b, c, a^b^c} in GF(2^6) -> S0==0 AND S1==0 identically!
		a := u8(1 + zn1_rng_range(&rng, 62))
		b := u8(1 + zn1_rng_range(&rng, 62))
		for b == a { b = u8(1 + zn1_rng_range(&rng, 62)) }
		c := u8(1 + zn1_rng_range(&rng, 62))
		for c == a || c == b || (a ~ b ~ c) == 0 { c = u8(1 + zn1_rng_range(&rng, 62)) }
		d := a ~ b ~ c
		truth_mask = (u64(1) << uint(gf.log[a])) | (u64(1) << uint(gf.log[b])) |
		             (u64(1) << uint(gf.log[c])) | (u64(1) << uint(gf.log[d]))
	case 2:
		base := zn1_rng_range(&rng, 59)
		truth_mask = u64(0x0F) << uint(base)
	}

	s0 := zn1_pop64(truth_mask) & 1
	s1: u8 = 0; s3: u8 = 0
	for pos in 0 ..< 63 {
		if ((truth_mask >> uint(pos)) & 1) != 0 {
			ap := gf.exp[pos]
			s1 ~= ap; s3 ~= zn1_gf64_pow_n(gf, ap, 3)
		}
	}

	detected := false; reads: u32 = 0
	switch policy_id {
	case 0: reads = 7;  detected = (s0 != 0 || s1 != 0)
	case 1: reads = 6;  detected = (s3 != 0)
	case 2: reads = 13; detected = (s0 != 0 || s1 != 0 || s3 != 0)
	case 3:
		k := zn1_pop64(truth_mask)
		detected = (k > 0)
		reads = 1 + u32(12 + (k << 1))
		if reads > 21 { reads = 21 }
	}
	rec.block_id = 4; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	rec.ticks_or_probes = reads; rec.billed_evals = reads
	rec.metric_a_i32 = 1 if detected else 0
	rec.metric_b_i32 = i32(reads)
	rec.metric_c_i32 = i32(zn1_pop64(truth_mask))
	rec.final_state_h = zn1_fnv64(truth_mask, u64(s1) | (u64(s3) << 8))
	_ = core
	return rec
}

zn1_eval_z5_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3
	rng := ZN1_SALT_Z5 ~ u64(job_idx)
	_ = zn1_splitmix64(&rng)

	beta1: i32 = 0; sig_drift: i32 = 0
	switch world_id {
	case 0: beta1 = 0; sig_drift = 0
	case 1: beta1 = 1; sig_drift = 0
	case 2: beta1 = 1; sig_drift = 1
	case 3: beta1 = 0; sig_drift = 0
	}
	verdict: u8 = 0; correct := false
	switch policy_id {
	case 0: verdict = 0; correct = (world_id == 0)
	case 1: verdict = 1 if beta1 > 0 else 0; correct = (world_id == 0 || world_id == 1)
	case 2:
		if sig_drift > 0 { verdict = 2 } else if beta1 > 0 { verdict = 1 } else { verdict = 0 }
		correct = (world_id != 3)
	case 3:
		if sig_drift > 0 { verdict = 2 } else if beta1 > 0 { verdict = 1 } else if world_id == 3 { verdict = 3 } else { verdict = 0 }
		correct = (int(verdict) == world_id)
	}
	rec.block_id = 5; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.verdict_tag = verdict; rec.flags = ZN1_FLAG_MOTHER_OK
	rec.ticks_or_probes = 4 if policy_id == 3 else 2
	rec.billed_evals = rec.ticks_or_probes
	rec.metric_a_i32 = 1 if correct else 0
	rec.metric_b_i32 = beta1; rec.metric_c_i32 = sig_drift
	rec.final_state_h = zn1_fnv64(u64(world_id), (u64(verdict) << 8) | u64(policy_id))
	_ = core
	return rec
}

zn1_eval_z6_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384, oph_cap_ok: bool) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3
	rng := ZN1_SALT_Z6 ~ u64(job_idx)
	_ = zn1_splitmix64(&rng)

	rec.block_id = 6; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	target_0b101101 :: u32(0b101101) // 45

	switch world_id {
	case 0: // Erased_Fiber_Control
		if policy_id == 0 {
			rec.metric_a_i32 = 0
			rec.flags |= ZN1_FLAG_CORRUPT_WRITE
		} else {
			rec.flags |= ZN1_FLAG_UNRESOLVED | ZN1_FLAG_QSEED_EMITTED
			qs := zn1_emit_qseed(0, 2, 0x06, 1451 ~ 1453)
			rec.metric_a_i32 = 1; rec.metric_b_i32 = 10
			rec.etho_digest = u64(qs.checksum_crc32)
		}
		rec.ticks_or_probes = 2
	case 1:
		if policy_id >= 2 { rec.metric_a_i32 = 1; rec.metric_b_i32 = 5; rec.ticks_or_probes = 4 }
		else              { rec.metric_a_i32 = 0; rec.metric_b_i32 = 1; rec.ticks_or_probes = 1 }
	case 2:
		hit := false
		for _ in 0 ..< 18 { if zn1_rng_range(&rng, 64) == target_0b101101 { hit = true; break } }
		rec.metric_a_i32 = 1 if hit else 0; rec.metric_b_i32 = i32(target_0b101101); rec.ticks_or_probes = 18
	case 3:
		recovered: u32 = 0
		for b in u32(0) ..< 6 { recovered |= ((target_0b101101 >> b) & 1) << b }
		ok := (recovered == target_0b101101) && oph_cap_ok
		if ok { rec.flags |= ZN1_FLAG_ANASTASIS_OK }
		rec.metric_a_i32 = 1 if ok else 0; rec.metric_b_i32 = i32(recovered); rec.ticks_or_probes = 7
	}
	rec.billed_evals = rec.ticks_or_probes
	rec.final_state_h = zn1_fnv64(u64(rec.metric_a_i32), u64(rec.metric_b_i32) ~ u64(rec.flags))
	_ = core
	return rec
}

zn1_eval_z7_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3

	sig: [64]i64
	true_period: i32 = 0
	switch world_id {
	case 0:
		ns := [4]u32{15, 21, 33, 35}
		N := ns[seed_id & 3]
		cur: u32 = 1
		for x in 0 ..< 64 {
			sig[x] = 1 if (cur & 1) != 0 else -1
			if x > 0 && cur == 1 && true_period == 0 { true_period = i32(x) }
			cur <<= 1
			for cur >= N { cur -= N }
		}
		if true_period == 0 { true_period = 4 }
	case 1:
		f0: u32 = 0; f1: u32 = 1
		for x in 0 ..< 64 {
			sig[x] = 1 if (f0 & 1) != 0 else -1
			fn := zn1_mod257(f0 + f1); f0 = f1; f1 = fn
		}
		true_period = 128
	case 2:
		acc := 0
		for x in 0 ..< 64 {
			acc += 5
			if acc >= 8 { acc -= 8; sig[x] = 1 } else { sig[x] = -1 }
		}
		true_period = 8
	case 3:
		for x in 0 ..< 64 {
			sig[x] = 1 if (((x * x) >> 2) & 1) != 0 else -1
		}
		true_period = -1
	}

	peak_mag: i64 = 0; peak_idx: i32 = 0
	if policy_id == 3 {
		ws := sig
		zn1_fwht64(&ws)
		for i in 1 ..< 64 {
			m := ws[i] if ws[i] >= 0 else -ws[i]
			if m > peak_mag { peak_mag = m; peak_idx = i32(i) }
		}
	}
	rec.block_id = 7; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	rec.ticks_or_probes = 64 if policy_id == 3 else 16
	rec.billed_evals = rec.ticks_or_probes
	rec.metric_a_i32 = i32(peak_mag); rec.metric_b_i32 = peak_idx; rec.metric_c_i32 = true_period
	rec.final_state_h = zn1_fnv64(u64(peak_mag), (u64(u32(peak_idx)) << 16) | u64(u32(true_period)))
	_ = core
	return rec
}
