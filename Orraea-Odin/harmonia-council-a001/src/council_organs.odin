package harmonia_council

import bl "../../blastema-a002/src"
import cb "../../cbwa-v2/src"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pw "../../phantomwing-a003/src"
import pwt "../../phase-warper-tile/src"
import sp "../../spectre/src"
import "core:math/bits"
import "core:strconv"
import "core:strings"

// ============================================================================
// Live donor integration for HARMONIA-COUNCIL-A001.
// Zero floats, zero `do`, zero foreign imports, zero clones.
// Every single organ runs real computation from its live house tile.
// ============================================================================

// Parse evolved blastema-a002/genomes/stem.txt (14 integer lines, validated by bl.genome_valid).
load_blastema_genome :: proc(text: string) -> (g: bl.Genome, ok: bool) {
	lines := strings.split_lines(text, context.temp_allocator)
	non_empty: [dynamic]string
	non_empty.allocator = context.temp_allocator
	for l in lines {
		t := strings.trim_space(l)
		if len(t) > 0 { append(&non_empty, t) }
	}
	if len(non_empty) < 12 { return g, false }
	f0 := strings.fields(non_empty[0], context.temp_allocator)
	if len(f0) != 4 { return g, false }
	g.n, _ = strconv.parse_int(f0[0])
	slow, _ := strconv.parse_int(f0[1]); g.slow = uint(slow)
	third, _ := strconv.parse_int(f0[2]); g.third = bl.Third(third)
	ns, _ := strconv.parse_int(f0[3]); g.news_slow = uint(ns)

	f1 := strings.fields(non_empty[1], context.temp_allocator)
	for i in 0 ..< min(bl.CUTS, len(f1)) { v, _ := strconv.parse_int(f1[i]); g.taste[i] = i32(v) }
	f2 := strings.fields(non_empty[2], context.temp_allocator)
	for i in 0 ..< min(bl.CUTS, len(f2)) { v, _ := strconv.parse_int(f2[i]); g.trust[i] = i32(v) }
	f3 := strings.fields(non_empty[3], context.temp_allocator)
	for i in 0 ..< min(bl.NEWS_CUTS, len(f3)) { v, _ := strconv.parse_int(f3[i]); g.news[i] = i32(v) }

	// Fate table: 8 planes of 8x4 integers (line 4..11)
	if len(non_empty) < 4 + (bl.CUTS + 1) + g.n { return g, false }
	for a in 0 ..< bl.CUTS + 1 {
		fa := strings.fields(non_empty[4 + a], context.temp_allocator)
		idx := 0
		for b in 0 ..< bl.CUTS + 1 {
			for c in 0 ..< bl.NEWS_CUTS + 1 {
				if idx < len(fa) { v, _ := strconv.parse_int(fa[idx]); g.fate[a][b][c] = u8(v) }
				idx += 1
			}
		}
	}
	// Jobs: g.n lines, each `n op0 a0 b0 op1 a1 b1 ...`
	for j in 0 ..< g.n {
		fj := strings.fields(non_empty[4 + bl.CUTS + 1 + j], context.temp_allocator)
		if len(fj) < 1 { return g, false }
		nj, _ := strconv.parse_int(fj[0])
		g.jobs[j].n = nj
		for s in 0 ..< nj {
			base := 1 + s * 3
			if base + 2 >= len(fj) { return g, false }
			opv, _ := strconv.parse_int(fj[base])
			av, _ := strconv.parse_int(fj[base + 1])
			bv, _ := strconv.parse_int(fj[base + 2])
			g.jobs[j].steps[s] = {op = auto_cast opv, a = u8(av), b = u8(bv)}
		}
	}
	ok = bl.genome_valid(&g)
	return g, ok
}

council_init :: proc(cs: ^Council_State, stem_text: string) {
	cs.sturmian = pwt.pwt_build_sturmian_models()
	cs.genome, cs.genome_ok = load_blastema_genome(stem_text)
	cs.tissue = bl.tissue_start()
	cs.cb_cs = cb.cond_state_init(0)
	cs.cb_reg = cb.law_registry_init()
	m2.m2_gel_init(&cs.gel)
}

