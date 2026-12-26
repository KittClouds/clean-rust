package pantheon_r5

// ============================================================================
// Streaming Event-Gated NTT Wake + Symphonia [4..64] + TEMPOLOGOS CRT Compiler
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

import ntt "../../../../ntt/src"
import sym "../../../../symphonia/src"

R5_CONF_INIT :: i32(6)
R5_CONF_MAX  :: i32(10)
R5_CONF_GAIN :: i32(2)
R5_CONF_LOSS :: i32(4)

R5_Ring_Entry :: struct {
	pulse:     u8,
	short_exp: u8,
}

R5_Stream_State :: struct {
	isomer:        R5_Isomer,
	ent:           sym.Entrainment,
	ent_rule:      sym.Ent_Rule,
	ring:          [R5_W]R5_Ring_Entry,
	ring_pos:      int,
	filled:        int,
	tick:          u64,
	last_reset:    u64,
	last_wake:     u64,
	long_locked:   bool,
	long_once:     bool,
	long_period:   u16,
	long_offset:   u16, // absolute offset mod long_period
	long_down:     u16, // ticks until next forecast pulse
	long_conf:     i32,
	ntt_calls:     u32,
	shift_events:  u16,
	alias_rejects: u16,
	crt_compiled:  bool,
	crt_incompat:  bool,
	crt_period:    u64,
	crt_offset:    u64,
	crt_prog:      sym.Tl_Prog,
	res_buf:       [R5_W]i64,
	scr:           R5_Discover_Scratch,
}

r5_default_ent_rule :: proc "contextless" () -> sym.Ent_Rule {
	return sym.Ent_Rule{
		lo        = sym.ENT_LO,
		hi        = sym.ENT_HI,
		up        = 3,
		down      = 1,
		bar       = 18,
		bar_dense = 6,
		keep      = 6,
		gain      = 2,
		loss      = 3,
		drift     = 0,
		cap       = 12,
		grid      = true,
		prior     = true,
	}
}

r5_stream_init :: proc "contextless" (st: ^R5_Stream_State, isomer: R5_Isomer) {
	st^ = {}
	st.isomer = isomer
	st.ent_rule = r5_default_ent_rule()
	_ = sym.entrain_init(&st.ent, st.ent_rule)
}

// Compile exact TEMPOLOGOS short x long coincidence via symphonia.atom_and + tl_compile.
r5_compile_crt :: proc "contextless" (
	short_p, short_r, long_p, long_r: u64,
) -> (prog: sym.Tl_Prog, period, offset: u64, status: R5_Status) {
	as, s1 := sym.atom_make(short_p, short_r)
	al, s2 := sym.atom_make(long_p, long_r)
	if s1 != .OK || s2 != .OK { return {}, 0, 0, .REFUSED_CONTRACT }
	aj, sj := sym.atom_and(as, al)
	if sj == .REFUSED_INCOMPATIBLE { return {}, 0, 0, .REFUSED_INCOMPATIBLE }
	if sj != .OK { return {}, 0, 0, .REFUSED_CONTRACT }
	expr: sym.Tl_Expr
	i0, _ := sym.tl_add(&expr, .ATOM, x = as.period, y = as.offset)
	i1, _ := sym.tl_add(&expr, .ATOM, x = al.period, y = al.offset)
	ir, _ := sym.tl_add(&expr, .LOCK, a = i0, b = i1)
	_, cs := sym.tl_compile(&expr, ir, &prog)
	if cs != .OK { return {}, 0, 0, .REFUSED_INCOMPATIBLE if cs == .REFUSED_INCOMPATIBLE else .REFUSED_CONTRACT }
	return prog, aj.period, aj.offset, .OK_LOCKED
}

// Return strongest active short predictor (period, current absolute offset mod period) if any.
r5_best_short_pred :: proc "contextless" (st: ^R5_Stream_State) -> (ok: bool, p, off: u16) {
	best_conf: u8 = 0
	for pr in st.ent.pred {
		if pr.conf > best_conf && pr.period >= sym.ENT_LO {
			best_conf = pr.conf
			p = u16(pr.period)
			// Next pulse fires at st.tick + pr.down -> compute phase mod p
			_, rem := sym.soft_divmod(st.tick + u64(pr.down), u64(p))
			off = u16(rem)
			ok = true
		}
	}
	return ok, p, off
}

