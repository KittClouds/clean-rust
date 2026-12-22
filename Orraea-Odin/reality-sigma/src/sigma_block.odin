package reality_sigma

// ============================================================================
// Organ G · Standalone Computational Block Lifecycle, Checkpoint & Bus ABI
// Complete zero-float cellular contract:
//   Initialize · Observe · Predict · Teach · Tick/Step · Inspect ·
//   Checkpoint · Restore · Reset · Emit_Bus_Frame
// ============================================================================

sigma_block_init :: proc "contextless" (
	blk:               ^Sigma_Block,
	policy:            Obs_Policy,
	mode:              Bank_Mode,
	delay:             u8,
	seed:              u32,
	lineage_tag:       u64 = 0,
	enforce_gen_check: bool = true,
) {
	blk^ = {}
	blk.mother = sigma_make_mother()
	blk.core.policy = u8(policy)
	blk.core.mode = u8(mode)
	blk.core.delay = delay if delay <= SIGMA_MAX_DELAY else SIGMA_MAX_DELAY
	blk.core.rng_state = seed if seed != 0 else 0x6d2b_79f5
	blk.core.dither_rng = (seed * 1664525 + 1013904223) | 1
	blk.core.next_gen = 1
	blk.core.enforce_gen_check = 1 if enforce_gen_check else 0
	blk.core.lineage_tag = lineage_tag
	blk.core.policy_id = SIGMA_POLICY_ID
}

sigma_block_reset :: proc "contextless" (blk: ^Sigma_Block, new_seed: u32) {
	pol := Obs_Policy(blk.core.policy)
	md := Bank_Mode(blk.core.mode)
	dl := blk.core.delay
	lt := blk.core.lineage_tag
	eg := blk.core.enforce_gen_check != 0
	ep := blk.core.epoch + 1
	sigma_block_init(blk, pol, md, dl, new_seed, lt, eg)
	blk.core.epoch = ep
}

// Observe using pre-recorded sensor pulse words (used by G3 golden-trace parity & external sensors).
sigma_block_observe_words :: proc "contextless" (
	blk:   ^Sigma_Block,
	words: []u32,
	coin:  u32,
	weak:  bool,
) -> (pred: u8, slot: u8, exposure: u8, disagreement: u8, ok_budget: bool) {
	pol := Obs_Policy(blk.core.policy)
	md := Bank_Mode(blk.core.mode)
	z, n, d := sigma_integrate_from_words(words, pol, blk.core.credit, coin, weak)
	ok_budget = sigma_charge_budget(pol, &blk.core.credit, n, &blk.core.clocks_spent)
	if !ok_budget {
		blk.counters.budget_viols += 1
	}
	k, rec := sigma_bank_observe(&blk.core, z, md, &blk.counters)
	p := sigma_predict_slot(&blk.core, k)
	blk.core.last_word = z
	blk.core.last_slot = k
	blk.core.last_pred = p
	blk.core.last_exposure = n
	blk.core.last_disagreement = d
	blk.core.last_recruited = 1 if rec else 0
	blk.core.last_valid = 1
	blk.core.last_obs_mode = 1 if (pol == .Carry || pol == .Bounded) else 0
	blk.counters.experiences += 1
	blk.counters.pulse_updates += u64(n)
	blk.counters.pilot_evals += 1
	if n > 2 {
		blk.counters.ext_evals += 1
	}
	return p, k, n, d, ok_budget
}

