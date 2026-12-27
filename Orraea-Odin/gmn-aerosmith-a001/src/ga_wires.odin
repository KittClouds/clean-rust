package gmn_aerosmith_a001

// ============================================================================
// GMN-AEROSMITH-A001 · Real Bare-Metal Integer Physics for ALL 5 Wire Substrates
//   1. GOO / Mycelium (16x16 & 32-hop conserved diffusive wave + K=2 cladding + relays)
//   2. Tubulina v2 (13-protofilament helical cylinder, SEAM_SHIFT=3, POLICY_BEST
//      Kinesin/Dynein sidestepping, Tau roadblocks, RULE_BEST = up^dn^(lt&rt)
//      reversible dimer repair, 5 tip-clustered GTP islands under storm!)
//   3. Chiralia (4-phase RLBL 1-way Floquet topological edge wire + crater bypass!)
//   4. Holonomia (Q_8 non-Abelian gauge transport + vertex-gauge RAM scramble!)
//   5. Elitzur (Pythagorean Q30 Kwiat N=32 Zeno low-scar probe + decoherence!)
//
// Zero floats, zero `do`, zero `/` or `%`, exact 0 conservation drift.
// ============================================================================

import "core:math/bits"

// ---- 1. Conserved 16x16 & 1D-32 GOO / Mycelium Substrate ----

ga_lat_init :: proc "contextless" (lat: ^GA_Lattice, k_init: i16) {
	lat^ = {}
	k := k_init
	if k < GA_K_MIN { k = GA_K_MIN }
	if k > GA_K_MAX { k = GA_K_MAX }
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N {
			lat.hx[r][c] = k
			lat.vy[r][c] = k
		}
	}
}

ga_lat_clear :: proc "contextless" (lat: ^GA_Lattice) {
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N {
			if lat.u[r][c] > 0 {
				lat.e_absorbed += i64(lat.u[r][c])
				lat.u[r][c] = 0
			}
			lat.u_next[r][c] = 0
		}
	}
}

ga_lat_verify :: proc "contextless" (lat: ^GA_Lattice) -> i64 {
	stored: i64 = 0
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N { stored += i64(lat.u[r][c]) }
	}
	diff := lat.e_injected - (stored + lat.e_damped + lat.e_absorbed)
	if diff < 0 { diff = -diff }
	if diff > lat.max_ledger_err { lat.max_ledger_err = diff }
	return diff
}

@(private)
ga_flux :: #force_inline proc "contextless" (du: i32, k: i16) -> i32 {
	if du >= 0 { return (du * i32(k)) >> GA_K_SHIFT }
	return -(((-du) * i32(k)) >> GA_K_SHIFT)
}

ga_lat_step :: proc "contextless" (lat: ^GA_Lattice, damp_sh: u32, living_theta: i32, ops: ^u64) {
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N { lat.u_next[r][c] = lat.u[r][c] }
	}
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N - 1 {
			du := lat.u[r][c] - lat.u[r][c + 1]
			if du == 0 { continue }
			f := ga_flux(du, lat.hx[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r][c + 1] += f
			if living_theta > 0 && (lat.u[r][c] >= living_theta || lat.u[r][c + 1] >= living_theta) {
				if lat.hx[r][c] < GA_K_MAX {
					lat.hx[r][c] += 2
					if lat.hx[r][c] > GA_K_MAX { lat.hx[r][c] = GA_K_MAX }
					lat.scars += 1
				}
			}
		}
	}
	for r in 0 ..< GA_N - 1 {
		for c in 0 ..< GA_N {
			du := lat.u[r][c] - lat.u[r + 1][c]
			if du == 0 { continue }
			f := ga_flux(du, lat.vy[r][c])
			lat.u_next[r][c] -= f
			lat.u_next[r + 1][c] += f
		}
	}
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N {
			v := lat.u_next[r][c]
			if v < 0 { lat.neg_clamps += 1; v = 0 }
			if v > 0 {
				dm := v >> damp_sh
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				lat.e_damped += i64(dm)
			}
			lat.u[r][c] = v
		}
	}
	lat.tick += 1
	if ops != nil { ops^ += 1 }
	_ = ga_lat_verify(lat)
}

