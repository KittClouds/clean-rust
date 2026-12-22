package bionic_chronos_ocellus

// ============================================================================
// Organ II · Stride-1+2 Jeffress Coincidence Delay-Line Bank (16-ch, 2-slot ring)
// Zero floats, 33 bins spanning [-8.0 .. +8.0] ticks/channel at 0.5-tick/ch resolution.
// Recovers signed sub-tick lag tau_q8 via exact integer 3-bin centroid around peak!
// ============================================================================

Jeffress_Bank :: struct {
	ts:           [JEFFRESS_CHANNELS][JEFFRESS_SLOTS]u32,
	pol:          [JEFFRESS_CHANNELS][JEFFRESS_SLOTS]i8,
	head:         [JEFFRESS_CHANNELS]u8,
	cnt:          [JEFFRESS_CHANNELS]u8,
	bins:         [JEFFRESS_BINS]u16,
	total_votes:  u32,
	digest:       u64,
}

jeffress_reset :: proc "contextless" (jb: ^Jeffress_Bank) {
	jb^ = {}
	jb.digest = chronos_fnv1a_init()
}

// Feed one event spike into the 16-channel delay-line ring and vote across Stride-1 and Stride-2 neighbors.
jeffress_ingest :: proc "contextless" (jb: ^Jeffress_Bank, ev: ^Chronos_Event_16) {
	if ev.polarity == 0 || int(ev.channel_x) >= JEFFRESS_CHANNELS {
		return
	}
	ch := int(ev.channel_x)
	t_now := ev.timestamp
	p_now := ev.polarity
	jb.digest = chronos_fnv1a_step(jb.digest, u64(t_now) | (u64(ch) << 32) | (u64(u8(p_now)) << 48))

	// Check Stride-1 and Stride-2 neighbors in both directions (negative & positive delta_ch).
	strides := [2]int{1, 2}
	for si in 0 ..< 2 {
		st := strides[si]
		for dir in 0 ..< 2 {
			nb := (ch - st) if dir == 0 else (ch + st)
			if nb < 0 || nb >= JEFFRESS_CHANNELS {
				continue
			}
			nc := int(jb.cnt[nb])
			for sl in 0 ..< nc {
				if jb.pol[nb][sl] != p_now {
					continue
				}
				dt_raw := i64(t_now) - i64(jb.ts[nb][sl])
				// Only causal arrivals (dt >= 0) within max lag window!
				max_dt := i64(st * JEFFRESS_MAX_LAG)
				if dt_raw < 0 || dt_raw > max_dt {
					continue
				}
				// Stride-2 baseline doubles SNR and halves jitter error => weight 2; Stride-1 weight 1.
				w_vote := u16(1) if st == 1 else u16(2)
				lag_q1 := (dt_raw * 2) if st == 1 else dt_raw
				if dir == 1 {
					lag_q1 = -lag_q1
				}
				bin := JEFFRESS_CENTER + int(lag_q1)
				if bin >= 0 && bin < JEFFRESS_BINS {
					if int(jb.bins[bin]) + int(w_vote) <= 65535 {
						jb.bins[bin] += w_vote
						jb.total_votes += u32(w_vote)
					}
				}
			}
		}
	}

	// Push current spike into channel's 2-slot ring buffer.
	h := int(jb.head[ch])
	jb.ts[ch][h] = t_now
	jb.pol[ch][h] = p_now
	jb.head[ch] = u8((h + 1) & 1)
	if jb.cnt[ch] < JEFFRESS_SLOTS {
		jb.cnt[ch] += 1
	}
}

// Read out coherent motion lag tau_q8 (ticks/channel * 256) using pure-integer 3-bin centroid.
// Refuses incoherent Poisson noise when 3-bin peak fraction fails concentration threshold!
jeffress_readout :: proc "contextless" (jb: ^Jeffress_Bank, min_peak: int = 8, min_conc_bp: int = 2500) -> Chronos_Motion_32 {
	out := Chronos_Motion_32{
		ttc_ticks    = -1,
		total_votes  = u16(min(jb.total_votes, 65535)),
		belnap       = BELNAP_UNKNOWN,
		motion_kind  = MOTION_STASIS,
		epoch_digest = jb.digest,
	}
	if jb.total_votes == 0 {
		return out
	}

	// Find peak 3-bin window [b-1, b, b+1] (handles ±1-tick jitter cleanly!).
	best_b := JEFFRESS_CENTER
	best_sum := -1
	best_center := -1
	for b := 0; b < JEFFRESS_BINS; b += 1 {
		s := int(jb.bins[b])
		if b > 0 { s += int(jb.bins[b - 1]) }
		if b + 1 < JEFFRESS_BINS { s += int(jb.bins[b + 1]) }
		c := int(jb.bins[b])
		if s > best_sum || (s == best_sum && c > best_center) {
			best_sum = s
			best_b = b
			best_center = c
		}
	}

	out.peak_votes = u16(min(best_sum, 65535))
	conc_bp := (best_sum * 10000) / int(jb.total_votes)
	if best_sum < min_peak || conc_bp < min_conc_bp {
		out.motion_kind = MOTION_NOISE_REFUSED
		out.belnap = BELNAP_FALSE
		return out
	}

	// Exact integer 3-bin centroid in Q8 (1 bin = 0.5 tick/ch = 128 in Q8!).
	num: i64 = 0
	den: i64 = 0
	lo := max(0, best_b - 1)
	hi := min(JEFFRESS_BINS - 1, best_b + 1)
	for b := lo; b <= hi; b += 1 {
		w := i64(jb.bins[b])
		num += i64(b - JEFFRESS_CENTER) * 128 * w
		den += w
	}
	out.tau_q8 = i32(num / max(den, 1))
	out.motion_kind = MOTION_LATERAL
	out.belnap = BELNAP_TRUE
	return out
}