// Full native tick (Observe + Predict + Delayed Feedback Queue).
sigma_block_step_native :: proc "contextless" (
	blk:         ^Sigma_Block,
	x:           u32,
	weak:        bool,
	trap:        bool,
	noisy_label: u8,
	sensor_rng:  ^u32,
	policy_coin: u32,
	use_dither:  bool = false,
) -> (pred: u8, slot: u8, exposure: u8, teach_status: u8) {
	pol := Obs_Policy(blk.core.policy)
	md := Bank_Mode(blk.core.mode)
	z, n, d, _ := sigma_sense_step_native(
		x, weak, trap, pol, blk.core.credit,
		&blk.core.residuals, sensor_rng, policy_coin,
		use_dither, &blk.core.dither_rng,
	)
	if !sigma_charge_budget(pol, &blk.core.credit, n, &blk.core.clocks_spent) {
		blk.counters.budget_viols += 1
	}
	k, rec := sigma_bank_observe(&blk.core, z, md, &blk.counters)
	p := sigma_predict_slot(&blk.core, k)
	teach_status = sigma_feedback_cycle(&blk.core, k, noisy_label & 1, md, &blk.counters)

	blk.core.last_word = z
	blk.core.last_slot = k
	blk.core.last_pred = p
	blk.core.last_exposure = n
	blk.core.last_disagreement = d
	blk.core.last_recruited = 1 if rec else 0
	blk.core.last_valid = 1
	blk.core.last_obs_mode = 1 if (pol == .Carry || pol == .Bounded) else 0
	blk.core.tick += 1
	blk.counters.experiences += 1
	blk.counters.pulse_updates += u64(n)
	blk.counters.pilot_evals += 1
	if n > 2 {
		blk.counters.ext_evals += 1
	}
	return p, k, n, teach_status
}

sigma_block_predict :: #force_inline proc "contextless" (blk: ^Sigma_Block) -> u8 {
	return blk.core.last_pred
}

sigma_block_teach_delayed :: proc "contextless" (blk: ^Sigma_Block, slot: u8, noisy_label: u8) -> u8 {
	return sigma_feedback_cycle(&blk.core, slot, noisy_label & 1, Bank_Mode(blk.core.mode), &blk.counters)
}

sigma_block_tick :: #force_inline proc "contextless" (blk: ^Sigma_Block) {
	blk.core.tick += 1
}

sigma_block_inspect :: proc "contextless" (blk: ^Sigma_Block) -> Sigma_Inspect_64 {
	return Sigma_Inspect_64{
		tick           = blk.core.tick,
		credit         = blk.core.credit,
		n_slots        = blk.core.n_slots,
		q_len          = blk.core.q_len,
		sign           = blk.core.sign,
		mirror_cnt     = blk.core.mirror_cnt,
		policy         = blk.core.policy,
		mode           = blk.core.mode,
		last_slot      = blk.core.last_slot,
		last_pred      = blk.core.last_pred,
		clocks_spent   = blk.core.clocks_spent,
		popcount_ops   = blk.counters.popcount_ops,
		plast_writes   = blk.counters.plast_writes,
		teach_updates  = blk.counters.teach_updates,
		stale_rejected = blk.counters.stale_rejected,
		dup_rejected   = blk.counters.dup_rejected,
		recruits       = blk.counters.recruits,
		budget_viols   = blk.counters.budget_viols,
	}
}

sigma_block_state_digest64 :: proc "contextless" (core: ^Sigma_Core_State) -> u64 {
	raw := ([^]u8)(core)[:SIGMA_CORE_BYTES]
	h: u64 = 0x5253_A001_FEED_C0DE
	for i := 0; i < SIGMA_CORE_BYTES; i += 8 {
		h = sigma_mix64(h, sigma_get_u64(raw, i))
	}
	return h
}

sigma_block_emit_bus_frame :: proc "contextless" (blk: ^Sigma_Block, dst_tile: u8, msg_kind: u8) -> Sigma_Block_Bus_64 {
	k := blk.core.last_slot
	return Sigma_Block_Bus_64{
		magic          = SIGMA_POLICY_ID,
		src_tile       = SIGMA_TILE_ID,
		dst_tile       = dst_tile,
		msg_kind       = msg_kind,
		pred_bit       = blk.core.last_pred,
		tick           = blk.core.tick,
		obs_word       = blk.core.last_word,
		slot_id        = k,
		exposure       = blk.core.last_exposure,
		disagreement   = blk.core.last_disagreement,
		obs_mode       = blk.core.last_obs_mode,
		slot_gen       = blk.core.slot_gen[k],
		credit         = blk.core.credit,
		vote_val       = blk.core.votes[k],
		sign_state     = blk.core.sign,
		recruited      = blk.core.last_recruited,
		teach_status   = blk.core.last_teach_status,
		clocks_spent   = blk.core.clocks_spent,
		lineage_tag    = blk.core.lineage_tag,
		state_digest64 = sigma_block_state_digest64(&blk.core),
	}
}