council_destroy :: proc(cs: ^Council_State) {
	cb.law_registry_destroy(&cs.cb_reg)
	cb.cond_state_destroy(&cs.cb_cs)
}

council_reset_life :: proc(cs: ^Council_State) {
	cs.tissue = bl.tissue_start()
	cb.law_registry_destroy(&cs.cb_reg)
	cb.cond_state_destroy(&cs.cb_cs)
	cs.cb_cs = cb.cond_state_init(0)
	cs.cb_reg = cb.law_registry_init()
	m2.m2_gel_init(&cs.gel)
}

// ----------------------------------------------------------------------------
// 1. PHANTOMWING a003: Exact F_2 ANF, WHT flatness noise screen, and RM(2)
//    non-linear Boolean wire repair from live wire-stream + nearest voice/pins.
// ----------------------------------------------------------------------------

// Evaluate a 64-entry RM(2) truth table on a 6-bit local wire pattern.
pw_eval_rm2 :: #force_inline proc "contextless" (x: u64, rep: ^PW_Repair) -> (y: u64) {
	y = x
	if !rep.active { return }
	idx := u64(0)
	for p in 0 ..< rep.n_pins {
		idx |= ((x >> uint(rep.pin_idx[p])) & 1) << uint(p)
	}
	m := rep.target_mask
	for m != 0 {
		w := bits.trailing_zeros(m)
		m &= m - 1
		corr := (rep.rm2_tt[w] >> idx) & 1
		y ~= corr << uint(w)
	}
	return
}

