package stem_cell_a003

// ============================================================================
// STEM-CELL-A003 · Cloned GMN 2D Pool with Selective Membrane Physics
//
// Cloned directly from frozen Orraea-Odin/gmn-a001/src/ (gmn_types.odin &
// gmn_pool.odin) WITHOUT modifying gmn-a001 in any way!
//
// Extensions over frozen gmn-a001 (all explicitly billed in SC3-G7):
//   - Per-edge membrane flag (`mem_h`, `mem_v`: 1 bit/edge)
//   - Per-edge opposing developmental stress accumulator (`stress_h`, `stress_v`)
//   - Four membrane operating modes:
//       A0_OPEN        : no membranes (open continuous GMN pool)
//       A1_PREDEF_WALL : predefined hard K=2 walls along opposing-pole interfaces (control)
//       A2_ACQ_WALL    : conflict-acquired impermeable K=2 walls
//       A3_ACQ_SELECT  : conflict-acquired selective membrane (K=2 sub-threshold +
//                        plastic insulation; voltage-gated pore K=64 when |u[a]-u[b]| >= 80!)
//
// Exact integer energy conservation preserved on EVERY tick (gmn_clone_lerr == 0)
// even across voltage-gated selective pores!
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

GMN_CLONE_MAX_CELLS :: 256 // covers 8x2, 8x4, 8x8, 8x16, 16x16
GMN_CLONE_K_MIN     :: u32(2)
GMN_CLONE_K_MAX     :: u32(112)
GMN_CLONE_K_INIT    :: u32(48)
GMN_CLONE_K_PORE    :: u32(64)
GMN_CLONE_THETA_PORE :: u32(80)

Mem_Mode :: enum u8 {
	A0_OPEN        = 0,
	A1_PREDEF_WALL = 1,
	A2_ACQ_WALL    = 2,
	A3_ACQ_SELECT  = 3,
}

Clone_Chem :: enum u8 {
	FROZEN = 0,
	PHYSIS = 1,
	TERO   = 2,
	HYBRID = 3,
}

Clone_Ledger :: struct {
	e_tx_in:      u64,
	e_rx:         u64,
	e_damp_lin:   u64,
	e_damp_floor: u64,
	e_resid:      u64,
	e_flushed:    u64,
	d_meas_write: u64,
	neg_clamps:   u32,
	ops:          u64,
}

gmn_clone_lerr :: #force_inline proc "contextless" (l: ^Clone_Ledger) -> i64 {
	lhs := i64(l.e_tx_in)
	rhs := i64(l.e_rx + l.e_damp_lin + l.e_damp_floor + l.e_resid + l.e_flushed)
	return lhs - rhs
}

@(private)
ciabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

Gmn_Clone_Pool :: struct {
	nx:          u8, // W (e.g. 8)
	ny:          u8, // H (e.g. 2, 4, 8, 16)
	s_u:         u32,
	k_min:       u32,
	k_max:       u32,
	theta_write: u32,
	theta_q:     u32,
	k_hybrid:    u32,
	relax_mask:  u32,
	chem:        Clone_Chem,
	mem_mode:    Mem_Mode,

	// Core cloned GMN state arrays
	u:           [GMN_CLONE_MAX_CELLS]u32,
	kh:          [GMN_CLONE_MAX_CELLS]u32, // H * (W - 1) horizontal edges
	kv:          [GMN_CLONE_MAX_CELLS]u32, // (H - 1) * W vertical edges

	// Explicitly billed membranogenesis state (0 at birth; zero hidden state!)
	mem_h:       [GMN_CLONE_MAX_CELLS]bool,
	mem_v:       [GMN_CLONE_MAX_CELLS]bool,
	stress_h:    [GMN_CLONE_MAX_CELLS]u8,
	stress_v:    [GMN_CLONE_MAX_CELLS]u8,

	// Single-sample physical flux activity trace (volatile, zeroed each sample!)
	act_h:       [GMN_CLONE_MAX_CELLS]u32,
	act_v:       [GMN_CLONE_MAX_CELLS]u32,

	t_clock:     u32,
	wave_leaks:  u64,
	ledger:      Clone_Ledger,
}

gmn_clone_init :: proc "contextless" (p: ^Gmn_Clone_Pool, w, h: u8, mode: Mem_Mode, chem: Clone_Chem = .FROZEN) {
	p^ = {}
	p.nx = w
	p.ny = h
	p.s_u = 7
	p.k_min = GMN_CLONE_K_MIN
	p.k_max = GMN_CLONE_K_MAX
	p.theta_write = 64
	p.theta_q = 2
	p.k_hybrid = 24
	p.relax_mask = 7
	p.chem = chem
	p.mem_mode = mode
	for i := 0; i < GMN_CLONE_MAX_CELLS; i += 1 {
		p.kh[i] = GMN_CLONE_K_INIT
		p.kv[i] = GMN_CLONE_K_INIT
	}
}

gmn_clone_wave_sum :: proc "contextless" (p: ^Gmn_Clone_Pool) -> u64 {
	n := int(p.nx) * int(p.ny)
	s: u64 = 0
	for i := 0; i < n; i += 1 { s += u64(p.u[i]) }
	return s
}