r5_stream_try_discover :: proc "contextless" (st: ^R5_Stream_State, ctx: ^ntt.Ctx) -> bool {
	// Linearize oldest -> newest unexplained residual bits into st.res_buf
	start := st.ring_pos
	for i in 0 ..< R5_W {
		idx := start + i
		if idx >= R5_W { idx -= R5_W }
		e := st.ring[idx]
		st.res_buf[i] = 1 if (e.pulse != 0 && e.short_exp == 0) else 0
	}
	res := r5_ntt_discover_2048(ctx, &st.scr, st.res_buf[:])
	st.ntt_calls += 1
	st.last_wake = st.tick
	if res.alias_rejected { st.alias_rejects += 1 }
	if !res.found { return false }

	p := res.period
	// Compute countdown from current tick st.tick (which corresponds to window index R5_W)
	// First pulse after window start is res.offset; next index >= R5_W gives down = next - R5_W.
	_, rem_w := sym.soft_divmod(u64(R5_W), u64(p))
	r_w := int(rem_w)
	r_o := int(res.offset)
	down := r_o - r_w
	if down < 0 { down += int(p) }
	st.long_locked = true
	st.long_once = true
	st.long_period = p
	st.long_down = u16(down)
	_, abs_rem := sym.soft_divmod(st.tick + u64(down), u64(p))
	st.long_offset = u16(abs_rem)
	st.long_conf = R5_CONF_INIT

	// Compile TEMPOLOGOS short x long CRT coincidence when both are locked
	if sok, sp, sr := r5_best_short_pred(st); sok {
		prog, cp, co, cs := r5_compile_crt(u64(sp), u64(sr), u64(p), u64(st.long_offset))
		if cs == .OK_LOCKED {
			st.crt_prog = prog
			st.crt_period = cp
			st.crt_offset = co
			st.crt_compiled = true
			st.crt_incompat = false
		} else if cs == .REFUSED_INCOMPATIBLE {
			st.crt_compiled = false
			st.crt_incompat = true
		}
	}
	return true
}

// Causal single-tick step: commit forecast BEFORE observing `pulse`.
r5_stream_step :: proc "contextless" (
	st: ^R5_Stream_State,
	ctx: ^ntt.Ctx,
	pulse: bool,
) -> (pred_long: bool, pred_short: bool) {
	// 1. Causal forecast BEFORE seeing pulse
	s_mask := sym.entrain_predict(&st.ent)
	pred_short = (s_mask != 0)
	if st.isomer != .SYMPHONIA_64_ONLY && st.long_locked && st.long_down == 0 {
		pred_long = true
	}

	// 2. Observe pulse in Symphonia
	sym.entrain_observe(&st.ent, st.ent_rule, pulse)
	short_exp: u8 = 1 if (pulse && pred_short) else 0

	// 3. Push into 2048-tick ring buffer
	st.ring[st.ring_pos] = {pulse = 1 if pulse else 0, short_exp = short_exp}
	st.ring_pos += 1
	if st.ring_pos == R5_W { st.ring_pos = 0 }
	if st.filled < R5_W { st.filled += 1 }

	// 4. Advance long predictor & confidence monitor
	if st.isomer != .SYMPHONIA_64_ONLY && st.long_locked {
		if pred_long {
			if pulse && !pred_short {
				st.long_conf += R5_CONF_GAIN
				if st.long_conf > R5_CONF_MAX { st.long_conf = R5_CONF_MAX }
			} else if !pulse {
				st.long_conf -= R5_CONF_LOSS
				if st.long_conf <= 0 && st.isomer == .ISO_D_EVENT_GATED {
					st.long_locked = false
					st.long_conf = 0
					st.last_reset = st.tick + 1
					st.shift_events += 1
				}
			}
			st.long_down = st.long_period
		}
		if st.long_locked && st.long_down > 0 {
			st.long_down -= 1
		}
	}

	st.tick += 1

	// 5. Isomer wake policy
	if st.filled >= R5_W {
		switch st.isomer {
		case .SYMPHONIA_64_ONLY:
			// Structurally blind to p > 64

		case .ISO_A_NTT_POLL:
			if (st.tick & 127) == 0 {
				_ = r5_stream_try_discover(st, ctx)
			}

		case .ISO_B_NTT_ONCE:
			if !st.long_once {
				_ = r5_stream_try_discover(st, ctx)
			}

		case .ISO_D_EVENT_GATED:
			if !st.long_locked {
				since_reset := st.tick - st.last_reset
				since_wake := st.tick - st.last_wake
				if since_reset >= 1536 && (st.last_wake == 0 || since_wake >= 256) {
					_ = r5_stream_try_discover(st, ctx)
				}
			}
		}
	}
	return pred_long, pred_short
}