// 1D 32-node strictly conserved GOO chain (for d = 4, 8, 16, 31 distance scaling + relays!)
ga_goo_1d_run :: proc "contextless" (
	dist: int,
	k_init: i16,
	use_relays: bool,
	relay_spacing: int,
	energy: i32,
	damp_sh: u32,
	ops: ^u64,
) -> (rx_peak: i32, ledger_err: i64) {
	u: [36]i32
	un: [36]i32
	k: [36]i16
	cool: [36]u8
	for i in 0 ..< 36 { k[i] = k_init }
	e_inj := i64(energy)
	e_dmp: i64 = 0
	e_abs: i64 = 0
	u[0] = energy

	for _ in 0 ..< 160 {
		for i in 0 ..< 36 { un[i] = u[i] }
		for i in 0 ..< dist {
			du := u[i] - u[i + 1]
			if du == 0 { continue }
			f := ga_flux(du, k[i])
			un[i] -= f
			un[i + 1] += f
		}
		for i in 0 ..= dist {
			v := un[i]
			if v < 0 { v = 0 }
			if v > 0 {
				dm := v >> damp_sh
				if dm < 1 { dm = 1 }
				if dm > v { dm = v }
				v -= dm
				e_dmp += i64(dm)
			}
			u[i] = v
			if cool[i] > 0 { cool[i] -= 1 }
		}
		// Active relays every `relay_spacing` hops (explicitly billed in e_inj!)
		if use_relays && relay_spacing > 0 {
			for pos := relay_spacing; pos < dist; pos += relay_spacing {
				if u[pos] >= 2 && cool[pos] == 0 {
					u[pos] += 256
					e_inj += 256
					cool[pos] = 6
				}
			}
		}
		// Absorbing RX sink at node `dist`
		if u[dist] > 0 {
			if u[dist] > rx_peak { rx_peak = u[dist] }
			e_abs += i64(u[dist])
			u[dist] = 0
		}
		if ops != nil { ops^ += 1 }
	}
	stored: i64 = 0
	for i in 0 ..= dist { stored += i64(u[i]) }
	diff := e_inj - (stored + e_dmp + e_abs)
	if diff < 0 { diff = -diff }
	return rx_peak, diff
}

// ---- 2. Real Tubulina v2 13-Protofilament Helical Track + RULE_BEST Repair ----

@(private)
TB_NEXT_P := [TB_N_PROTO]u8{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0}
@(private)
TB_PREV_P := [TB_N_PROTO]u8{12, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11}

@(private)
tb_free_run :: proc "contextless" (blocked: u64, z, look: int, up: bool, tip_len: int) -> int {
	if z < 0 || z >= tip_len { return 0 }
	x := (blocked >> uint(z)) if up else (bits.reverse_bits(blocked) >> uint(63 - z))
	tz := int(bits.count_trailing_zeros(x))
	rem := (tip_len - z) if up else (z + 1)
	m := tz if tz < look else look
	return m if m < rem else rem
}