gmn_clone_flush_wave :: proc "contextless" (p: ^Gmn_Clone_Pool) {
	n := int(p.nx) * int(p.ny)
	for i := 0; i < n; i += 1 {
		p.ledger.e_flushed += u64(p.u[i])
		p.u[i] = 0
	}
	p.ledger.e_resid = 0
}

gmn_clone_clear_act :: proc "contextless" (p: ^Gmn_Clone_Pool) {
	nh := int(p.ny) * (int(p.nx) - 1)
	nv := (int(p.ny) - 1) * int(p.nx)
	for i := 0; i < nh; i += 1 { p.act_h[i] = 0 }
	for i := 0; i < nv; i += 1 { p.act_v[i] = 0 }
}

gmn_clone_inject :: #force_inline proc "contextless" (p: ^Gmn_Clone_Pool, idx: int, amt: u32) {
	p.u[idx] += amt
	p.ledger.e_tx_in += u64(amt)
}

// Effective permeability across an edge respecting its acquired membrane state (100% conservative!)
@(private)
eff_edge_k :: #force_inline proc "contextless" (k_val: u32, is_mem: bool, mode: Mem_Mode, ad: u32) -> u32 {
	if !is_mem { return k_val }
	switch mode {
	case .A0_OPEN:        return k_val
	case .A1_PREDEF_WALL: return GMN_CLONE_K_MIN
	case .A2_ACQ_WALL:    return GMN_CLONE_K_MIN
	case .A3_ACQ_SELECT:  return GMN_CLONE_K_PORE if ad >= GMN_CLONE_THETA_PORE else GMN_CLONE_K_MIN
	}
	return k_val
}

// Exact cloned GMN 2D step (s_k = 9 -> 4*112/512 = 0.875 <= 1, neg_clamps == 0, lerr == 0!)
gmn_clone_step_2d :: proc "contextless" (p: ^Gmn_Clone_Pool) {
	W := int(p.nx); H := int(p.ny); n := H * W
	du: [GMN_CLONE_MAX_CELLS]i32
	t := p.t_clock

	// Horizontal edges
	for r := 0; r < H; r += 1 {
		row := r * W; hrow := r * (W - 1)
		for c := 0; c < W - 1; c += 1 {
			i0 := row + c; i1 := i0 + 1; idx := hrow + c
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := ciabs32(diff)
			ke := eff_edge_k(p.kh[idx], p.mem_h[idx], p.mem_mode, ad)
			fm := (ke * ad) >> 9
			p.act_h[idx] += fm
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if p.chem != .FROZEN && !p.mem_h[idx] {
				kv := p.kh[idx]
				trig := false
				switch p.chem {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= p.theta_write)
				case .TERO:   trig = (fm >= p.theta_q)
				case .HYBRID: trig = (ad >= p.theta_write) if kv < p.k_hybrid else (fm >= p.theta_q)
				}
				if trig {
					old := kv; kv += 2; if kv > p.k_max { kv = p.k_max }
					p.ledger.d_meas_write += u64(kv - old)
				} else if (t & p.relax_mask) == 0 && kv > p.k_min {
					kv -= 1
				}
				p.kh[idx] = kv
			}
		}
	}

	// Vertical edges
	for r := 0; r < H - 1; r += 1 {
		row := r * W
		for c := 0; c < W; c += 1 {
			i0 := row + c; i1 := i0 + W; idx := row + c
			diff := i32(p.u[i0]) - i32(p.u[i1]); ad := ciabs32(diff)
			ke := eff_edge_k(p.kv[idx], p.mem_v[idx], p.mem_mode, ad)
			fm := (ke * ad) >> 9
			p.act_v[idx] += fm
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
			if p.chem != .FROZEN && !p.mem_v[idx] {
				kv := p.kv[idx]
				trig := false
				switch p.chem {
				case .FROZEN: trig = false
				case .PHYSIS: trig = (ad >= p.theta_write)
				case .TERO:   trig = (fm >= p.theta_q)
				case .HYBRID: trig = (ad >= p.theta_write) if kv < p.k_hybrid else (fm >= p.theta_q)
				}
				if trig {
					old := kv; kv += 2; if kv > p.k_max { kv = p.k_max }
					p.ledger.d_meas_write += u64(kv - old)
				} else if (t & p.relax_mask) == 0 && kv > p.k_min {
					kv -= 1
				}
				p.kv[idx] = kv
			}
		}
	}

	// Exact conserved node update + damping
	resid: u64 = 0
	for i := 0; i < n; i += 1 {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		dm_lin := uv >> p.s_u
		dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
		p.ledger.e_damp_lin += u64(dm_lin)
		p.ledger.e_damp_floor += u64(dm_flr)
		dm := dm_lin + dm_flr
		nv := uv - dm if uv > dm else 0
		p.u[i] = nv
		resid += u64(nv)
	}
	p.ledger.e_resid = resid
	p.ledger.ops += u64(H * (W - 1) + (H - 1) * W + n)
	p.t_clock += 1
}

gmn_clone_count_mem :: proc "contextless" (p: ^Gmn_Clone_Pool) -> (cnt: u32) {
	nh := int(p.ny) * (int(p.nx) - 1)
	nv := (int(p.ny) - 1) * int(p.nx)
	for i := 0; i < nh; i += 1 { if p.mem_h[i] { cnt += 1 } }
	for i := 0; i < nv; i += 1 { if p.mem_v[i] { cnt += 1 } }
	return cnt
}
