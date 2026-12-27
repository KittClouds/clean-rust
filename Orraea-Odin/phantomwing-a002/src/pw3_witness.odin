package phantomwing_a002

// ============================================================================
// C3: Margin-Gated Version-Space Minimax-Halving QBC Witness Arbiter
//   Fixes a001's targetfit fallback false-promotion leak (81 clean / 91 noisy)
//   while retaining 0 false promotions on shared_source & closed channels!
//   Also verifies 2-hypothesis & K<=16 committee minimax-halving arbitration.
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

import pw "../../phantomwing/src"

PW3_Arb_Outcome :: struct {
	chosen_tt:   u64,
	promoted:    bool,
	abstained:   bool,
	queries:     int,
	margin:      i32,
	belnap:      u8,
}

// Margin-gated 2-hypothesis arbiter (replaces a001 targetfit fallback!).
// Requires strict witness evidence margin >= min_margin to promote challenger;
// NEVER falls back to training fit when witness queries don't separate rivals!
pw3_arbitrate_pair_strict :: proc "contextless" (
	active_tt: u32,
	chal_tt: u32,
	avail_mask: u32,
	truth: u32,
	budget: int,
	channel: u8,
	min_margin: i32,
	rng: ^PW3_Rng,
) -> (out: PW3_Arb_Outcome) {
	if active_tt == chal_tt {
		out.chosen_tt = u64(active_tt)
		out.belnap = pw.PW_BELNAP_TRUE
		return out
	}
	if channel == pw.PW_WIT_CLOSED || channel == pw.PW_WIT_SHARED_SOURCE {
		out.chosen_tt = u64(active_tt)
		out.abstained = true
		out.belnap = pw.PW_BELNAP_NEITHER if channel == pw.PW_WIT_CLOSED else pw.PW_BELNAP_CONTESTED
		return out
	}

	diff := avail_mask & (active_tt ~ chal_tt)
	if diff == 0 {
		// No discriminating probe available: ABSTAIN honestly instead of targetfit leak!
		out.chosen_tt = u64(active_tt)
		out.abstained = true
		out.belnap = pw.PW_BELNAP_NEITHER
		return out
	}

	score_act: i32 = 0
	score_ch:  i32 = 0
	rem := diff
	for _ in 0 ..< budget {
		if rem == 0 { break }
		q := rem & (~rem + 1)
		rem &= rem - 1
		out.queries += 1

		obs := truth & q
		if channel == pw.PW_WIT_NOISY_10 && pw3_rng_range(rng, 10) == 0 {
			obs ~= q
		}
		if (active_tt & q) == obs { score_act += 1 } else { score_act -= 1 }
		if (chal_tt & q) == obs   { score_ch  += 1 } else { score_ch  -= 1 }
		// Early stop once decisive margin is reached!
		if score_ch - score_act >= min_margin || score_act - score_ch >= min_margin {
			break
		}
	}

	out.margin = score_ch - score_act
	if out.margin >= min_margin {
		out.chosen_tt = u64(chal_tt)
		out.promoted = true
		out.belnap = pw.PW_BELNAP_TRUE
	} else if -out.margin >= min_margin {
		out.chosen_tt = u64(active_tt)
		out.belnap = pw.PW_BELNAP_FALSE
	} else {
		out.chosen_tt = u64(active_tt)
		out.abstained = true
		out.belnap = pw.PW_BELNAP_CONTESTED
	}
	return out
}

// Margin-gated K<=16 Version-Space Minimax-Halving QBC Arbiter (64-bit).
// Policy: 0=random, 1=top2_disagree, 2=minimax_qbc, 3=minimax_qbc_margin_abstain.
pw3_arbitrate_qbc64 :: proc "contextless" (
	comm: []u64,
	kn: int,
	avail_mask: u64,
	truth: u64,
	budget: int,
	policy: int,
	noisy: bool,
	shared_deception: bool,
	min_margin: i32,
	rng: ^PW3_Rng,
) -> (out: PW3_Arb_Outcome) {
	if kn <= 1 {
		out.chosen_tt = comm[0]
		out.belnap = pw.PW_BELNAP_TRUE
		return out
	}
	if shared_deception {
		out.chosen_tt = comm[0]
		out.abstained = true
		out.belnap = pw.PW_BELNAP_CONTESTED
		return out
	}

	scores: [16]i32
	rem := avail_mask
	for _ in 0 ..< budget {
		if rem == 0 { break }
		q_bit: u64 = 0
		if policy == 0 {
			n := pw3_pop64(rem)
			pick := pw3_rng_range(rng, n)
			tmp := rem
			for k := 0; k <= pick; k += 1 {
				q_bit = tmp & (~tmp + 1)
				tmp &= tmp - 1
			}
		} else if policy == 1 {
			diff := rem & (comm[0] ~ comm[1])
			if diff == 0 { break }
			q_bit = diff & (~diff + 1)
		} else {
			best_s := -1_000_000
			max_w := scores[0]
			for i in 1 ..< kn { if scores[i] > max_w { max_w = scores[i] } }
			tmp := rem
			for tmp != 0 {
				bit := tmp & (~tmp + 1)
				tmp &= tmp - 1
				c1, act := 0, 0
				for i in 0 ..< kn {
					if scores[i] >= max_w - 3 {
						act += 1
						if (comm[i] & bit) != 0 { c1 += 1 }
					}
				}
				if c1 == 0 || c1 == act { continue }
				sc := min(c1, act - c1) * 10
				if ((comm[0] ~ comm[1]) & bit) != 0 { sc += 1 }
				if sc > best_s { best_s = sc; q_bit = bit }
			}
			if q_bit == 0 { break }
		}

		rem &= ~q_bit
		out.queries += 1
		obs := truth & q_bit
		if noisy && pw3_rng_range(rng, 10) == 0 { obs ~= q_bit }
		for i in 0 ..< kn {
			if (comm[i] & q_bit) == obs { scores[i] += 3 } else { scores[i] -= 3 }
		}
	}

	bi := 0
	second := i32(-1_000_000)
	for i in 1 ..< kn {
		if scores[i] > scores[bi] {
			second = scores[bi]
			bi = i
		} else if scores[i] > second {
			second = scores[i]
		}
	}
	out.margin = scores[bi] - second
	if policy == 3 && bi != 0 && out.margin < min_margin {
		// Margin too thin to safely promote rival over active comm[0]: abstain!
		out.chosen_tt = comm[0]
		out.abstained = true
		out.belnap = pw.PW_BELNAP_CONTESTED
		return out
	}
	out.chosen_tt = comm[bi]
	out.promoted = (bi != 0)
	out.belnap = pw.PW_BELNAP_TRUE
	return out
}