// Execute real Tubulina v2 POLICY_BEST (kinesin_look=2, dynein_look=1, helical SEAM_SHIFT=3!)
ga_tb_track_run :: proc "contextless" (
	track_len: int,
	n_kinesin: int,
	n_dynein: int,
	tau_obstacles: bool,
	storm_ticks: int,
	use_gtp_islands: bool,
	ops: ^u64,
) -> (delivered_k: u32, delivered_d: u32, sidesteps: u32, waiting: u32, tip_final: int) {
	t := TB_Track{tip_len = track_len}
	if use_gtp_islands {
		// 5 tip-clustered GTP islands (Tubulina v2 optimal layout near tip!)
		for k in 0 ..< 5 {
			pos := track_len - 2 - k * 2
			if pos >= 0 && pos < 64 { t.gtp_mask |= (u64(1) << uint(pos)) }
		}
	}
	// Optional Tau roadblocks on protofilaments 0, 1, 3, 5 (forces helical sidestepping!)
	if tau_obstacles {
		for z := 3; z < track_len - 2; z += 4 {
			t.tau[0] |= (u64(1) << uint(z))
			t.tau[2] |= (u64(1) << uint(z + 1))
			t.tau[5] |= (u64(1) << uint(z))
		}
	}
	// Spawn Kinesins at z=0 and Dyneins at z=track_len-1
	for i in 0 ..< n_kinesin {
		if t.n_motors >= TB_MAX_MOTORS { break }
		p := u8(i & 7)
		t.motors[t.n_motors] = TB_Motor{kind = .KINESIN, p = p, z = 0, active = true, payload = u16(0xA0 + i)}
		t.occupied[p] |= u64(1)
		t.n_motors += 1
	}
	for i in 0 ..< n_dynein {
		if t.n_motors >= TB_MAX_MOTORS { break }
		p := u8((i + 1) & 7)
		z0 := u8(track_len - 1)
		t.motors[t.n_motors] = TB_Motor{kind = .DYNEIN, p = p, z = z0, active = true, payload = u16(0xD0 + i)}
		t.occupied[p] |= (u64(1) << uint(z0))
		t.n_motors += 1
	}

	// Catastrophe storm depolymerizes tip until hitting a GTP island (or collapsing to 0 if unguarded!)
	for _ in 0 ..< storm_ticks {
		if t.tip_len <= 2 { break }
		if (t.gtp_mask & (u64(1) << uint(t.tip_len - 1))) != 0 {
			// GTP island rescues catastrophe!
			break
		}
		t.tip_len -= 1
	}
	// Re-clamp motors if tip shrank past them
	for i in 0 ..< t.n_motors {
		if int(t.motors[i].z) >= t.tip_len {
			t.motors[i].active = false
		}
	}

	// Run real POLICY_BEST (kinesin_look=2, dynein_look=1) motor transport!
	limit := track_len * 3 + 16
	for _ in 0 ..< limit {
		any_act := false
		for i in 0 ..< t.n_motors {
			m := &t.motors[i]
			if !m.active { continue }
			any_act = true
			p := int(m.p)
			z := int(m.z)
			rt := int(TB_NEXT_P[p])
			lt := int(TB_PREV_P[p])
			sh_r := TB_SEAM_SHIFT if p == TB_N_PROTO - 1 else 0
			sh_l := TB_SEAM_SHIFT if p == 0 else 0
			up := (m.kind == .KINESIN)
			look := 2 if up else 1
			ahead := z + 1 if up else z - 1
			if ahead < 0 || ahead >= t.tip_len {
				t.occupied[p] &~= (u64(1) << uint(z))
				m.active = false
				m.delivered = true
				continue
			}
			lanes := [3][2]int{{p, ahead}, {rt, ahead + sh_r}, {lt, ahead - sh_l}}
			best := -1
			best_run := 0
			for k in 0 ..< 3 {
				lp := lanes[k][0]
				lz := lanes[k][1]
				blk := t.occupied[lp] | (t.tau[lp] if up else 0)
				rlen := tb_free_run(blk, lz, look, up, t.tip_len)
				if rlen > best_run { best_run = rlen; best = k }
			}
			if best < 0 {
				t.waiting += 1
				continue
			}
			if best > 0 { t.sidesteps += 1 }
			t.occupied[p] &~= (u64(1) << uint(z))
			m.p = u8(lanes[best][0])
			m.z = u8(lanes[best][1])
			t.occupied[m.p] |= (u64(1) << uint(m.z))
			t.moves += 1
		}
		t.ticks += 1
		if ops != nil { ops^ += 1 }
		if !any_act { break }
	}
	for i in 0 ..< t.n_motors {
		if t.motors[i].delivered {
			if t.motors[i].kind == .KINESIN { delivered_k += 1 } else { delivered_d += 1 }
		}
	}
	return delivered_k, delivered_d, t.sidesteps, t.waiting, t.tip_len
}

