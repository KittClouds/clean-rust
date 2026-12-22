package bionic_chronos_v2

import cr "../src"

// ============================================================================
// BIONIC-CHRONOS-V2 · Beyond-Scope Creative Expansion (Zero-Float, Zero-Do!)
//   I.   2D Jeffress Optical Flow Plane (recovers signed 2D lag (vx_q8, vy_q8))
//   II.  Integer Event-Driven LIF + 3-Factor R-STDP Directional Reflex Layer
//   III. Multi-Target Looming Separation (radial loomer vs lateral distractor)
// ============================================================================

// ── Organ I: 2D Jeffress Optical Flow Plane (8x8 retina, 33x33? compact 17x17!) ──

J2D_MAX_LAG :: 4
J2D_BINS    :: J2D_MAX_LAG * 2 + 1 // 9 integer lag bins [-4..+4] ticks per axis
J2D_CENTER  :: 4

Jeffress_2D :: struct {
	ts:          [cr.RETINA_H][cr.RETINA_W]u32,
	pol:         [cr.RETINA_H][cr.RETINA_W]i8,
	has:         [cr.RETINA_H][cr.RETINA_W]u8,
	bins_x:      [J2D_BINS]u16, // signed lag dt along x (neighbor x-1 vs x+1)
	bins_y:      [J2D_BINS]u16, // signed lag dt along y (neighbor y-1 vs y+1)
	votes_x:     u32,
	votes_y:     u32,
}

j2d_reset :: proc "contextless" (j: ^Jeffress_2D) {
	j^ = {}
}

j2d_ingest :: proc "contextless" (j: ^Jeffress_2D, ev: ^cr.Chronos_Event_16) {
	if ev.polarity == 0 { return }
	x := int(ev.channel_x)
	y := int(ev.channel_y)
	if x < 0 || x >= cr.RETINA_W || y < 0 || y >= cr.RETINA_H { return }
	t := ev.timestamp
	p := ev.polarity

	// Check x-neighbors (dx = +/-1)
	for dir in 0 ..< 2 {
		nx := (x - 1) if dir == 0 else (x + 1)
		if nx >= 0 && nx < cr.RETINA_W && j.has[y][nx] != 0 && j.pol[y][nx] == p {
			dt := i64(t) - i64(j.ts[y][nx])
			if dt >= 0 && dt <= J2D_MAX_LAG {
				signed := dt if dir == 0 else -dt
				bx := J2D_CENTER + int(signed)
				if bx >= 0 && bx < J2D_BINS {
					j.bins_x[bx] += 1
					j.votes_x += 1
				}
			}
		}
	}
	// Check y-neighbors (dy = +/-1)
	for dir in 0 ..< 2 {
		ny := (y - 1) if dir == 0 else (y + 1)
		if ny >= 0 && ny < cr.RETINA_H && j.has[ny][x] != 0 && j.pol[ny][x] == p {
			dt := i64(t) - i64(j.ts[ny][x])
			if dt >= 0 && dt <= J2D_MAX_LAG {
				signed := dt if dir == 0 else -dt
				by := J2D_CENTER + int(signed)
				if by >= 0 && by < J2D_BINS {
					j.bins_y[by] += 1
					j.votes_y += 1
				}
			}
		}
	}
	j.ts[y][x] = t
	j.pol[y][x] = p
	j.has[y][x] = 1
}

j2d_centroid_axis :: proc "contextless" (bins: ^[J2D_BINS]u16, total: u32) -> (lag_q8: i32, ok: bool) {
	if total < 2 { return 0, false }
	best_b := J2D_CENTER
	best_s := -1
	for b in 0 ..< J2D_BINS {
		s := int(bins[b])
		if b > 0 { s += int(bins[b - 1]) }
		if b + 1 < J2D_BINS { s += int(bins[b + 1]) }
		if s > best_s {
			best_s = s
			best_b = b
		}
	}
	num: i64 = 0
	den: i64 = 0
	lo := max(0, best_b - 1)
	hi := min(J2D_BINS - 1, best_b + 1)
	for b := lo; b <= hi; b += 1 {
		w := i64(bins[b])
		num += i64(b - J2D_CENTER) * 256 * w
		den += w
	}
	return i32(num / max(den, 1)), true
}