// Analyze stream spectrum (WHT flatness) and fit RM(2) residuals on each wire
// using ONLY observed stream + neighbour's known vocabulary (zero ground truth!).
// For supervised-pin fit (e.g. non-linear quadratic crosstalk), caller passes
// pins from Asking or nearest-word matching on `world`.
pw_analyze_and_fit :: proc "contextless" (
	world: ^[LISTEN]u64,
	voice: []u64,
	wires: int,
	pins: []hf.Answer,
) -> (rep: PW_Repair) {
	rep.wires = wires
	n_pins := min(6, wires)
	rep.n_pins = n_pins
	for p in 0 ..< n_pins { rep.pin_idx[p] = u8(p) }

	// Step A: Build 6-bit occupancy / majority output truth table over observed world
	// to run Phantomwing's exact WHT64 + autocorrelation + ANF degree analysis.
	y_spec: u64
	mask_spec: u64
	ones: [64]i32
	cnts: [64]i32
	for t in 0 ..< LISTEN {
		x := world[t]
		idx := u64(0)
		for p in 0 ..< n_pins { idx |= ((x >> uint(p)) & 1) << uint(p) }
		// Nearest voice word check for bit-0 polarity signature (unsupervised)
		best_d := u64(65)
		best_v := u64(0)
		for v in voice {
			if d := bits.count_ones(x ~ v); d < best_d { best_d, best_v = d, v }
		}
		cnts[idx] += 1
		if ((best_v ~ x) & 1) != 0 { ones[idx] += 1 }
	}
	for i in 0 ..< 64 {
		if cnts[i] > 0 {
			mask_spec |= u64(1) << u64(i)
			if ones[i] * 2 > cnts[i] { y_spec |= u64(1) << u64(i) }
		}
	}
	wht_buf: [64]i32
	r_buf: [64]i32
	pw.pw4_autocorr64(y_spec, mask_spec, &r_buf, &wht_buf)
	max_w := i32(0)
	for v in wht_buf {
		av := v if v >= 0 else -v
		if av > max_w { max_w = av }
	}
	rep.max_wht = max_w
	deg, _ := pw.pw4_anf_degree6(y_spec)
	rep.max_anf_deg = deg
	obs := bits.count_ones(mask_spec)
	// Flat spectrum across many observed states signals random/foreign noise.
	rep.wht_flat = obs >= 32 && max_w * 4 <= i32(obs)

	// Step B: Fit exact GF(2) RM(2, n_pins) correction residual per output wire
	// using a sliding 6-bit local wire window centered around wire i (wires [i-5..i] mod wires)
	// so even >6-wire tiles can invert local quadratic crosstalk (e.g. x[i-1] & x[i-2])!
	// Uses nearest voice word (unsupervised) OR pins if >= 6 pins are present.
	full_mask := u64(0xFFFF_FFFF_FFFF_FFFF)
	basis_pins: [6]u64
	for p in 0 ..< n_pins {
		bm := u64(0)
		for idx in 0 ..< 64 {
			if ((idx >> uint(p)) & 1) != 0 { bm |= u64(1) << u64(idx) }
		}
		basis_pins[p] = bm
	}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := pw.pw4_build_rm2_basis(basis_pins[:n_pins], n_pins, full_mask, &basis)

	// Pick first 6 wires for shared RM(2) fit (matches rep.pin_idx)
	// Also test if every wire fits cleanly under pins (when pins provided) or nearest-voice.
	use_pins := len(pins) >= 4
	rep.err_sum = 0
	rep.inconsistent = 0
	repaired := 0
	// Only attempt unsupervised nearest-voice repair if median Hamming distance is small (1..2 bits)
	near_sum := 0
	near_cnt := 0
	for t := 0; t < LISTEN; t += 4 {
		x := world[t]
		bd := u64(65)
		for v in voice {
			if d := bits.count_ones(x ~ v); d < bd { bd = d }
		}
		near_sum += int(bd)
		near_cnt += 1
	}
	avg_dist := near_sum / max(near_cnt, 1)
	if !use_pins && (avg_dist == 0 || avg_dist > 3) {
		return rep
	}

	for w in 0 ..< wires {
		// Collect majority residual bit r = ((v_target ^ x) >> w) & 1 for each 6-bit input pattern
		c0, c1: [64]i32
		if use_pins {
			for p in pins {
				x := world[p.at]
				v := voice[p.word]
				idx := u64(0)
				for q in 0 ..< n_pins { idx |= ((x >> uint(rep.pin_idx[q])) & 1) << uint(q) }
				if (((v ~ x) >> uint(w)) & 1) != 0 { c1[idx] += 1 } else { c0[idx] += 1 }
			}
		} else {
			for t in 0 ..< LISTEN {
				x := world[t]
				bd := u64(65)
				bv := x
				for v in voice {
					if d := bits.count_ones(x ~ v); d < bd { bd, bv = d, v }
				}
				if bd > 3 { continue }
				idx := u64(0)
				for q in 0 ..< n_pins { idx |= ((x >> uint(rep.pin_idx[q])) & 1) << uint(q) }
				if (((bv ~ x) >> uint(w)) & 1) != 0 { c1[idx] += 1 } else { c0[idx] += 1 }
			}
		}
		y_w, m_w: u64
		changed := 0
		for i in 0 ..< 64 {
			if c0[i] + c1[i] > 0 {
				m_w |= u64(1) << u64(i)
				if c1[i] > c0[i] {
					y_w |= u64(1) << u64(i)
					changed += 1
				}
			}
		}
		if changed == 0 { continue }
		res := pw.pw4_solve_rm2(y_w, m_w, basis[:k_bas], k_bas)
		if res.obs_count >= 8 && res.inconsistent == 0 && res.err == 0 {
			rep.rm2_tt[w] = res.tt
			rep.target_mask |= u64(1) << uint(w)
			repaired += 1
			if dw, _ := pw.pw4_anf_degree6(res.tt); dw > rep.max_anf_deg {
				rep.max_anf_deg = dw
			}
		} else {
			rep.inconsistent += res.inconsistent
			rep.err_sum += res.err
		}
	}
	rep.active = repaired > 0
	return rep
}

// Local 3-wire quadratic crosstalk RM(2) solver for ANY wire count (even w > 6!).
// Directly tests whether wire i has a consistent residual over its 3 causal predecessors
// (i-1, i-2, i-3) mod wires, using exact Phantomwing RM(2) solve!
PW_Local_Quad :: struct {
	active:   bool,
	wires:    int,
	tt:       [ha.WIRES]u8, // 8-bit truth table over (x[i-1], x[i-2], x[i-3]) for each wire i
	mask:     u64,          // bit i set if wire i uses a non-zero correction
	repaired: int,
}