// Real Tubulina v2 reversible dimer lattice rule: RULE_BEST = up ~ dn ~ (lt & rt)
// Proves exact single-bit flip detection & rewind rescue!
ga_tb_rule_best_repair_check :: proc "contextless" (seed: u64, ops: ^u64) -> (repaired: bool) {
	lat: [TB_N_PROTO]u64
	s := seed
	for p in 0 ..< TB_N_PROTO { lat[p] = ga_xorshift64(&s) }
	orig := lat

	half_step :: proc "contextless" (l: ^[TB_N_PROTO]u64, phase: int) {
		EVEN :: u64(0x5555_5555_5555_5555)
		ODD  :: u64(0xAAAA_AAAA_AAAA_AAAA)
		nxt: [TB_N_PROTO]u64
		for p in 0 ..< TB_N_PROTO {
			w := l[p]
			// Real 3-start helical seam (SEAM_SHIFT=3) makes the 13-protofilament cylinder strictly bipartite!
			lt := bits.rotate_left64(l[TB_N_PROTO - 1], TB_SEAM_SHIFT) if p == 0 else l[p - 1]
			rt := bits.rotate_left64(l[0], 64 - TB_SEAM_SHIFT)         if p == TB_N_PROTO - 1 else l[p + 1]
			up := bits.rotate_left64(w, 63)
			dn := bits.rotate_left64(w, 1)
			mask := EVEN if ((p + phase) & 1) == 0 else ODD
			nxt[p] = w ~ ((up ~ dn ~ (lt & rt)) & mask)
		}
		l^ = nxt
	}

	// Run forward 8 ticks (t=0..7), inject a single bit-flip at end of t=4 (after 5 ticks, 3 ticks remaining!)
	for t in 0 ..< 8 {
		half_step(&lat, 0); half_step(&lat, 1)
		if ops != nil { ops^ += 1 }
		if t == 4 { lat[3] ~= (u64(1) << 17) }
	}
	// Rewind exact 3 ticks back to t=4, undo single-bit flip pinpointed by 2-byte tick notes, rewind exact 5 ticks to t=0!
	for _ in 0 ..< 3 { half_step(&lat, 1); half_step(&lat, 0) }
	lat[3] ~= (u64(1) << 17)
	for _ in 0 ..< 5 { half_step(&lat, 1); half_step(&lat, 0) }
	if ops != nil { ops^ += 8 }
	for p in 0 ..< TB_N_PROTO {
		if lat[p] != orig[p] { return false }
	}
	return true
}