j2d_readout :: proc "contextless" (j: ^Jeffress_2D) -> (tau_x_q8: i32, tau_y_q8: i32, ok_x: bool, ok_y: bool) {
	tau_x_q8, ok_x = j2d_centroid_axis(&j.bins_x, j.votes_x)
	tau_y_q8, ok_y = j2d_centroid_axis(&j.bins_y, j.votes_y)
	return
}

// ── Organ II: Pure-Integer LIF + 3-Factor R-STDP Directional Reflex ──────────
// Pure bit-shift membrane leak (v -= v >> 3), integer eligibility trace (e -= e >> 2),
// and delayed reward modulation r in {-1, 0, +1}. Zero floats, zero gradients!

RSTDP_Reflex :: struct {
	w:     [2][2]i16, // [output_neuron 0=LEFT, 1=RIGHT][input_dir 0=LEFT_SPIKE, 1=RIGHT_SPIKE]
	v:     [2]i32,    // membrane potentials
	elig:  [2][2]i16, // eligibility traces
	fired: [2]u8,
}

rstdp_init :: proc "contextless" (r: ^RSTDP_Reflex) {
	r^ = {}
	// Neutral symmetric initial weights
	r.w[0][0] = 40; r.w[0][1] = 40
	r.w[1][0] = 40; r.w[1][1] = 40
}

rstdp_step :: proc "contextless" (r: ^RSTDP_Reflex, in_dir: u8, reward: i16) -> u8 {
	// Membrane leak + synaptic integration from single spike input in_dir (0=LEFT, 1=RIGHT)
	for o in 0 ..< 2 {
		r.v[o] -= r.v[o] >> 3
		r.v[o] += i32(r.w[o][in_dir & 1])
		if r.v[o] < 0 { r.v[o] = 0 }
		r.fired[o] = 0
	}
	// Winner-take-all fire (deterministic tie break: prefer neuron 0)
	winner: u8 = 0 if r.v[0] >= r.v[1] else 1
	r.fired[winner] = 1
	r.v[winner] = 0

	// Decay eligibility and credit active (winner, in_dir) synapse!
	for o in 0 ..< 2 {
		for i in 0 ..< 2 {
			r.elig[o][i] -= r.elig[o][i] >> 2
		}
	}
	r.elig[winner][in_dir & 1] = min(r.elig[winner][in_dir & 1] + 8, 64)

	// 3-factor reward modulation: dw = reward * elig / 8
	if reward != 0 {
		for o in 0 ..< 2 {
			for i in 0 ..< 2 {
				dw := (reward * r.elig[o][i]) / 8
				if dw == 0 && reward > 0 && r.elig[o][i] > 0 { dw = 1 }
				if dw == 0 && reward < 0 && r.elig[o][i] > 0 { dw = -1 }
				nw := i32(r.w[o][i]) + i32(dw)
				r.w[o][i] = i16(clamp(nw, 4, 127))
			}
		}
	}
	return winner
}

// ── Organ III: Multi-Target Looming Separation ───────────────────────────────

Multi_Target_Report :: struct {
	locked_mask: u8,     // bit i == 1 strictly for approaching radial target i
	ttc:         [4]i32, // -1 for non-looming distractors
	kinds:       [4]u8,
}

separate_looming_targets :: proc "contextless" (b1: []cr.Quad_Box, b2: []cr.Quad_Box) -> Multi_Target_Report {
	rep: Multi_Target_Report
	n := min(min(len(b1), len(b2)), 4)
	for i in 0 ..< 4 { rep.ttc[i] = -1 }
	for i in 0 ..< n {
		m := cr.looming_eval_boxes(b1[i], b2[i])
		rep.kinds[i] = m.motion_kind
		rep.ttc[i] = m.ttc_ticks
		if m.motion_kind == cr.MOTION_LOOMING && m.belnap == cr.BELNAP_TRUE {
			rep.locked_mask |= u8(1) << uint(i)
		}
	}
	return rep
}