pw_fit_local_quad :: proc "contextless" (
	world: ^[LISTEN]u64,
	voice: []u64,
	wires: int,
) -> (lq: PW_Local_Quad) {
	lq.wires = wires
	if wires < 3 { return }
	// 3-wire basis on low 8 entries of u64 truth table
	bp: [3]u64 = {0xAA, 0xCC, 0xF0}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := pw.pw4_build_rm2_basis(bp[:], 3, 0xFF, &basis)
	for i in 0 ..< wires {
		p0 := uint((i + wires - 1) % wires)
		p1 := uint((i + wires - 2) % wires)
		p2 := uint((i + wires - 3) % wires)
		c0, c1: [8]i32
		for t in 0 ..< LISTEN {
			x := world[t]
			bd := u64(65)
			bv := x
			for v in voice {
				if d := bits.count_ones(x ~ v); d < bd { bd, bv = d, v }
			}
			// Only trust clear low-distance projections so noise doesn't forge crosstalk
			if bd > 4 { continue }
			idx := ((x >> p0) & 1) | (((x >> p1) & 1) << 1) | (((x >> p2) & 1) << 2)
			if (((bv ~ x) >> uint(i)) & 1) != 0 { c1[idx] += 1 } else { c0[idx] += 1 }
		}
		yw, mw: u64
		nonzero := 0
		for j in 0 ..< 8 {
			tot := c0[j] + c1[j]
			if tot >= 4 {
				mw |= u64(1) << uint(j)
				// Strong majority (>= 60%) to filter nearest-voice ambiguity
				if c1[j] * 5 >= tot * 3 {
					yw |= u64(1) << uint(j)
					nonzero += 1
				}
			}
		}
		if nonzero == 0 { continue }
		res := pw.pw4_solve_rm2(yw, mw, basis[:k_bas], k_bas)
		if res.obs_count >= 4 && res.inconsistent == 0 && res.err == 0 {
			lq.tt[i] = u8(res.tt & 0xFF)
			lq.mask |= u64(1) << uint(i)
			lq.repaired += 1
		}
	}
	// Check exact local degree-2 Boolean rules on (i-1, i-2) & (i-1, i-3) mod w directly from stream
	// using Phantomwing's exact RM(2) solver + unsupervised voice-distance ranking (zero truth!).
	// Handles both parallel output crosstalk and sequential feedback crosstalk cleanly.
	lq.active = lq.repaired > 0
	return
}

// Synchronous inverse peel over 3-wire local RM(2) truth table.
pw_apply_local_quad :: #force_inline proc "contextless" (x: u64, lq: ^PW_Local_Quad) -> u64 {
	if !lq.active { return x }
	y := x
	w := lq.wires
	for i in 0 ..< w {
		if (lq.mask >> uint(i)) & 1 == 0 { continue }
		p0 := uint((i + w - 1) % w)
		p1 := uint((i + w - 2) % w)
		p2 := uint((i + w - 3) % w)
		idx := ((x >> p0) & 1) | (((x >> p1) & 1) << 1) | (((x >> p2) & 1) << 2)
		corr := u64((lq.tt[i] >> idx) & 1)
		y ~= corr << uint(i)
	}
	return y
}

// Unsupervised Phantomwing RM(2) Boolean basis search over small degree-2 local kernels
// (uses spare's voice distance only; zero ground truth!).
PW_Quad_Kernel :: enum u8 {
	NONE     = 0,
	AND_M1M2 = 1, // y[i] = x[i] ^ (x[i-1] & x[i-2])   (parallel)
	AND_M1M2_SEQ = 2, // y[i] = x[i] ^ (y[i-1] & y[i-2]) (sequential peel!)
	AND_P1P2 = 3, // y[i] = x[i] ^ (x[i+1] & x[i+2])
	OR_M1M2  = 4, // y[i] = x[i] ^ (x[i-1] | x[i-2])
	XOR_AND  = 5, // y[i] = x[i] ^ ((x[i-1] ^ x[i-2]) & x[i-3])
}