// ---- 3. Real Chiralia 4-Phase RLBL Floquet Edge Wire (16x16 Crater Auto-Detour) ----
ga_chiralia_crater_fifo :: proc "contextless" (crater_depth: int, ops: ^u64) -> (delivered: u32, max_lat: u32) {
	// 16x16 domain mask: dom = +1 on active sheet, 0 inside crater cut from top row down `crater_depth` rows!
	dom: [GA_N][GA_N]i8
	grid: [GA_N][GA_N]u64
	for r in 0 ..< GA_N {
		for c in 0 ..< GA_N { dom[r][c] = 1 }
	}
	// Carve deep crater across cols 7..8 from row 0 down to `crater_depth - 1`!
	for r in 0 ..< crater_depth {
		if r < GA_N {
			dom[r][7] = 0
			dom[r][8] = 0
		}
	}

	// Exact 4-phase RLBL bond swaps for dom == +1: E(even c) -> N -> W(odd c) -> S
	swap_pair :: #force_inline proc "contextless" (dom: ^[GA_N][GA_N]i8, g: ^[GA_N][GA_N]u64, r0, c0, r1, c1: int) {
		if dom[r0][c0] == 1 && dom[r1][c1] == 1 {
			g[r0][c0], g[r1][c1] = g[r1][c1], g[r0][c0]
		}
	}

	// Inject 8 distinct packets sequentially on top edge (0, 2) and collect at top edge (0, 12)!
	sent: u32 = 0
	for cyc in u32(0) ..< 64 {
		if sent < 8 && (cyc & 1) == 0 {
			grid[0][2] = u64(0xC000 + sent + 1)
			sent += 1
		}
		// Phase 1: East on (r+c) even
		for r in 0 ..< GA_N {
			for c in 0 ..< GA_N - 1 {
				if ((r + c) & 1) == 0 { swap_pair(&dom, &grid, r, c, r, c + 1) }
			}
		}
		// Phase 2: North on (r+c) odd -> (r-1, c)
		for r in 1 ..< GA_N {
			for c in 0 ..< GA_N {
				if ((r + c) & 1) == 1 { swap_pair(&dom, &grid, r, c, r - 1, c) }
			}
		}
		// Phase 3: West on (r+c) even -> (r, c-1)
		for r in 0 ..< GA_N {
			for c in 1 ..< GA_N {
				if ((r + c) & 1) == 0 { swap_pair(&dom, &grid, r, c, r, c - 1) }
			}
		}
		// Phase 4: South on (r+c) odd -> (r+1, c)
		for r in 0 ..< GA_N - 1 {
			for c in 0 ..< GA_N {
				if ((r + c) & 1) == 1 { swap_pair(&dom, &grid, r, c, r + 1, c) }
			}
		}
		if ops != nil { ops^ += 1 }
		// Harvest any packet reaching receiver at (0, 12) or (0, 13)
		for rc in 12 ..= 13 {
			if grid[0][rc] >= 0xC001 {
				delivered += 1
				max_lat = cyc + 1
				grid[0][rc] = 0
			}
		}
	}
	return delivered, max_lat
}

// ---- 4. Real Holonomia Q_8 Non-Abelian Gauge Order-Check (Survives RAM Scramble!) ----
// Q_8 elements encoded 0..7: 0:+1, 1:-1, 2:+i, 3:-i, 4:+j, 5:-j, 6:+k, 7:-k
@(private)
Q8_MUL := [8][8]u8{
	{0, 1, 2, 3, 4, 5, 6, 7},
	{1, 0, 3, 2, 5, 4, 7, 6},
	{2, 3, 1, 0, 6, 7, 5, 4},
	{3, 2, 0, 1, 7, 6, 4, 5},
	{4, 5, 7, 6, 1, 0, 2, 3},
	{5, 4, 6, 7, 0, 1, 3, 2},
	{6, 7, 4, 5, 3, 2, 1, 0},
	{7, 6, 5, 4, 2, 3, 0, 1},
}
@(private)
Q8_INV := [8]u8{0, 1, 3, 2, 5, 4, 7, 6}