// Complete native little-endian checkpoint with SHA-256 integrity trailer (944 B).
sigma_checkpoint :: proc(blk: ^Sigma_Block, dst: []u8) -> bool {
	if len(dst) < SIGMA_CKPT_BYTES {
		return false
	}
	sigma_put_u32(dst, 0, SIGMA_CKPT_MAGIC)
	sigma_put_u16(dst, 4, SIGMA_CKPT_VERSION)
	sigma_put_u16(dst, 6, SIGMA_CORE_BYTES)
	sigma_put_u32(dst, 8, blk.core.policy_id)
	sigma_put_u32(dst, 12, blk.core.epoch)

	raw := ([^]u8)(&blk.core)[:SIGMA_CORE_BYTES]
	copy(dst[SIGMA_CKPT_HDR_LEN:SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES], raw)
	dg := sigma_sha256(dst[:SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES])
	copy(dst[SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES:SIGMA_CKPT_BYTES], dg[:])
	return true
}

// Restores complete state only after verifying magic, version, length, policy_id, and SHA-256!
sigma_restore :: proc(blk: ^Sigma_Block, src: []u8) -> bool {
	if len(src) < SIGMA_CKPT_BYTES {
		return false
	}
	if sigma_get_u32(src, 0) != SIGMA_CKPT_MAGIC {
		return false
	}
	if sigma_get_u16(src, 4) != SIGMA_CKPT_VERSION {
		return false
	}
	if sigma_get_u16(src, 6) != SIGMA_CORE_BYTES {
		return false
	}
	if sigma_get_u32(src, 8) != SIGMA_POLICY_ID {
		return false
	}
	dg := sigma_sha256(src[:SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES])
	for i in 0 ..< SIGMA_CKPT_SHA_LEN {
		if dg[i] != src[SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES + i] {
			return false
		}
	}
	tmp: Sigma_Core_State
	dst_raw := ([^]u8)(&tmp)[:SIGMA_CORE_BYTES]
	copy(dst_raw, src[SIGMA_CKPT_HDR_LEN:SIGMA_CKPT_HDR_LEN + SIGMA_CORE_BYTES])
	if tmp.n_slots > SIGMA_BANK_CAP || tmp.delay > SIGMA_MAX_DELAY || tmp.q_len > SIGMA_QUEUE_CAP {
		return false
	}
	if tmp.q_head >= SIGMA_QUEUE_CAP || tmp.q_tail >= SIGMA_QUEUE_CAP {
		return false
	}
	blk.mother = sigma_make_mother()
	blk.core = tmp
	return true
}

// Pack/unpack helpers for the 512-byte dense representation (G4 physical density study).
sigma_pack_512 :: proc "contextless" (core: ^Sigma_Core_State) -> Sigma_Packed_512 {
	p: Sigma_Packed_512
	p.keys = core.keys
	for k in 0 ..< SIGMA_BANK_CAP {
		for j in 0 ..< 16 {
			lo := u8(int(core.traces[k][j * 2]) + 8) & 0xF
			hi := u8(int(core.traces[k][j * 2 + 1]) + 8) & 0xF
			p.traces_nibble[k][j] = lo | (hi << 4)
		}
	}
	for j in 0 ..< 8 {
		lo := u8(int(core.votes[j * 2]) + 8) & 0xF
		hi := u8(int(core.votes[j * 2 + 1]) + 8) & 0xF
		p.votes_nibble[j] = lo | (hi << 4)
	}
	p.residuals_q8 = core.residuals
	p.slot_gen = core.slot_gen
	for i in 0 ..< SIGMA_QUEUE_CAP {
		e := core.queue[i]
		p.queue_packed[i] = u16(e.slot & 0xF) | (u16(e.label & 1) << 4) | ((e.gen & 0x7FF) << 5)
	}
	p.credit = core.credit
	p.tick = core.tick
	p.rng_state = core.rng_state
	p.dither_rng = core.dither_rng
	p.ctrl = {core.n_slots, core.sign, core.mirror_cnt, core.delay, core.q_head, core.q_len}
	return p
}