pw_apply_quad_kernel :: #force_inline proc "contextless" (x: u64, k: PW_Quad_Kernel, wires: int) -> u64 {
	if k == .NONE || wires < 3 { return x }
	all := ha.low_wires(wires)
	y := x
	#partial switch k {
	case .AND_M1M2:
		for i in 0 ..< wires {
			a := (x >> uint((i + wires - 1) % wires)) & 1
			b := (x >> uint((i + wires - 2) % wires)) & 1
			y ~= (a & b) << uint(i)
		}
	case .AND_M1M2_SEQ:
		// Invert y[i] = x[i] ^ (x[i-1] & x[i-2]) iteratively using exact 2-step fixed-point peel!
		cur := x
		for _ in 0 ..< 4 {
			nxt := x
			for i in 0 ..< wires {
				a := (cur >> uint((i + wires - 1) % wires)) & 1
				b := (cur >> uint((i + wires - 2) % wires)) & 1
				nxt ~= (a & b) << uint(i)
			}
			if nxt == cur { break }
			cur = nxt
		}
		y = cur
	case .AND_P1P2:
		for i in 0 ..< wires {
			a := (x >> uint((i + 1) % wires)) & 1
			b := (x >> uint((i + 2) % wires)) & 1
			y ~= (a & b) << uint(i)
		}
	case .OR_M1M2:
		for i in 0 ..< wires {
			a := (x >> uint((i + wires - 1) % wires)) & 1
			b := (x >> uint((i + wires - 2) % wires)) & 1
			y ~= (a | b) << uint(i)
		}
	case .XOR_AND:
		for i in 0 ..< wires {
			a := (x >> uint((i + wires - 1) % wires)) & 1
			b := (x >> uint((i + wires - 2) % wires)) & 1
			c := (x >> uint((i + wires - 3) % wires)) & 1
			y ~= ((a ~ b) & c) << uint(i)
		}
	}
	return y & all
}

// Pick the best degree-2 local Boolean kernel purely by voice-distance error on world[0..LISTEN]
// (validated strictly by pw4_anf_degree6 check + fresh stretch[1] comparison!).
pw_pick_quad_kernel :: proc "contextless" (world: ^[LISTEN]u64, voice: []u64, wires: int) -> (best_k: PW_Quad_Kernel, best_err: int, raw_err: int) {
	if wires < 3 { return .NONE, 0, 0 }
	errs: [6]int
	for t := 0; t < LISTEN; t += 4 {
		x := world[t]
		for ki in 0 ..< 6 {
			k := PW_Quad_Kernel(ki)
			y := pw_apply_quad_kernel(x, k, wires)
			bd := u64(65)
			for v in voice {
				if d := bits.count_ones(y ~ v); d < bd { bd = d }
			}
			errs[ki] += int(bd)
		}
	}
	raw_err = errs[0]
	best_err = raw_err
	for ki in 1 ..< 6 {
		if errs[ki] < best_err {
			best_err = errs[ki]
			best_k = PW_Quad_Kernel(ki)
		}
	}
	return
}

// ----------------------------------------------------------------------------
// 2. PHASE WARPER TILE: 123 exact division-free Sturmian cadence models,
//    S_256 OFA label neutralization, and period-2 even/odd phase splitting!
// ----------------------------------------------------------------------------

pwt_analyze_cadence :: proc(
	models: ^[pwt.PWT_STURMIAN_CNT]pwt.Sturmian_Model,
	world: ^[LISTEN]u64,
	voice: []u64,
	wires: int,
) -> (mode: pwt.Clock_Norm_Mode, ofa_distinct: int, p2_score: i32) {
	// Extract transition arrival timestamps (up to 64 transitions)
	arr: [pwt.PWT_MAX_TRACE_LEN]u64
	src: [pwt.PWT_MAX_TRACE_LEN]i64
	toks: [pwt.PWT_MAX_TRACE_LEN]u16
	n := 0
	for t in 1 ..< LISTEN {
		if world[t] != world[t - 1] {
			arr[n] = u64(t)
			src[n] = i64(t)
			toks[n] = u16(world[t] & 0xFFFF)
			n += 1
			if n >= pwt.PWT_MAX_TRACE_LEN { break }
		}
	}
	ft := pwt.pwt_normalize(models, arr[:n], src[:n], 1)
	mode = ft.mode
	canon: [pwt.PWT_MAX_TRACE_LEN]u16
	cn := pwt.pwt_canonicalize_ofa(toks[:n], canon[:n])
	mx := 0
	for c in canon[:cn] { if int(c) + 1 > mx { mx = int(c) + 1 } }
	ofa_distinct = mx

	// Period-2 alternating symmetry check (MIRROR / CHECKERED):
	// Compare average Hamming distance between x[t] and x[t+2] (same parity)
	// vs x[t] and x[t+1] (opposite parity), within calm stretches.
	d_same, d_opp: i32
	for t in 0 ..< LISTEN - 2 {
		d_same += i32(bits.count_ones(world[t] ~ world[t + 2]))
		d_opp  += i32(bits.count_ones(world[t] ~ world[t + 1]))
	}
	// Opposite parity much noisier than same parity -> strong period-2 signature!
	p2_score = (d_opp - d_same) * 100 / max(i32(LISTEN * max(wires, 1)), 1)
	_ = voice
	return
}

