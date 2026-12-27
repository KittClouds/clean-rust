package elitzur_a001

// ELITZUR-A001 Module 3: Salih-Li-Al-Amri-Zubairy (SLAZ 2013) Chained Quantum Zeno
// Counterfactual Communication (Zero-Float Exact Nested Pythagorean Cavities).
// Outer cavity (A <-> B, M cycles, splitter sp_M) coupled to inner cavity (B <-> C, N cycles, splitter sp_N):
//   - Bob sends bit = 0 (OPEN channel C): inner loop drains B into detector D3 -> outer Zeno freezes
//     photon at Port A! On every Port A click, ZERO photon was detected in Channel C!
//   - Bob sends bit = 1 (BLOCK channel C): inner Zeno freezes amplitude in B -> outer loop coherently
//     rotates photon from A -> Port B! On every Port B click, ZERO photon hit Bob's blocker!
// Zero floats, zero heap allocations, zero `do`.

SLAZ_Outcome :: struct {
	p_port_a_ppm:       u32, // Decode bit = 0 (Bob OPEN)
	p_port_b_ppm:       u32, // Decode bit = 1 (Bob BLOCK)
	p_channel_abort_ppm: u32, // Photon entered channel C / D3 (trial aborted & discarded!)
	total_ppm:          u32, // Exact conservation audit == 1_000_000
}

elz_slaz_eval :: proc "contextless" (sp_outer, sp_inner: Pythag_Splitter, bob_bit: u8) -> (res: SLAZ_Outcome) {
	a: i64 = ELZ_ONE
	b: i64 = 0
	c: i64 = 0
	abort_q60: i128 = 0
	bob_blocks := (bob_bit & 1) != 0

	for _ in u32(0) ..< sp_outer.n {
		a, b = apply_splitter_real(a, b, sp_outer)
		for _ in u32(0) ..< sp_inner.n {
			b, c = apply_splitter_real(b, c, sp_inner)
			if bob_blocks {
				abort_q60 += real_prob_q60(c)
				c = 0
			}
		}
		if !bob_blocks {
			// Channel C exits into detector D3 after N inner cycles
			abort_q60 += real_prob_q60(c)
			c = 0
		}
	}
	pa := real_prob_q60(a)
	pb := real_prob_q60(b)
	res.p_port_a_ppm        = q60_to_ppm(pa)
	res.p_port_b_ppm        = q60_to_ppm(pb)
	res.p_channel_abort_ppm = q60_to_ppm(abort_q60)
	res.total_ppm           = q60_to_ppm(pa + pb + abort_q60)
	return res
}

Counterfactual_Tx_Result :: struct {
	msg_sent:              u64,
	msg_received:          u64,
	bits_correct:          int,
	accepted_zero_particle: int, // every accepted bit had ZERO photon clicks in Channel C!
	aborted_trials:        int, // retried trials where a photon DID hit Channel C / D3 (honest overhead!)
	total_attempts:        int,
}

// Counterfactually transmit a 64-bit word `msg` from Bob to Alice using chained Zeno (sp_outer, sp_inner).
// Whenever a trial hits D3/Bob (abort), Alice retries that bit slot; when Port A or B clicks, Alice decodes
// bit=0 (Port A) or bit=1 (Port B) with ZERO channel particles on that accepted trial!
elz_counterfactual_tx64 :: proc "contextless" (
	sp_outer, sp_inner: Pythag_Splitter,
	msg:                u64,
	seed:               u64,
) -> (res: Counterfactual_Tx_Result) {
	res.msg_sent = msg
	o0 := elz_slaz_eval(sp_outer, sp_inner, 0)
	o1 := elz_slaz_eval(sp_outer, sp_inner, 1)
	rng := seed

	for bit_idx in u32(0) ..< 64 {
		b_true := u8((msg >> bit_idx) & 1)
		out := o1 if b_true == 1 else o0
		// Retry until Alice gets an accepted Port A or Port B click (max 64 retries guard)
		for _ in 0 ..< 64 {
			res.total_attempts += 1
			u := u32(elz_rng_next(&rng) % 1_000_000)
			if u < out.p_port_a_ppm {
				// Port A -> decoded 0 (zero channel photon on this accepted trial!)
				res.accepted_zero_particle += 1
				if b_true == 0 { res.bits_correct += 1 }
				break
			} else if u < out.p_port_a_ppm + out.p_port_b_ppm {
				// Port B -> decoded 1 (zero channel photon on this accepted trial!)
				res.accepted_zero_particle += 1
				res.msg_received |= u64(1) << bit_idx
				if b_true == 1 { res.bits_correct += 1 }
				break
			} else {
				res.aborted_trials += 1
			}
		}
	}
	return res
}
