package syzygy

import "core:math/bits"

// ── Deliverable A · Four-Clock Constitution & Polarity/Validity Lag Synchrony (SYZ1-G2)

Sync_Counts :: struct {
	e_signed:    i64,
	m_overlap:   u64,
	n_contested: u64,
	n_pp:        u64,
	n_pm:        u64,
	n_mp:        u64,
	n_mm:        u64,
}

Write_Role :: enum u8 {
	Sigma_E_Event   = 0,
	Sigma_T_Thought = 1, // STRICTLY READ-ONLY for halting/scheduling!
	Sigma_X_Stage   = 2, // Pre-staging only (Availability != Authority!)
}

Firewall_Status :: enum u8 {
	Admitted         = 0,
	Refused_ReadOnly = 1,
	Refused_NoEvent  = 2,
	Refused_Lag0_K0  = 3,
}

// LSB (bit 0) = newest event e; bit d = d events ago -> RIGHT SHIFT (>> d)!
sync_counts_lag :: #force_inline proc "contextless" (
	pos_i, neg_i, val_i: u64,
	pos_j, neg_j, val_j: u64,
	d:                   u32,
) -> (sc: Sync_Counts) {
	if d >= 64 do return sc
	c_i := pos_i & neg_i
	c_j := pos_j & neg_j
	pi_s := pos_i >> d
	ni_s := neg_i >> d
	vi_s := val_i >> d
	ci_s := c_i >> d

	ov := vi_s & val_j
	cont := ov & (ci_s | c_j)
	valid_ov := ov & ~(ci_s | c_j)

	sc.n_contested = u64(bits.count_ones(cont))
	sc.n_pp = u64(bits.count_ones(pi_s & pos_j & valid_ov))
	sc.n_pm = u64(bits.count_ones(pi_s & neg_j & valid_ov))
	sc.n_mp = u64(bits.count_ones(ni_s & pos_j & valid_ov))
	sc.n_mm = u64(bits.count_ones(ni_s & neg_j & valid_ov))
	sc.m_overlap = u64(bits.count_ones(valid_ov))
	sc.e_signed = i64(sc.n_pp + sc.n_mm) - i64(sc.n_pm + sc.n_mp)
	return sc
}

// Exact floored u128 overlap ranking: |E_1| * M_2 > |E_2| * M_1, subject to M >= min_m!
sync_rank_best_lag :: proc "contextless" (
	pos_i, neg_i, val_i: u64,
	pos_j, neg_j, val_j: u64,
	min_m:               u64,
) -> (best_d: u32, best_e: i64, best_m: u64, found: bool) {
	best_ae: u128 = 0
	best_bm: u128 = 1
	for d in u32(1)..<63 {
		sc := sync_counts_lag(pos_i, neg_i, val_i, pos_j, neg_j, val_j, d)
		if sc.m_overlap == 0 || sc.m_overlap < min_m do continue
		ae := u128(sc.e_signed if sc.e_signed >= 0 else -sc.e_signed)
		m  := u128(sc.m_overlap)
		if !found || ae * best_bm > best_ae * m {
			found   = true
			best_ae = ae
			best_bm = m
			best_d  = d
			best_e  = sc.e_signed
			best_m  = sc.m_overlap
		}
	}
	return best_d, best_e, best_m, found
}

// Synchrony write-role firewall + event-clock gate + lag-0 common-driver K_ij gate
sync_admit_pe_write :: #force_inline proc "contextless" (
	role:     Write_Role,
	clocks:   ^Four_Clocks_64,
	lag_d:    u32,
	k_ij_int: i64,
) -> Firewall_Status {
	if role == .Sigma_T_Thought {
		return .Refused_ReadOnly
	}
	if lag_d == 0 && k_ij_int == 0 {
		return .Refused_Lag0_K0
	}
	if clocks.e_event <= clocks.last_sync_e {
		return .Refused_NoEvent
	}
	clocks.last_sync_e = clocks.e_event
	clocks.witness_count += 1
	clocks.pe_writes += 1
	return .Admitted
}