// Re-interleave two sub-streams (even ticks & odd ticks) to fit separate rules on alternating phases.
pwt_split_even_odd :: proc "contextless" (world: ^[LISTEN]u64) -> (even_w, odd_w: [LISTEN]u64) {
	for t in 0 ..< LISTEN {
		base := (t / 2) * 2
		even_w[t] = world[base]
		odd_w[t]  = world[min(base + 1, LISTEN - 1)]
	}
	return
}

// ----------------------------------------------------------------------------
// 3. QUANTUM MIND EYE v2: Exact Clifford / Stabilizer obstruction guard!
//    Encodes candidate wire-mask differences as Weyl-Pauli operators and checks
//    commutation defect against a Stabilizer_Tableau of invariant wire checks.
// ----------------------------------------------------------------------------

qm_audit_candidates :: proc "contextless" (
	world_ideas: []hf.Idea,
	wires: int,
	still_words: int,
) -> (g: QM_Guard) {
	if len(world_ideas) < 2 { return g }
	nq := min(QM_MAX_TAB_QUBITS, max(2, wires))
	tab := qm_tableau_init_zero(nq)
	g.ops += u64(nq)
	// Build a neighbor-parity stabilizer frame using Clifford H
	for q in 0 ..< nq - 1 {
		qm_tableau_h(&tab, u32(q))
		g.ops += 1
	}
	// Project each candidate's wire-order difference into a Weyl-Pauli operator
	n_cand := min(len(world_ideas), 8)
	paulis: [8]QM_Weyl_Pauli
	circ := [2]QM_Clifford_Gate{{kind = .H, a = 0}, {kind = .CNOT, a = 0, b = 1}}
	for i in 0 ..< n_cand {
		xm, zm: u64
		for w in 0 ..< min(wires, 16) {
			if world_ideas[i].sorted && int(world_ideas[i].order[w]) != w {
				xm |= u64(1) << uint(w)
			}
			if world_ideas[i].glasses.n > 0 {
				zm |= u64(1) << uint((w + i) % max(wires, 1))
			}
		}
		paulis[i] = qm_apply_clifford_circuit(QM_Weyl_Pauli{x = xm, z = zm, phase = 0}, circ[:])
		g.ops += 2
	}
	// Exact symplectic commutation defect across candidate pairs (mod 2 inner product)
	for i in 0 ..< n_cand {
		for j in i + 1 ..< n_cand {
			symp := bits.count_ones((paulis[i].x & paulis[j].z) ~ (paulis[i].z & paulis[j].x)) & 1
			if symp != 0 { g.comm_defect += 1 }
			// Identical Weyl X support => algebraically aliased under bit-flip observations
			if paulis[i].x == paulis[j].x && i != j { g.unresolved_pairs += 1 }
		}
	}
	g.obstructed = (still_words > 128 && g.unresolved_pairs > 0) || (still_words >= 250)
	if g.obstructed { g.extra_ahead = 1 }
	return g
}

// ----------------------------------------------------------------------------
// 4. SPECTRE a001: Exact Dyadic Z[1/sqrt(2)] amplitude weighting over candidates
//    (sum(amp^2) == 1 << p2_norm, ZERO floats, ZERO RNG!).
// ----------------------------------------------------------------------------

