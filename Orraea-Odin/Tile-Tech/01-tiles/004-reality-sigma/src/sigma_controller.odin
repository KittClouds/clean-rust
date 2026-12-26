package reality_sigma

// ============================================================================
// Organ B · Measurement Controller (Zero-Float)
// Two-clock pilot -> D = popcount(S1 ^ S2) -> N_t in {2, 16} (or fixed arm)
// Mandatory invariant for capped arms: B_{t+1} = B_t + 9 - N_t >= 0.
// Exact 5-bit-plane ripple integration with even ties going to first pulse.
// ============================================================================

sigma_disagreement :: #force_inline proc "contextless" (s1, s2: u32) -> int {
	return sigma_pop32(s1 ~ s2)
}

sigma_choose_exposure :: #force_inline proc "contextless" (
	policy:       Obs_Policy,
	disagreement: int,
	credit:       i32,
	coin:         u32,
	weak_oracle:  bool,
	thresh:       int = 7,
) -> u8 {
	switch policy {
	case .Auto, .Carry:
		return 16 if disagreement > thresh else 2
	case .Cap, .Bounded:
		if disagreement > thresh && credit >= 7 {
			return 16
		}
		return 2
	case .Fixed_2:
		return 2
	case .Fixed_9:
		return 9
	case .Fixed_16:
		return 16
	case .Random:
		return 16 if (coin & 1) != 0 else 2
	case .Oracle:
		return 16 if weak_oracle else 2
	}
	return 2
}

// Updates clock credit and returns false if invariant B_t >= 0 was violated (for capped arms).
sigma_charge_budget :: #force_inline proc "contextless" (
	policy:   Obs_Policy,
	credit:   ^i32,
	exposure: u8,
	clocks:   ^u64,
	budget_per_sample: i32 = 9,
) -> bool {
	credit^ += budget_per_sample - i32(exposure)
	clocks^ += u64(exposure)
	if (policy == .Cap || policy == .Bounded) && credit^ < 0 {
		return false
	}
	return true
}

// Exact 5-bit-plane vertical ripple-carry counter matching experiment.py lines 53-61:
// Majority across n <= 16 pulses; even ties break strictly to first pulse `first_pulse`.
sigma_majority_integrate :: proc "contextless" (pulses: []u32, n: int) -> u32 {
	if n <= 0 {
		return 0
	}
	first_pulse := pulses[0]
	if n == 2 {
		return first_pulse
	}
	planes: [5]u32
	for t in 0 ..< n {
		z := pulses[t]
		for i in 0 ..< 5 {
			carry := z & planes[i]
			planes[i] = planes[i] ~ z
			z = carry
		}
	}
	out: u32 = 0
	for i in 0 ..< SIGMA_WIRES {
		cnt := 0
		for j in 0 ..< 5 {
			cnt += int((planes[j] >> uint(i)) & 1) << uint(j)
		}
		tie := int((first_pulse >> uint(i)) & 1)
		if 2 * cnt + tie > n {
			out |= u32(1) << uint(i)
		}
	}
	return out
}

// Helper for full single-step sensing using pre-recorded sensor words (G3 parity)
// or native xorshift32 / carry_mod32.
sigma_integrate_from_words :: proc "contextless" (
	words:   []u32, // length >= n; words[0] = s1, words[1] = s2
	policy:  Obs_Policy,
	credit:  i32,
	coin:    u32,
	weak:    bool,
) -> (out_word: u32, exposure: u8, disagreement: u8) {
	d := sigma_disagreement(words[0], words[1])
	n := sigma_choose_exposure(policy, d, credit, coin, weak)
	if n == 2 {
		return words[0], 2, u8(d)
	}
	return sigma_majority_integrate(words, int(n)), n, u8(d)
}

sigma_sense_step_native :: proc "contextless" (
	x:           u32,
	weak:        bool,
	trap:        bool,
	policy:      Obs_Policy,
	credit:      i32,
	res:         ^[SIGMA_WIRES]u16,
	sensor_rng:  ^u32,
	policy_coin: u32,
	use_dither:  bool = false,
	dither_rng:  ^u32 = nil,
) -> (out_word: u32, exposure: u8, disagreement: u8, pulses_used: u8) {
	pilot_weak := weak != trap
	is_carry := (policy == .Carry || policy == .Bounded)

	pulses: [16]u32
	if is_carry {
		if use_dither && dither_rng != nil {
			pulses[0] = sigma_sense_dither_mod32(x, pilot_weak, res, dither_rng)
			pulses[1] = sigma_sense_dither_mod32(x, pilot_weak, res, dither_rng)
		} else {
			pulses[0] = sigma_sense_carry_mod32(x, pilot_weak, res)
			pulses[1] = sigma_sense_carry_mod32(x, pilot_weak, res)
		}
	} else {
		pulses[0] = sigma_sense_stochastic_xorshift(x, pilot_weak, sensor_rng)
		pulses[1] = sigma_sense_stochastic_xorshift(x, pilot_weak, sensor_rng)
	}

	d := sigma_disagreement(pulses[0], pulses[1])
	n := sigma_choose_exposure(policy, d, credit, policy_coin, weak)
	if n == 2 {
		return pulses[0], 2, u8(d), 2
	}
	for t := 2; t < int(n); t += 1 {
		if is_carry {
			if use_dither && dither_rng != nil {
				pulses[t] = sigma_sense_dither_mod32(x, weak, res, dither_rng)
			} else {
				pulses[t] = sigma_sense_carry_mod32(x, weak, res)
			}
		} else {
			pulses[t] = sigma_sense_stochastic_xorshift(x, weak, sensor_rng)
		}
	}
	return sigma_majority_integrate(pulses[:], int(n)), n, u8(d), n
}