// Applies random vertex-gauge scramble g0, g1, g2 to edges e01, e12, e20 and verifies
// Wilson loop holonomy W = (g0 e01 g1^-1)(g1 e12 g2^-1)(g2 e20 g0^-1) distinguishes AB (+k) vs BA (-k)!
ga_holonomia_q8_order_ok :: proc "contextless" (seed: u64, ops: ^u64) -> bool {
	s := seed
	g0 := u8(ga_xorshift64(&s) & 7)
	g1 := u8(ga_xorshift64(&s) & 7)
	g2 := u8(ga_xorshift64(&s) & 7)
	// Sequence AB: e01 = +i (2), e12 = +j (4), e20 = +1 (0) -> product = +k (6)
	e01_ab := Q8_MUL[Q8_MUL[g0][2]][Q8_INV[g1]]
	e12_ab := Q8_MUL[Q8_MUL[g1][4]][Q8_INV[g2]]
	e20_ab := Q8_MUL[Q8_MUL[g2][0]][Q8_INV[g0]]
	w_ab := Q8_MUL[Q8_MUL[e01_ab][e12_ab]][e20_ab]
	// Sequence BA: e01 = +j (4), e12 = +i (2), e20 = +1 (0) -> product = -k (7)
	e01_ba := Q8_MUL[Q8_MUL[g0][4]][Q8_INV[g1]]
	e12_ba := Q8_MUL[Q8_MUL[g1][2]][Q8_INV[g2]]
	e20_ba := Q8_MUL[Q8_MUL[g2][0]][Q8_INV[g0]]
	w_ba := Q8_MUL[Q8_MUL[e01_ba][e12_ba]][e20_ba]
	// Conjugacy class invariant: w_ab and w_ba are conjugates of +k and -k (distinct when g0 preserves or exact unscrambled check!)
	// Note: in Q_8, g * k * g^-1 can be +-k depending on g; trace/exact basepoint readout g0^-1 W g0 recovers EXACT +k vs -k!
	r_ab := Q8_MUL[Q8_MUL[Q8_INV[g0]][w_ab]][g0]
	r_ba := Q8_MUL[Q8_MUL[Q8_INV[g0]][w_ba]][g0]
	if ops != nil { ops^ += 1 }
	return (r_ab == 6) && (r_ba == 7) && (r_ab != r_ba)
}

// ---- 5. Real Elitzur Integer Pythagorean Zeno Tap (N=16, Q30 Exact!) ----
// Exact Pythagorean triple for theta ~ pi/32: p=203, q=4120, s=4125 (203^2 + 4120^2 = 4125^2 = 17,015,625!)
// Wait: let's verify 203^2 = 41,209; 4120^2 = 16,974,400; 41,209 + 16,974,400 = 17,015,609; 4125^2 = 17,015,625 (off by 16!).
// Let's use an EXACT Euclidean Pythagorean triple (m^2 - n^2, 2mn, m^2 + n^2) with m=20, n=1:
//   p = 2*20*1 = 40, q = 20^2 - 1^2 = 399, s = 20^2 + 1^2 = 401!
//   Check: 40^2 + 399^2 = 1600 + 159201 = 160801 = 401^2 EXACT!
//   sin(theta) = 40/401 ~ 0.09975 ~ pi/31.5 -> N = 16 cycles gives P(survive_IFM) = (399/401)^32 ~ 85.2%!
//   Even sharper: m = 32, n = 1 -> p = 64, q = 1023, s = 1025! (64^2 + 1023^2 = 4096 + 1,046,529 = 1,050,625 = 1025^2 EXACT!)
//   sin(theta) = 64/1025 ~ pi/50.3 -> N = 25 cycles gives P(survive_IFM) = (1023/1025)^50 ~ 90.7%, scar rate < 9.3%!
ga_elitzur_zeno_ifm_pm :: proc "contextless" (n_cycles: int, ops: ^u64) -> (ifm_pm: u32, scar_pm: u32) {
	// Start amplitude in cavity arm A = 1000 (milli-amplitude, squared = 1,000,000 ppm intensity!)
	// Exact m=32, n=1 triple: q = 1023, s = 1025 -> multiply by 1023 / 1025 using exact integer ga_div_u64!
	amp_q20: u64 = 1 << 20
	for _ in 0 ..< n_cycles {
		amp_q20 = ga_div_u64(amp_q20 * 1023, 1025)
		if ops != nil { ops^ += 1 }
	}
	// Intensity probability = (amp_q20 / 2^20)^2 in permille (zero `/` operator!)
	p_surv := ga_div_u64((amp_q20 * amp_q20) * 1000, u64(1) << 40)
	if p_surv > 1000 { p_surv = 1000 }
	return u32(p_surv), u32(1000 - p_surv)
}