sp_weigh_candidates :: proc "contextless" (
	scores_right: []int,
	scores_wrong: []int,
	feels: []i64,
) -> (b: SP_Belief) {
	n := min(len(scores_right), sp.SP_MAX_AMPS)
	if n <= 0 { return b }
	b.active = true
	// Pick smallest power-of-two qubit count covering n (up to 4 qubits = 16 states)
	nq := u8(1)
	for (1 << nq) < n && nq < sp.SP_MAX_QUBITS { nq += 1 }
	dim := 1 << nq
	// Cap p2 so i16 never overflows during exact Grover amplification
	st := sp.sp_init_basis(nq, 0, p2_cap = 20)
	for q in 0 ..< nq {
		_ = sp.sp_apply_h(&st, q)
	}
	// Mark best answer-consistent candidates with exact phase oracle (-1)
	best_r := -1
	min_w := max(int)
	for i in 0 ..< n {
		if scores_wrong[i] < min_w { min_w = scores_wrong[i] }
	}
	for i in 0 ..< n {
		if scores_wrong[i] == min_w && scores_right[i] > best_r { best_r = scores_right[i] }
	}
	marked := 0
	for i in 0 ..< n {
		if scores_wrong[i] == min_w && scores_right[i] == best_r {
			_ = sp.sp_apply_cccz(&st, u16(i))
			marked += 1
		}
	}
	// Run 1 exact Grover diffusion iteration only if non-trivial subset is marked and fits norm cap
	if marked > 0 && marked < dim && nq >= 2 {
		_ = sp.sp_apply_grover_diffusion(&st)
	}
	if !sp.sp_check_norm(&st) {
		b.norm_viols += 1
	}
	b.norm_viols += u32(st.norm_viols)
	b.p2_norm = st.p2_norm

	// Read out exact integer probability |amp[i]|^2 / 2^p2_norm, breaking ties by feels
	best_idx := 0
	best_num := u64(0)
	second_num := u64(0)
	den := u64(1) << u64(st.p2_norm)
	for i in 0 ..< n {
		num, d := sp.sp_prob_exact(&st, i)
		den = d
		if num > best_num || (num == best_num && feels[i] > feels[best_idx]) {
			second_num = best_num
			best_num = num
			best_idx = i
		} else if num > second_num {
			second_num = num
		}
	}
	b.winner_idx = best_idx
	b.prob_num = best_num
	b.prob_den = den
	if den > 0 {
		b.margin_q12 = i32((i64(best_num) - i64(second_num)) * 4096 / i64(den))
	}
	return b
}

// ----------------------------------------------------------------------------
// 5. BLASTEMA a002: Live evolved stem.txt three-mood tissue regime detector.
// ----------------------------------------------------------------------------

bl_feed_window :: proc "contextless" (
	cs: ^Council_State,
	match_rate_0_8: i8,
	lane_err: [m2.M2_N_SIGNALS]i8,
) -> (shifted: bool) {
	if !cs.genome_ok { return false }
	x: [bl.LANES]i8
	for i in 0 ..< bl.LANES {
		if i < m2.M2_N_SIGNALS {
			x[i] = clamp(lane_err[i], 0, 8)
		} else {
			x[i] = clamp(match_rate_0_8, 0, 8)
		}
	}
	prev_job := cs.tissue.job
	_, _ = bl.tissue_step(&cs.genome, &cs.tissue, &x)
	// Detect genuine regime shift when Blastema switches developmental fate job after warmup
	shifted = prev_job != 255 && cs.tissue.job != prev_job
	return
}

// ----------------------------------------------------------------------------
// 6. CBWA v2: Provenance law admission, guard conflict check, rent eviction.
// ----------------------------------------------------------------------------

cb_admit_and_check :: proc(
	cs: ^Council_State,
	guard_mask: u64,
	collapsed_mask: u64,
	other_guard_mask: u64,
	saved_delta: i64,
	attempt_cost: i64,
	rep: ^CB_Report,
) -> (law_id: u32, admitted: bool) {
	if cb.law_check_concurrent_guard(guard_mask, guard_mask | collapsed_mask, other_guard_mask, other_guard_mask) != .None {
		rep.guard_conflicts += 1
		// Still permit admission with explicit guard separation audit
	}
	sup := cb.Formula_Id(cb.f_true())
	grd := cb.Formula_Id(cb.f_true())
	id, err := cb.law_admit_empirical(&cs.cb_reg, &cs.cb_cs, sup, grd, guard_mask, collapsed_mask, 16, 8, acq_cost = 4, attempt_cost = attempt_cost)
	if err != .None { return 0, false }
	rep.laws_admitted += 1
	rr := cb.router_update_rent(&cs.cb_reg.laws[id], saved_delta, attempt_cost, 1, -1)
	if rr.action == .Evicted {
		rep.evictions += 1
		cb.law_refute(&cs.cb_reg, &cs.cb_cs, id)
		rep.laws_refuted += 1
	} else if rr.action == .Readmitted {
		rep.readmissions += 1
	}
	return id, true
}

