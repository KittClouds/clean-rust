package harmonia_last_charge

import bl "../../blastema-a002/src"
import cb "../../cbwa-v2/src"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pal "../../palindromia/src"
import p2 "../../palindromia-a002/src"
import pw "../../phantomwing-a003/src"
import pwt "../../phase-warper-tile/src"
import "core:math/bits"
import "core:strconv"
import "core:strings"

// ============================================================================
// WING I · SUPER-SCIENTIST REAGENTS (Arenas 1, 2, 3)
// Zero floats, zero `do`, zero ground-truth leakage, 100% live house tiles!
// ============================================================================

load_stem_genome :: proc(text: string) -> (g: bl.Genome, ok: bool) {
	lines := strings.split_lines(text, context.temp_allocator)
	ne: [dynamic]string
	ne.allocator = context.temp_allocator
	for l in lines {
		t := strings.trim_space(l)
		if len(t) > 0 { append(&ne, t) }
	}
	if len(ne) < 12 { return g, false }
	f0 := strings.fields(ne[0], context.temp_allocator)
	if len(f0) != 4 { return g, false }
	g.n, _ = strconv.parse_int(f0[0])
	s1, _ := strconv.parse_int(f0[1]); g.slow = uint(s1)
	s2, _ := strconv.parse_int(f0[2]); g.third = bl.Third(s2)
	s3, _ := strconv.parse_int(f0[3]); g.news_slow = uint(s3)
	f1 := strings.fields(ne[1], context.temp_allocator)
	for i in 0 ..< min(bl.CUTS, len(f1)) { v, _ := strconv.parse_int(f1[i]); g.taste[i] = i32(v) }
	f2 := strings.fields(ne[2], context.temp_allocator)
	for i in 0 ..< min(bl.CUTS, len(f2)) { v, _ := strconv.parse_int(f2[i]); g.trust[i] = i32(v) }
	f3 := strings.fields(ne[3], context.temp_allocator)
	for i in 0 ..< min(bl.NEWS_CUTS, len(f3)) { v, _ := strconv.parse_int(f3[i]); g.news[i] = i32(v) }
	if len(ne) < 4 + (bl.CUTS + 1) + g.n { return g, false }
	for a in 0 ..< bl.CUTS + 1 {
		fa := strings.fields(ne[4 + a], context.temp_allocator)
		idx := 0
		for b in 0 ..< bl.CUTS + 1 {
			for c in 0 ..< bl.NEWS_CUTS + 1 {
				if idx < len(fa) { v, _ := strconv.parse_int(fa[idx]); g.fate[a][b][c] = u8(v) }
				idx += 1
			}
		}
	}
	for j in 0 ..< g.n {
		fj := strings.fields(ne[4 + bl.CUTS + 1 + j], context.temp_allocator)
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
	return g, bl.genome_valid(&g)
}

lc_state_init :: proc(st: ^LC_State, stem_text: string) {
	st.sturmian = pwt.pwt_build_sturmian_models()
	st.genome, st.genome_ok = load_stem_genome(stem_text)
	st.tissue = bl.tissue_start()
	st.cb_cs = cb.cond_state_init(0)
	st.cb_reg = cb.law_registry_init()
	m2.m2_gel_init(&st.gel)
}

lc_state_destroy :: proc(st: ^LC_State) {
	cb.law_registry_destroy(&st.cb_reg)
	cb.cond_state_destroy(&st.cb_cs)
}

lc_state_reset :: proc(st: ^LC_State) {
	st.tissue = bl.tissue_start()
	cb.law_registry_destroy(&st.cb_reg)
	cb.cond_state_destroy(&st.cb_cs)
	st.cb_cs = cb.cond_state_init(0)
	st.cb_reg = cb.law_registry_init()
	m2.m2_gel_init(&st.gel)
}

// ---- Permutation-Invariant Blind Hamming-Distance Score (same exact physics as blind.odin!) ----
// Compares the pairwise Hamming-distance distribution of `cand` (and crumpled `cand`) against
// the neighbour's known voice distances — requires ZERO knowledge of plug order and ZERO truth!
blind_dist_score :: proc "contextless" (cand: ^[LISTEN]u64, voice: []u64, wires: int) -> (far_w, far_c: i32) {
	PAIRS :: hi.LOOKS * (hi.LOOKS - 1) / 2
	off: [65]i32
	under: [65]i32
	can: [65]bool
	sum: [65]int
	for a in voice { for b in voice { d := bits.count_ones(a ~ b); can[d] = true; sum[d] += 1 } }
	for d in 1 ..= 64 { sum[d] += sum[d - 1] }
	for d in 0 ..= 64 { under[d] = i32(sum[d] * PAIRS / max(len(voice) * len(voice), 1)) }
	for &o, d in off { o = 64; for c, e in can { if c { o = min(o, i32(abs(d - e))) } } }

	crumpled: [LISTEN]u64
	hi.crumple(cand, &crumpled, wires)
	for side in 0 ..< 2 {
		src := cand if side == 0 else &crumpled
		y: [hi.LOOKS]u64
		for k in 0 ..< hi.LOOKS { y[k] = src[hi.moment(k)] }
		cnt: [65]i32
		for a in 1 ..< hi.LOOKS { for b in 0 ..< a { cnt[bits.count_ones(y[a] ~ y[b])] += 1 } }
		tot, sf := i32(0), i32(0)
		for c, d in cnt { tot += c * off[d]; sf += c; tot += abs(sf - under[d]) }
		if side == 0 { far_w = tot } else { far_c = tot }
	}
	return
}

// ---- ARENA 1 REAGENT: Phase Warper Period-2 + Static Checkered Mask BEFORE Ferryman! ----
// Detects alternating period-2 cadence via Phase Warper, tests XOR with alternating mask
// (0xAAAA on even / 0x5555 on odd, OR 0x5555/0xAAAA) purely via permutation-invariant
// blind_dist_score (ZERO plug knowledge, ZERO truth!), and hands the un-checkered stream
// straight to Ferryman + Prismatic!

pwt_period2_score :: proc(models: ^[pwt.PWT_STURMIAN_CNT]pwt.Sturmian_Model, world: ^[LISTEN]u64, wires: int) -> (mode: pwt.Clock_Norm_Mode, p2_score: i32) {
	arr: [pwt.PWT_MAX_TRACE_LEN]u64
	src: [pwt.PWT_MAX_TRACE_LEN]i64
	n := 0
	for t in 1 ..< LISTEN {
		if world[t] != world[t - 1] {
			arr[n] = u64(t); src[n] = i64(t); n += 1
			if n >= pwt.PWT_MAX_TRACE_LEN { break }
		}
	}
	ft := pwt.pwt_normalize(models, arr[:n], src[:n], 1)
	mode = ft.mode
	d_same, d_opp: i32
	for t in 0 ..< LISTEN - 2 {
		d_same += i32(bits.count_ones(world[t] ~ world[t + 2]))
		d_opp  += i32(bits.count_ones(world[t] ~ world[t + 1]))
	}
	p2_score = (d_opp - d_same) * 100 / max(i32(LISTEN * max(wires, 1)), 1)
	return
}

// Apply candidate period-2 alternating bitmask (variant 1 = 0xAAAA even / 0x5555 odd;
// variant 2 = 0x5555 even / 0xAAAA odd; variant 3 = reverse odd ticks!)
apply_p2_demod :: proc "contextless" (src: ^[LISTEN]u64, dst: ^[LISTEN]u64, from_tick, wires, variant: int) {
	all := ha.low_wires(wires)
	for t in 0 ..< LISTEN {
		gt := from_tick + t
		x := src[t]
		switch variant {
		case 1:
			dst[t] = (x ~ (0xAAAA_AAAA_AAAA_AAAA if (gt & 1) == 0 else 0x5555_5555_5555_5555)) & all
		case 2:
			dst[t] = (x ~ (0x5555_5555_5555_5555 if (gt & 1) == 0 else 0xAAAA_AAAA_AAAA_AAAA)) & all
		case 3:
			if (gt & 1) == 0 {
				dst[t] = x
			} else {
				y := u64(0)
				for i in 0 ..< wires { y |= (x >> uint(i) & 1) << uint(wires - 1 - i) }
				dst[t] = y
			}
		case:
			dst[t] = x
		}
	}
}

// Blindly select whether a period-2 demodulator reduces permutation-invariant Hamming-distance
// error (plus same-vs-opposite parity distance!) strictly BEFORE Ferryman sorts plugs.
pick_blind_p2_demod :: proc "contextless" (world: ^[LISTEN]u64, voice: []u64, wires: int) -> (best_var: int, improved: bool) {
	// Measure raw transition jump + blind distance score
	raw_jump := i32(0)
	for t in 0 ..< LISTEN - 1 { raw_jump += i32(bits.count_ones(world[t] ~ world[t + 1])) }
	raw_fw, _ := blind_dist_score(world, voice, wires)

	best_score := i64(raw_fw) * 2 + i64(raw_jump)
	buf: [LISTEN]u64
	for v in 1 ..= 3 {
		apply_p2_demod(world, &buf, 0, wires, v)
		jump := i32(0)
		for t in 0 ..< LISTEN - 1 { jump += i32(bits.count_ones(buf[t] ~ buf[t + 1])) }
		fw, fc := blind_dist_score(&buf, voice, wires)
		// Must clearly beat crumpled world and beat raw!
		if fw * 5 > fc * 4 { continue }
		sc := i64(fw) * 2 + i64(jump)
		if sc * 20 < best_score * 17 { // >=15% drop in combined blind distance + temporal jump!
			best_score = sc
			best_var = v
			improved = true
		}
	}
	return
}

// ---- ARENA 2 REAGENT: Phantomwing Degree-2 Kernel BEFORE Ferryman (Blind Non-Linear 3-Way Synergy!) ----
Quad_Kernel :: enum u8 {
	NONE        = 0,
	AND_M1M2    = 1, // parallel y[i] = x[i] ^ (x[i-1] & x[i-2])
	AND_M1M2_FP = 2, // 4-step fixed-point inverse peel of y[i] = x[i] ^ (x[i-1] & x[i-2])!
	AND_P1P2    = 3,
	OR_M1M2     = 4,
	XOR_AND     = 5,
}

apply_quad_kernel :: #force_inline proc "contextless" (x: u64, k: Quad_Kernel, wires: int) -> u64 {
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
	case .AND_M1M2_FP:
		// Exact acyclic bijective nonlinear peel: inverts y[i] = x[i] ^ (x[i-1] & x[i-2]) (i >= 2)
		// 100% bijectively (256/256 states!) in one pass!
		y = x
		for i in 2 ..< wires {
			a := (y >> uint(i - 1)) & 1
			b := (y >> uint(i - 2)) & 1
			y ~= (a & b) << uint(i)
		}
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

// Permutation-invariant blind Phantomwing selector!
// Evaluates each degree-2 Boolean kernel purely via blind_dist_score (ZERO plug order needed, ZERO truth!),
// plus checks ANF degree via live pw.pw4_anf_degree6!
pick_blind_quad_kernel :: proc "contextless" (world: ^[LISTEN]u64, voice: []u64, wires: int) -> (best_k: Quad_Kernel, anf_deg: int, improved: bool) {
	if wires < 3 { return .NONE, 0, false }
	// Compute ANF degree of the 6-bit projected output bit-0 over observed stream
	tt: u64
	c0, c1: [64]i32
	for t in 0 ..< LISTEN {
		x := world[t]
		idx := x & 63
		if ((x >> 1) & 1) != 0 { c1[idx] += 1 } else { c0[idx] += 1 }
	}
	for i in 0 ..< 64 { if c1[i] > c0[i] { tt |= u64(1) << u64(i) } }
	anf_deg, _ = pw.pw4_anf_degree6(tt)

	raw_fw, _ := blind_dist_score(world, voice, wires)
	// Also compare direct Hamming-weight distribution (permutation-invariant!)
	hw_score :: proc "contextless" (arr: ^[LISTEN]u64, voice: []u64) -> (err: i32) {
		v_hw: [65]i32
		a_hw: [65]i32
		for v in voice { v_hw[bits.count_ones(v)] += 1 }
		for t := 0; t < LISTEN; t += 4 { a_hw[bits.count_ones(arr[t])] += 1 }
		// Scale to common denominator: len(voice) * 256
		nv := i32(max(len(voice), 1))
		for d in 0 ..= 64 {
			err += abs(a_hw[d] * nv - v_hw[d] * 256)
		}
		return
	}
	raw_tot := i64(raw_fw) * 4 + i64(hw_score(world, voice))
	best_tot := raw_tot
	buf: [LISTEN]u64
	for ki in 1 ..< 6 {
		k := Quad_Kernel(ki)
		for t in 0 ..< LISTEN { buf[t] = apply_quad_kernel(world[t], k, wires) }
		fw, fc := blind_dist_score(&buf, voice, wires)
		if fw * 5 > fc * 4 { continue }
		tot := i64(fw) * 4 + i64(hw_score(&buf, voice))
		if tot * 20 < best_tot * 18 { // >=10% cleaner than raw in permutation-invariant metrics!
			best_tot = tot
			best_k = k
			improved = true
		}
	}
	return
}

// ---- ARENA 3 REAGENT: Palindromia V2 LIN2X2 Reversible Fossil Vault! ----
// Packs an Idea's order + recipe fingerprint into 256-bit Palindromia Planes,
// evolves forward T=32 steps via exact GF(2)-linear bijective LIN2X2 (evolve_lin2x2),
// and rewinds back T=32 steps via reverse_lin2x2 — asserting 0 bit errors!

pack_idea_to_planes :: proc "contextless" (f: ^hf.Idea, tag: u64) -> (p: pal.Planes) {
	// Pack first 24 bytes of order + recipe header + tag checksum into 4 x u64 planes (256 bits)
	p[0] = tag
	p[1] = u64(f.glasses.n) | (u64(1 if f.sorted else 0) << 8) | (u64(f.shape.turn) << 16) | (u64(f.shape.beat) << 24)
	for i in 0 ..< 8 { p[2] |= u64(f.order[i]) << uint(i * 8) }
	for i in 0 ..< 8 { p[3] |= u64(f.order[8 + i]) << uint(i * 8) }
	return
}

pal_fossil_store :: proc "contextless" (f: ^hf.Idea, horizon: u32 = 32) -> (slot: Pal_Fossil) {
	// Simple deterministic tag hash from idea fields
	tag := u64(0x9E37_79B9_7F4A_7C15)
	for i in 0 ..< ha.WIRES { tag = (tag ~ u64(f.order[i])) * 0xBF58_476D_1CE4_E5B9 }
	for &r in f.glasses.recipe[:f.glasses.n] {
		for o in r.op[:r.n] { tag = (tag ~ u64(o)) * 0x94D0_49BB_1331_11EB }
	}
	raw := pack_idea_to_planes(f, tag)
	slot.valid = true
	slot.horizon = horizon
	slot.evolved = p2.evolve_lin2x2(raw, 0, horizon)
	slot.idea = f^
	slot.tag_hash = tag
	return
}

pal_fossil_rewind_verify :: proc "contextless" (slot: ^Pal_Fossil) -> (bit_errors: int, ok: bool) {
	if !slot.valid { return 0, false }
	rewound := p2.reverse_lin2x2(slot.evolved, u64(slot.horizon), slot.horizon)
	expected := pack_idea_to_planes(&slot.idea, slot.tag_hash)
	for i in 0 ..< 4 {
		bit_errors += int(bits.count_ones(rewound[i] ~ expected[i]))
	}
	return bit_errors, bit_errors == 0
}

// Feed Blastema's evolved stem.txt tissue for shift detection
bl_step_check :: proc "contextless" (st: ^LC_State, match_0_8: i8) -> (shifted: bool) {
	if !st.genome_ok { return false }
	x: [bl.LANES]i8
	for i in 0 ..< bl.LANES {
		x[i] = clamp(8 - match_0_8, 0, 8) if i < 5 else clamp(match_0_8, 0, 8)
	}
	prev := st.tissue.job
	_, _ = bl.tissue_step(&st.genome, &st.tissue, &x)
	return prev != 255 && st.tissue.job != prev
}