// Pack 64-event sequence (0=oldest, 63=newest -> LSB) with Belnap {0=F, 1=T, 2=Contested, 3=Unknown}
@(private)
pack_belnap_64 :: proc "contextless" (seq: [64]u8) -> (pos, neg, val: u64) {
	for idx in 0..<64 {
		bpos := u32(63 - idx)
		switch seq[idx] {
		case 0: val |= u64(1) << bpos; neg |= u64(1) << bpos
		case 1: val |= u64(1) << bpos; pos |= u64(1) << bpos
		case 2: val |= u64(1) << bpos; pos |= u64(1) << bpos; neg |= u64(1) << bpos
		case 3: // Unknown: val bit stays 0!
		}
	}
	return pos, neg, val
}

Sync_Report :: struct {
	d18_e_signed:          i64,
	d18_m_overlap:         u64,
	unfloored_picked_d:    u32,  // hijacked (!= 18!)
	floored_picked_d:      u32,  // exact 18!
	belnap_m_after_mask:   u64,  // 46 - 8 = 38
	belnap_n_contested:    u64,  // exact 4
	echo_witness_count:    u32,  // exact 1 across 20 thought ticks!
	echo_pe_writes:        u32,  // exact 1!
	lag0_e_signed:         i64,  // 64
	lag0_wire_blocked:     bool,
	sigma_t_write_refused: bool,
}

run_syz1_g2_sync :: proc() -> (rep: Sync_Report) {
	rng: u64 = 20261220
	ev_i: [64]u8
	ev_j: [64]u8
	for t in 0..<64 {
		ev_i[t] = u8(syz_sm64(&rng) & 1)
	}
	for t in 0..<64 {
		if t < 18 { ev_j[t] = u8(syz_sm64(&rng) & 1) }
		else      { ev_j[t] = 1 - ev_i[t - 18] } // true inverted causal lag d = 18!
	}
	// Inject 1 noise flip at t=25 + lucky 2/2 tail match at d=62 so unfloored |E|/M gets hijacked!
	ev_j[25] = 1 - ev_j[25]
	ev_j[62] = ev_i[0]
	ev_j[63] = ev_i[1]

	pi, ni, vi := pack_belnap_64(ev_i)
	pj, nj, vj := pack_belnap_64(ev_j)

	sc18 := sync_counts_lag(pi, ni, vi, pj, nj, vj, 18)
	rep.d18_e_signed  = sc18.e_signed
	rep.d18_m_overlap = sc18.m_overlap

	rep.unfloored_picked_d, _, _, _ = sync_rank_best_lag(pi, ni, vi, pj, nj, vj, 1)
	rep.floored_picked_d, _, _, _   = sync_rank_best_lag(pi, ni, vi, pj, nj, vj, 8)

	// Belnap contention & unknown masking: 4 Unknown (20..23) + 4 Contested (26..29)
	ev_jb := ev_j
	for k in 20..<24 do ev_jb[k] = 3
	for k in 26..<30 do ev_jb[k] = 2
	pjb, njb, vjb := pack_belnap_64(ev_jb)
	scb := sync_counts_lag(pi, ni, vi, pjb, njb, vjb, 18)
	rep.belnap_m_after_mask = scb.m_overlap
	rep.belnap_n_contested  = scb.n_contested

	// 20 internal thought ticks at Delta_e == 0 -> witness_count == 1, pe_writes == 1!
	clk := Four_Clocks_64{e_event = 1, last_sync_e = 0}
	for _ in 0..<20 {
		clk.tau_thought += 1
		_ = sync_admit_pe_write(.Sigma_E_Event, &clk, 18, 1)
	}
	rep.echo_witness_count = clk.witness_count
	rep.echo_pe_writes     = clk.pe_writes

	// Lag-0 common-driver gate: E(0)=64/64, K_ij == 0 -> blocked!
	sc0 := sync_counts_lag(pi, ni, vi, pi, ni, vi, 0)
	rep.lag0_e_signed = sc0.e_signed
	clk0 := Four_Clocks_64{e_event = 2, last_sync_e = 1}
	rep.lag0_wire_blocked = (sync_admit_pe_write(.Sigma_E_Event, &clk0, 0, 0) == .Refused_Lag0_K0)

	// Sigma^T read-only firewall
	rep.sigma_t_write_refused = (sync_admit_pe_write(.Sigma_T_Thought, &clk0, 18, 1) == .Refused_ReadOnly)
	return rep
}