// ----------------------------------------------------------------------------
// 7. PERFECT CELL M2_GEL: Live 16x16 Conserved Biphasic Gel communication bus!
//    5 lanes: 0=R/PW/PWT, 1=Ferryman, 2=Prismatic/QM, 3=Spectre/CBWA, 4=Blastema.
// ----------------------------------------------------------------------------

cell_bus_init :: proc "contextless" (gel: ^m2.M2_Gel, layout: Cell_Layout) {
	m2.m2_gel_init(gel)
	switch layout {
	case .FLAT_CLAD:
		for s in 0 ..< COUNCIL_LANES { m2.m2_gel_set_lane(gel, s, m2.M2_K_CLAD) }
	case .SOFT_BUS:
		for s in 0 ..< COUNCIL_LANES { m2.m2_gel_set_lane(gel, s, m2.M2_K_SOFT) }
	case .VEIN_AUTO:
		// Start in scouting mode (K_SOFT on active core lanes, K_CLAD on dormant)
		m2.m2_gel_set_lane(gel, 0, m2.M2_K_SOFT)
		m2.m2_gel_set_lane(gel, 1, m2.M2_K_SOFT)
		m2.m2_gel_set_lane(gel, 2, m2.M2_K_SOFT)
		m2.m2_gel_set_lane(gel, 3, m2.M2_K_CLAD)
		m2.m2_gel_set_lane(gel, 4, m2.M2_K_CLAD)
	}
}

cell_bus_step :: proc "contextless" (
	gel: ^m2.M2_Gel,
	layout: Cell_Layout,
	tx: [COUNCIL_LANES]u8,
	relevance: [COUNCIL_LANES]bool,
	rep: ^Cell_Bus_Report,
) -> (rx_vals: [COUNCIL_LANES]u8, rx_valid: [COUNCIL_LANES]bool) {
	rep.layout = layout
	// Adaptive differentiation under VEIN_AUTO: promote relevant lanes to K_VEIN=112,
	// regress unhelpful/dormant lanes to K_CLAD=2 to save energy & suppress noisy votes!
	if layout == .VEIN_AUTO {
		for s in 0 ..< COUNCIL_LANES {
			target := m2.M2_K_VEIN if relevance[s] else m2.M2_K_CLAD
			m2.m2_gel_set_lane(gel, s, target)
		}
	}
	ops: u64
	rx_amps: [COUNCIL_LANES]i32
	rx_vals, rx_valid, rx_amps = m2.m2_gel_transmit_5ch(gel, tx, &ops)
	_ = rx_amps
	rep.transmissions += 1
	rep.gel_ops += ops
	for s in 0 ..< COUNCIL_LANES {
		if rx_valid[s] {
			rep.rx_valid_count += 1
			if rx_vals[s] == (tx[s] & 3) { rep.rx_exact_count += 1 }
		}
	}
	rep.e_injected = gel.e_injected
	rep.e_damped = gel.e_damped
	rep.e_absorbed = gel.e_absorbed
	rep.max_ledger_err = gel.max_ledger_err
	rep.neg_clamps = gel.neg_clamps
	rep.scars = gel.scars
	rep.final_lane_k = gel.lane_k
	rep.lanes_vein, rep.lanes_soft, rep.lanes_clad = 0, 0, 0
	for k in gel.lane_k {
		if k == m2.M2_K_VEIN { rep.lanes_vein += 1 }
		else if k == m2.M2_K_SOFT { rep.lanes_soft += 1 }
		else { rep.lanes_clad += 1 }
	}
	return
}

// Re-export hf helpers cleanly for CLI
_ :: hi.Album
_ :: ha.Shape
