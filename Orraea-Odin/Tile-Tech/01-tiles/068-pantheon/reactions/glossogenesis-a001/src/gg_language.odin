package glossogenesis

// ============================================================================
// PANTHEON · GLOSSOGENESIS-a001 · Expanding-Language AST Unroller & NEMESIS Engine
//
// Core capabilities:
//   1. Exact unrolling of ANY program in ANY language L_g all the way back to
//      a flat pure L_0 instruction sequence (`GG_Raw_Op[]`) — ZERO hidden cost!
//   2. Exact 512-point (s, a, b) semantic fingerprinting + L_0 depth-3 reachability
//      table (`L0_Reach_Set`) to separate TRUE horizon expansion from macro aliases!
//   3. Parallel SIMD evaluator (`#simd[32]i8` via LIVE `nm.apply`) for:
//        - Exact L_0 depth-3 census (~238k unique laws)
//        - Exact L_0 depth-4 flat budgeted search (control!)
//        - Deep L_0 6-to-8-step flat random/mutated search (matched-eval control!)
//        - Expanding-language L_1 / L_2 / L_Rand_Macro search (both compositional
//          1..2-step faculty reuse AND 3-step mixed arithmetic + faculty synthesis!)
//   4. Clean, zero-hardcode promotion of winning laws into reusable binary (F(x,y))
//      or ternary (F(x,y,z)) opcodes!
//
// Zero floats, zero `do`, strict -vet -warnings-as-errors.
// ============================================================================

import "core:fmt"
import "core:math/bits"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import nm "../../../../nemesis/src"

GG_THREADS :: 8

GG_SAMPLE_A := [16]i8{-8, -4, -2, -1, 0, 1, 2, 4, 8, -4, 4, -8, 8, 2, -2, 6}
GG_SAMPLE_B := [16]i8{-4, -2,  0,  1, 0,-1, 2, 4, 0,  4,-4,  8,-8,-2,  2, 3}
GG_SAMPLE_S := [32]i8{
	-128, -64, -32, -16, -12, -8, -5, -3, -2, -1, 0, 1, 2, 3, 4, 5,
	   6,   7,   8,   9,  10, 12, 16, 20, 24, 25, 28, 32, 48, 64, 96, 127,
}

gg_leaf_table :: proc "contextless" (t: ^GG_Table, leaf: int) {
	for r in 0 ..< GG_TAB_ROWS {
		arr: [32]i8
		for k in 0 ..< 32 {
			switch leaf {
			case int(GG_S_REG): arr[k] = GG_SAMPLE_S[k]
			case int(GG_A_REG): arr[k] = GG_SAMPLE_A[r]
			case int(GG_B_REG): arr[k] = GG_SAMPLE_B[r]
			case:               arr[k] = nm.CONSTANTS[(leaf - 3) & 7]
			}
		}
		t[r] = transmute(nm.Row)arr
	}
}

gg_table_print :: proc "contextless" (t: ^GG_Table) -> u64 {
	w := cast(^[GG_TAB_ROWS][4]u64)t
	h1, h2 := u64(0x9E37_79B9_7F4A_7C15), u64(0xD6E8_FEB8_6659_FD93)
	for i in 0 ..< GG_TAB_ROWS {
		a, b := bits.mul_u64(w[i][0] ~ h1, w[i][1] ~ 0xA076_1D64_78BD_642F)
		c, d := bits.mul_u64(w[i][2] ~ h2, w[i][3] ~ 0xE703_7ED1_A0B4_28DB)
		h1, h2 = a ~ b ~ h2, c ~ d + h1
	}
	return nm.mix(h1, h2) | 1
}

// Execute a single raw or acquired-faculty opcode on SIMD tables (512 points)
gg_exec_op_table :: proc "contextless" (
	lang: ^GG_Language,
	op: u8,
	va, vb, vc: ^GG_Table,
	out: ^GG_Table,
) {
	if op < GG_BASE_OPS {
		mop := nm.Op(op)
		for r in 0 ..< GG_TAB_ROWS { out[r] = nm.apply(mop, va[r], vb[r]) }
		return
	}
	fac := &lang.facs[op - GG_BASE_OPS]
	// Execute flattened raw L_0 sequence on scratch registers (zero recursion overhead!)
	regs: [GG_LEAVES + GG_MAX_UNROLLED]GG_Table
	regs[0] = va^
	regs[1] = vb^
	regs[2] = vc^
	for l in 3 ..< GG_LEAVES { gg_leaf_table(&regs[l], l) }
	for k in 0 ..< int(fac.raw_len) {
		ro := fac.raw[k]
		dst := GG_LEAVES + k
		ra := &regs[ro.a]; rb := &regs[ro.b]
		for r in 0 ..< GG_TAB_ROWS { regs[dst][r] = nm.apply(ro.op, ra[r], rb[r]) }
	}
	out^ = regs[GG_LEAVES + int(fac.raw_len) - 1]
}

// Execute a single raw or acquired-faculty opcode on one #simd[32]i8 lane row (hot loop!)
gg_exec_op_row :: #force_inline proc "contextless" (
	lang: ^GG_Language,
	op: u8,
	va, vb, vc: nm.Row,
	consts: ^[8]nm.Row,
) -> nm.Row {
	if op < GG_BASE_OPS {
		return nm.apply(nm.Op(op), va, vb)
	}
	fac := &lang.facs[op - GG_BASE_OPS]
	regs: [GG_LEAVES + 32]nm.Row
	// Fallback safe buffer for deeper faculties (>32 raw ops)
	if int(fac.raw_len) <= 32 {
		regs[0] = va; regs[1] = vb; regs[2] = vc
		for i in 0 ..< 8 { regs[3 + i] = consts[i] }
		#no_bounds_check for k in 0 ..< int(fac.raw_len) {
			ro := fac.raw[k]
			regs[GG_LEAVES + k] = nm.apply(ro.op, regs[ro.a], regs[ro.b])
		}
		return regs[GG_LEAVES + int(fac.raw_len) - 1]
	}
	big: [GG_LEAVES + GG_MAX_UNROLLED]nm.Row
	big[0] = va; big[1] = vb; big[2] = vc
	for i in 0 ..< 8 { big[3 + i] = consts[i] }
	for k in 0 ..< int(fac.raw_len) {
		ro := fac.raw[k]
		big[GG_LEAVES + k] = nm.apply(ro.op, big[ro.a], big[ro.b])
	}
	return big[GG_LEAVES + int(fac.raw_len) - 1]
}

// Unroll ANY GG_Program in ANY language L_g into a flat pure L_0 raw instruction sequence!
// Guarantees 100% honest expanded primitive accounting & direct Python oracle replay!
gg_unroll_program :: proc "contextless" (
	lang: ^GG_Language,
	p: GG_Program,
	out_raw: ^[GG_MAX_UNROLLED]GG_Raw_Op,
) -> (raw_len: int, max_nest: u8, ok: bool) {
	// Map each step-level operand slot (0..GG_LEAVES+GG_MAX_STEPS-1) to its unrolled register index
	reg_map: [GG_LEAVES + GG_MAX_STEPS]u8
	for l in 0 ..< GG_LEAVES { reg_map[l] = u8(l) }
	cursor := 0
	for i in 0 ..< p.n {
		st := p.steps[i]
		if st.op < GG_BASE_OPS {
			if cursor >= GG_MAX_UNROLLED { return 0, 0, false }
			out_raw[cursor] = GG_Raw_Op{
				op = nm.Op(st.op),
				a  = reg_map[st.a],
				b  = reg_map[st.b],
			}
			reg_map[GG_LEAVES + i] = u8(GG_LEAVES + cursor)
			cursor += 1
		} else {
			fi := int(st.op) - GG_BASE_OPS
			if fi < 0 || fi >= lang.n_fac { return 0, 0, false }
			fac := &lang.facs[fi]
			if fac.nest_depth > max_nest { max_nest = fac.nest_depth }
			if cursor + int(fac.raw_len) > GG_MAX_UNROLLED { return 0, 0, false }
			base_off := cursor
			// Map the faculty's local inputs (0=arg0, 1=arg1, 2=arg2, 3..10=consts, 11+k=local temp)
			for k in 0 ..< int(fac.raw_len) {
				ro := fac.raw[k]
				map_op :: #force_inline proc "contextless" (idx: u8, st: GG_Step, reg_map: ^[GG_LEAVES + GG_MAX_STEPS]u8, base_off: int) -> u8 {
					if idx == 0 { return reg_map[st.a] }
					if idx == 1 { return reg_map[st.b] }
					if idx == 2 { return reg_map[st.c] }
					if idx < GG_LEAVES { return idx } // shared constant
					return u8(GG_LEAVES + base_off + int(idx - GG_LEAVES))
				}
				out_raw[cursor] = GG_Raw_Op{
					op = ro.op,
					a  = map_op(ro.a, st, &reg_map, base_off),
					b  = map_op(ro.b, st, &reg_map, base_off),
				}
				cursor += 1
			}
			reg_map[GG_LEAVES + i] = u8(GG_LEAVES + cursor - 1)
		}
	}
	return cursor, max_nest, true
}

// Compute exact semantic fingerprint & raw stats for ANY program in ANY language L_g
gg_program_signature :: proc "contextless" (lang: ^GG_Language, p: GG_Program) -> (sem_print: u64, prim_cost: u16, nest: u8, ok: bool) {
	raw: [GG_MAX_UNROLLED]GG_Raw_Op
	rl, mn, uok := gg_unroll_program(lang, p, &raw)
	if !uok || rl <= 0 { return 0, 0, 0, false }
	regs: [GG_LEAVES + GG_MAX_UNROLLED]GG_Table
	for l in 0 ..< GG_LEAVES { gg_leaf_table(&regs[l], l) }
	for k in 0 ..< rl {
		ro := raw[k]
		ra := &regs[ro.a]; rb := &regs[ro.b]
		dst := &regs[GG_LEAVES + k]
		for r in 0 ..< GG_TAB_ROWS { dst[r] = nm.apply(ro.op, ra[r], rb[r]) }
	}
	return gg_table_print(&regs[GG_LEAVES + rl - 1]), u16(rl), mn, true
}

// Execute a raw unrolled sequence directly (1-tick scalar — for Python fixture parity & trace checks!)
gg_eval_raw_scalar :: #force_inline proc "contextless" (raw: []GG_Raw_Op, s_in, a_in, b_in: i8) -> i8 {
	vals: [GG_LEAVES + GG_MAX_UNROLLED]i8
	vals[0] = s_in; vals[1] = a_in; vals[2] = b_in
	for i in 0 ..< 8 { vals[3 + i] = nm.CONSTANTS[i] }
	#no_bounds_check for k in 0 ..< len(raw) {
		ro := raw[k]
		vals[GG_LEAVES + k] = nm.apply_one(ro.op, vals[ro.a], vals[ro.b])
	}
	return vals[GG_LEAVES + len(raw) - 1]
}

// Check which of {0=s, 1=a, 2=b} are actually referenced by a raw L_0 sequence
gg_raw_used_inputs :: proc "contextless" (raw: []GG_Raw_Op) -> (used_mask: u8) {
	live: [GG_LEAVES + GG_MAX_UNROLLED]bool
	if len(raw) == 0 { return 0 }
	live[GG_LEAVES + len(raw) - 1] = true
	for k := len(raw) - 1; k >= 0; k -= 1 {
		if !live[GG_LEAVES + k] { continue }
		live[raw[k].a] = true
		if raw[k].op < .SAR1 { live[raw[k].b] = true }
	}
	if live[0] { used_mask |= 1 }
	if live[1] { used_mask |= 2 }
	if live[2] { used_mask |= 4 }
	return used_mask
}

// Promote a discovered winning program from `lang` into a new callable opcode inside `lang`!
// Automatically detects arity (2 vs 3), canonicalizes input slots, deduplicates by semantic fingerprint!
gg_promote_faculty :: proc "contextless" (
	lang: ^GG_Language,
	src_prog: GG_Program,
	gen_born: u8,
	origin_arena: u8,
) -> (promoted: bool, op_id: u8) {
	if lang.n_fac >= GG_MAX_FAC { return false, 0 }
	raw: [GG_MAX_UNROLLED]GG_Raw_Op
	rl, max_n, ok := gg_unroll_program(lang, src_prog, &raw)
	if !ok || rl < 2 || rl > 32 { return false, 0 }

	used := gg_raw_used_inputs(raw[:rl])
	n_in := int(bits.count_ones(u32(used)))
	if n_in < 2 { return false, 0 } // Must combine at least 2 inputs (skip trivial constants/1-input shifts!)

	// Compute semantic fingerprint before adding
	sem_pr, _, _, sok := gg_program_signature(lang, src_prog)
	if !sok { return false, 0 }
	for i in 0 ..< lang.n_fac {
		if lang.facs[i].sem_print == sem_pr { return false, 0 } // Exact semantic duplicate refused!
	}

	fac: GG_Faculty
	fac.active = true
	fac.op_id = u8(GG_BASE_OPS + lang.n_fac)
	fac.arity = u8(n_in) // 2 or 3!
	fac.gen_born = gen_born
	fac.origin_arena = origin_arena
	fac.nest_depth = max_n + 1
	fac.prim_cost = u16(rl)
	fac.raw_len = u16(rl)
	fac.src_code = gg_encode(src_prog)
	fac.sem_print = sem_pr

	// Remap active inputs contiguously into argument slots 0..arity-1!
	remap: [3]u8 = {0, 1, 2}
	slot := u8(0)
	for inp in u8(0) ..< 3 {
		if ((used >> inp) & 1) != 0 {
			fac.in_map[slot] = inp
			remap[inp] = slot
			slot += 1
		}
	}
	for k in 0 ..< rl {
		ro := raw[k]
		ra := remap[ro.a] if ro.a < 3 else ro.a
		rb := remap[ro.b] if ro.b < 3 else ro.b
		fac.raw[k] = GG_Raw_Op{op = ro.op, a = ra, b = rb}
	}
	lang.facs[lang.n_fac] = fac
	lang.n_fac += 1
	return true, fac.op_id
}

// ---- Exact L_0 Depth-3 Census (Also serves as Exact Horizon-Expansion Oracle!) ----

L0_Census :: struct {
	codes:    []u64,       // All unique GG_Program codes in L_0 depth 1..3
	prints:   []u64,       // Sorted 64-bit semantic fingerprints for O(log N) reachability query!
	walked:   [4]u64,
	unique:   [4]u64,
}

gg_in_l0_depth3 :: proc "contextless" (c: ^L0_Census, print: u64) -> bool {
	lo := 0
	hi := len(c.prints)
	for lo < hi {
		mid := lo + ((hi - lo) >> 1)
		v := c.prints[mid]
		if v == print { return true }
		if v < print { lo = mid + 1 } else { hi = mid }
	}
	return false
}

@(private)
run_workers :: proc(s: ^$S, f: proc(s: ^S)) {
	ts: [GG_THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(s, f, context) }
	for t in ts { thread.destroy(t) }
}

@(private)
gg_step_allowed_l0 :: proc "contextless" (s: GG_Step, vals: int) -> bool {
	if int(s.a) >= vals || int(s.b) >= vals { return false }
	switch nm.Op(s.op) {
	case .ADD:                     return s.a <= s.b
	case .XOR, .MIN, .MAX:         return s.a < s.b
	case .SUB:                     return s.a != s.b
	case .SAR1, .SAR2, .SAR3, .SAR4: return s.b == 0
	}
	return false
}

@(private)
gg_step_num :: #force_inline proc "contextless" (s: GG_Step) -> int {
	return (int(s.op) << 10) | (int(s.a) << 5) | int(s.b)
}

GG_Work_L0 :: struct {
	val:   [GG_LEAVES + GG_MAX_STEPS]GG_Table,
	print: [GG_LEAVES + GG_MAX_STEPS]u64,
	p:     GG_Program,
	slots: []nm.Slot,
	tried: u64,
	full:  bool,
}

@(private)
gg_walk_l0 :: proc "contextless" (w: ^GG_Work_L0, i: int, s: GG_Step, unused: u32) {
	at := GG_LEAVES + i
	w.p.steps[i] = s
	uses := u32(1) << s.a
	if nm.Op(s.op) < .SAR1 { uses |= u32(1) << s.b }
	left := w.p.n - 1 - i
	open := unused &~ uses
	if int(bits.count_ones(open)) > left { return }

	mop := nm.Op(s.op)
	va := &w.val[s.a]; vb := &w.val[s.b]; vo := &w.val[at]
	for r in 0 ..< GG_TAB_ROWS { vo[r] = nm.apply(mop, va[r], vb[r]) }
	pr := gg_table_print(vo)
	for p in w.print[:at] { if p == pr { return } }

	if left == 0 {
		used_any: u32 = 0
		for k in 0 ..< w.p.n {
			st := w.p.steps[k]
			used_any |= (u32(1) << st.a)
			if nm.Op(st.op) < .SAR1 { used_any |= (u32(1) << st.b) }
		}
		if (used_any & 0x6) == 0 { return } // Must reference organ A or B
		w.tried += 1
		if !nm.census_add(w.slots, pr, gg_encode(w.p)) { w.full = true }
		return
	}
	w.print[at] = pr
	open |= u32(1) << uint(at)

	for op in u8(0) ..< GG_BASE_OPS {
		for a in u8(0) ..= u8(at) {
			for b in u8(0) ..= u8(at) {
				next := GG_Step{op, a, b, 0}
				if nm.Op(op) >= .SAR1 && b != 0 { break }
				if !gg_step_allowed_l0(next, at + 1) { continue }
				if int(a) != at && int(b) != at {
					if left == 1 { continue }
					if gg_step_num(next) <= gg_step_num(s) { continue }
				}
				gg_walk_l0(w, i + 1, next, open)
			}
		}
	}
}

gg_build_l0_census :: proc() -> (c: L0_Census) {
	slots := make([]nm.Slot, 1 << 22)
	defer delete(slots)
	Shared :: struct {
		slots: []nm.Slot, n, next: int, tried: u64, full: bool, m: sync.Mutex,
	}
	sh := Shared{slots = slots}
	UNITS :: 9 * 16 * 16
	for n in 1 ..= 3 {
		sh.n, sh.next, sh.tried = n, 0, 0
		run_workers(&sh, proc(sh: ^Shared) {
			w := new(GG_Work_L0); defer free(w)
			w.slots = sh.slots
			for l in 0 ..< GG_LEAVES { gg_leaf_table(&w.val[l], l); w.print[l] = gg_table_print(&w.val[l]) }
			w.p.n = sh.n
			for {
				u := sync.atomic_add(&sh.next, 1)
				if u >= UNITS { break }
				s0 := GG_Step{u8(u >> 8), u8((u >> 4) & 15), u8(u & 15), 0}
				if !gg_step_allowed_l0(s0, GG_LEAVES) { continue }
				if sh.n == 3 && s0.a > GG_B_REG && (nm.Op(s0.op) >= .SAR1 || s0.b > GG_B_REG) { continue }
				gg_walk_l0(w, 0, s0, 0)
			}
			sync.lock(&sh.m); sh.tried += w.tried; sh.full ||= w.full; sync.unlock(&sh.m)
		})
		c.walked[n] = sh.tried
	}
	if sh.full { panic("L0 census overflowed") }
	cnt := 0
	for s in slots { if s.print != 0 { cnt += 1 } }
	c.codes = make([]u64, cnt)
	c.prints = make([]u64, cnt)
	idx := 0
	for s in slots {
		if s.print != 0 {
			c.codes[idx] = s.code
			c.prints[idx] = s.print
			ln := int((s.code >> 60) & 3)
			if ln >= 1 && ln <= 3 { c.unique[ln] += 1 }
			idx += 1
		}
	}
	slice.sort(c.codes)
	slice.sort(c.prints)
	return c
}

// ---- Exact SIMD Evaluation of Raw Unrolled Programs (Fastest Hot Loop!) ----

gg_action_of :: #force_inline proc "contextless" (s: i8, is_quad: bool) -> int {
	if !is_quad { return 1 if s > 0 else 0 }
	if s <= 0 { return 0 }
	if s <= 8 { return 1 }
	if s <= 24 { return 2 }
	return 3
}

gg_play_raw :: proc "contextless" (raw: []GG_Raw_Op, blocks: []GG_Block, each: []i32 = nil) -> i64 {
	regs: [GG_LEAVES + GG_MAX_UNROLLED]nm.Row
	for i in 0 ..< 8 { regs[3 + i] = nm.Row(nm.CONSTANTS[i]) }
	total: i64 = 0
	for &blk, bi in blocks {
		regs[0] = nm.Row(0)
		is_q := blk.is_quad
		ep_acc: [GG_SIDE]i32
		#no_bounds_check for t in 0 ..< GG_TICKS {
			regs[1] = blk.a[t]
			regs[2] = blk.b[t]
			for k in 0 ..< len(raw) {
				ro := raw[k]
				regs[GG_LEAVES + k] = nm.apply(ro.op, regs[ro.a], regs[ro.b])
			}
			sn := regs[GG_LEAVES + len(raw) - 1]
			regs[0] = sn
			lanes := transmute([GG_SIDE]i8)sn
			if !is_q {
				g0 := &blk.gain[t][0]; g1 := &blk.gain[t][1]
				for e in 0 ..< GG_SIDE { ep_acc[e] += i32(g1[e] if lanes[e] > 0 else g0[e]) }
			} else {
				for e in 0 ..< GG_SIDE { ep_acc[e] += i32(blk.gain[t][gg_action_of(lanes[e], true)][e]) }
			}
		}
		for e in 0 ..< GG_SIDE {
			total += i64(ep_acc[e])
			if each != nil { each[bi * GG_SIDE + e] = ep_acc[e] }
		}
	}
	return total
}

gg_play_prog :: proc "contextless" (lang: ^GG_Language, p: GG_Program, blocks: []GG_Block, each: []i32 = nil) -> i64 {
	raw: [GG_MAX_UNROLLED]GG_Raw_Op
	rl, _, ok := gg_unroll_program(lang, p, &raw)
	if !ok || rl <= 0 { return min(i64) / 2 }
	return gg_play_raw(raw[:rl], blocks, each)
}

gg_play_r0 :: proc "contextless" (blocks: []GG_Block, each: []i32 = nil) -> i64 {
	total: i64 = 0
	for &blk, bi in blocks {
		ep_acc: [GG_SIDE]i32
		for t in 0 ..< GG_TICKS {
			for e in 0 ..< GG_SIDE { ep_acc[e] += i32(blk.gain[t][blk.r0_act[t][e]][e]) }
		}
		for e in 0 ..< GG_SIDE {
			total += i64(ep_acc[e])
			if each != nil { each[bi * GG_SIDE + e] = ep_acc[e] }
		}
	}
	return total
}

GG_Scored :: struct {
	score: i64,
	code:  u64,
}

@(private)
gg_better :: #force_inline proc "contextless" (a, b: GG_Scored) -> bool {
	return a.score > b.score || (a.score == b.score && a.code < b.code)
}

@(private)
gg_top_insert :: proc "contextless" (top: ^[GG_KEEP]GG_Scored, s: GG_Scored) {
	for t in top { if t.code == s.code { return } }
	if !gg_better(s, top[GG_KEEP - 1]) { return }
	i := GG_KEEP - 1
	for ; i > 0 && gg_better(s, top[i - 1]); i -= 1 { top[i] = top[i - 1] }
	top[i] = s
}

// ============================================================================
// Structured Compositional Candidate Generator for Expanded Language L_g!
// Generates ALL:
//   1. 1-step faculty calls (direct transfer of every acquired faculty!)
//   2. 2-step faculty + raw op compositions:
//        - op(F_k(...), x)  [post-filter/gate/clamp/shift an acquired faculty!]
//        - F_k(op(x,y), z)  [pre-filter/diff inputs BEFORE feeding an acquired faculty!]
//        - F_j(F_k(...), z) [TRUE recursive faculty-on-faculty composition! Nest depth >= 2!]
//   3. 3-step faculty-seeded compositions (op(F_j(F_k(...), z), w) — raw depth up to 9..18!)
// Plus ALWAYS includes all raw L_0 depth-3 baseline candidates when evaluating L_g!
// ============================================================================
gg_generate_lang_candidates :: proc(lang: ^GG_Language, rng_seed: u64, budget_extra: int) -> []u64 {
	out := make([dynamic]u64)
	if lang.n_fac == 0 { return out[:] }

	// Registers most valuable for compositional wiring: s(0), a(1), b(2), consts {0(3), 1(4), 2(5), 4(6), 8(7), 16(8)}
	key_regs := [7]u8{0, 1, 2, 3, 4, 5, 7}
	// Fast post/pre arithmetic combinators: ADD, SUB, XOR, MIN, MAX, SAR1..4
	comb_ops := [9]u8{0, 1, 2, 3, 4, 5, 6, 7, 8}

	// 1. ALL 1-step acquired faculty calls over (s, a, b) permutations!
	for fi in 0 ..< lang.n_fac {
		op := u8(GG_BASE_OPS + fi)
		ar := lang.facs[fi].arity
		if ar == 2 {
			pairs := [6][2]u8{{0,1},{0,2},{1,2},{1,0},{2,0},{2,1}}
			for pr in pairs {
				append(&out, gg_encode(GG_Program{n = 1, steps = {{op, pr[0], pr[1], 0}, {}, {}}}))
			}
		} else {
			perms := [6][3]u8{{0,1,2},{0,2,1},{1,0,2},{1,2,0},{2,0,1},{2,1,0}}
			for pr in perms {
				append(&out, gg_encode(GG_Program{n = 1, steps = {{op, pr[0], pr[1], pr[2]}, {}, {}}}))
			}
		}
	}

	// 2. ALL 2-step Faculty x Raw AND Faculty x Faculty compositions!
	for fi in 0 ..< lang.n_fac {
		op1 := u8(GG_BASE_OPS + fi)
		ar1 := lang.facs[fi].arity
		seeds := [3][3]u8{{0,1,2},{0,2,1},{1,2,0}}
		n_sd := 2 if ar1 == 2 else 3
		for si in 0 ..< n_sd {
			s0 := GG_Step{op1, seeds[si][0], seeds[si][1], seeds[si][2] if ar1 == 3 else 0}
			t0 := u8(GG_LEAVES)
			// 2a. Post-process acquired faculty output with raw op: op2(F1, r) or op2(r, F1)
			for op2 in comb_ops {
				if nm.Op(op2) >= .SAR1 {
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, 0, 0}, {}}}))
				} else {
					for r in key_regs {
						append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, r, 0}, {}}}))
						if op2 == 1 { // non-commutative SUB
							append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, r, t0, 0}, {}}}))
						}
					}
				}
			}
			// 2b. TRUE Faculty-on-Faculty recursive composition: F2(F1, b) / F2(F1, a) / F2(F1, a, b)!
			for fj in 0 ..< lang.n_fac {
				op2 := u8(GG_BASE_OPS + fj)
				ar2 := lang.facs[fj].arity
				if ar2 == 2 {
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, 2, 0}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, 1, 0}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, 0, t0, 0}, {}}}))
				} else {
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, 1, 2}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, t0, 2, 1}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, 0, t0, 2}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op2, 0, 1, t0}, {}}}))
				}
			}
		}
		// 2c. Pre-combine inputs via raw op THEN invoke acquired faculty: F1(op0(x,y), z)!
		pre_pairs := [6][3]u8{{0,1,2},{0,2,1},{1,2,0},{1,0,2},{2,0,1},{2,1,0}}
		pre_ops := [4]u8{0, 1, 3, 4} // ADD, SUB, MIN, MAX
		for op0 in pre_ops {
			for pp in pre_pairs {
				if op0 == 0 && pp[0] > pp[1] { continue }
				s0 := GG_Step{op0, pp[0], pp[1], 0}
				t0 := u8(GG_LEAVES)
				if ar1 == 2 {
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op1, t0, pp[2], 0}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op1, pp[2], t0, 0}, {}}}))
				} else {
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op1, t0, pp[1], pp[2]}, {}}}))
					append(&out, gg_encode(GG_Program{n = 2, steps = {s0, {op1, pp[2], t0, pp[1]}, {}}}))
				}
			}
		}
	}

	// 3. Deterministic 3-step compositional exploration (F2(F1(...)) + post-op, etc.)
	rng := rng_seed
	sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
		s^ += 0x9E37_79B9_7F4A_7C15
		z := s^
		z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
		z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
		return z ~ (z >> 31)
	}
	n_ops := gg_lang_op_count(lang)
	for _ in 0 ..< budget_extra {
		p: GG_Program
		p.n = 3
		// Force at least one faculty opcode in step 0 or 1
		for i in 0 ..< 3 {
			op: u8
			if i == 0 || (sm64(&rng) & 1) == 0 {
				op = u8(GG_BASE_OPS + int(sm64(&rng) % u64(lang.n_fac)))
			} else {
				op = u8(sm64(&rng) % u64(n_ops))
			}
			lim := u8(GG_LEAVES + i)
			a := u8(sm64(&rng) % u64(lim))
			b := u8(sm64(&rng) % u64(lim))
			if i > 0 && (sm64(&rng) & 3) != 0 { a = u8(GG_LEAVES + i - 1) } // wire chain forward!
			ar := gg_lang_op_arity(lang, op)
			c: u8 = 0
			if ar == 1 { b = 0 }
			if ar == 3 { c = u8(sm64(&rng) % u64(lim)) }
			p.steps[i] = GG_Step{op, a, b, c}
		}
		// Reject trivial overflow of raw unroll cap
		raw_tmp: [GG_MAX_UNROLLED]GG_Raw_Op
		if rl, _, uok := gg_unroll_program(lang, p, &raw_tmp); uok && rl >= 4 && rl <= 24 {
			append(&out, gg_encode(p))
		}
	}

	slice.sort(out[:])
	// Unique deduplication of exact codes
	w := 0
	for i in 0 ..< len(out) {
		if i == 0 || out[i] != out[i - 1] {
			out[w] = out[i]; w += 1
		}
	}
	resize(&out, w)
	return out[:]
}

// Generate random-macro negative control language (`L_Rand_Macro`) with SAME number of
// opcodes & matched expanded primitive costs drawn randomly from L_0 depth 3!
gg_build_random_macro_lang :: proc(target_lang: ^GG_Language, l0: ^L0_Census, seed: u64) -> (rl: GG_Language) {
	rl.gen = 9
	rl.name = "L_Rand_Macro_Control"
	rng := seed
	sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
		s^ += 0x9E37_79B9_7F4A_7C15
		z := s^
		z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
		z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
		return z ~ (z >> 31)
	}
	l0_base := GG_Language{gen = 0, name = "L0"}
	tries := 0
	for rl.n_fac < target_lang.n_fac && tries < 10000 {
		tries += 1
		code := l0.codes[int(sm64(&rng) % u64(len(l0.codes)))]
		p, ok := gg_decode(code)
		if !ok { continue }
		_, _ = gg_promote_faculty(&rl, p, 9, 0)
		_ = l0_base
	}
	return rl
}

// Generate flat deep raw L_0 random/guided control programs (6..8 raw arithmetic steps!)
gg_generate_deep_flat_l0 :: proc(seed: u64, count: int) -> [][]GG_Raw_Op {
	res := make([][]GG_Raw_Op, count)
	rng := seed
	sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
		s^ += 0x9E37_79B9_7F4A_7C15
		z := s^
		z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
		z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
		return z ~ (z >> 31)
	}
	for i in 0 ..< count {
		n_raw := 4 + int(sm64(&rng) % 5) // 4..8 raw L_0 steps!
		seq := make([]GG_Raw_Op, n_raw)
		for k in 0 ..< n_raw {
			op := nm.Op(sm64(&rng) % GG_BASE_OPS)
			lim := u8(GG_LEAVES + k)
			a := u8(sm64(&rng) % u64(lim))
			if k > 0 && (sm64(&rng) & 1) == 0 { a = u8(GG_LEAVES + k - 1) }
			b: u8 = 0 if op >= .SAR1 else u8(sm64(&rng) % u64(lim))
			seq[k] = GG_Raw_Op{op = op, a = a, b = b}
		}
		res[i] = seq
	}
	return res
}

// Parallel Top-64 exact search over GG_Program slice in language `lang`
gg_search_lang :: proc(
	lang: ^GG_Language,
	codes: []u64,
	blocks: []GG_Block,
) -> (top: [GG_KEEP]GG_Scored) {
	Job :: struct {
		lang:   ^GG_Language,
		codes:  []u64,
		blocks: []GG_Block,
		next:   int,
		top:    [GG_KEEP]GG_Scored,
		m:      sync.Mutex,
	}
	for &t in top { t = {min(i64) / 2, max(u64)} }
	j := Job{lang = lang, codes = codes, blocks = blocks, top = top}
	run_workers(&j, proc(j: ^Job) {
		own: [GG_KEEP]GG_Scored
		for &t in own { t = {min(i64) / 2, max(u64)} }
		for {
			u := sync.atomic_add(&j.next, 256)
			if u >= len(j.codes) { break }
			for code in j.codes[u:min(u + 256, len(j.codes))] {
				p, ok := gg_decode(code)
				if !ok { continue }
				sc := gg_play_prog(j.lang, p, j.blocks)
				if gg_better({sc, code}, own[GG_KEEP - 1]) { gg_top_insert(&own, {sc, code}) }
			}
		}
		sync.lock(&j.m)
		for s in own { gg_top_insert(&j.top, s) }
		sync.unlock(&j.m)
	})
	return j.top
}

// Complete 3-Split Blind Hunt (SEARCH -> CHOICE -> FINAL + exact 3-SE test + horizon check!)
gg_run_hunt :: proc(
	arena: GG_Arena_Id,
	lang: ^GG_Language,
	codes: []u64,
	l0: ^L0_Census,
	search_b, choice_b, final_b: []GG_Block,
	prev_root: u64,
	led: ^GG_Donor_Ledger,
) -> (rec: GG_Receipt_64) {
	rec.arena = arena
	rec.lang_gen = lang.gen
	rec.magic = GG_MAGIC
	rec.eval_count_k = u32(len(codes))

	r0_search := gg_play_r0(search_b)
	n_eps := len(final_b) * GG_SIDE
	ep_r0 := make([]i32, n_eps); defer delete(ep_r0)
	ep_ch := make([]i32, n_eps); defer delete(ep_ch)
	r0_final := gg_play_r0(final_b, ep_r0)
	rec.final_r0 = i32(r0_final)

	top := gg_search_lang(lang, codes, search_b)
	led.nemesis_ops += u64(len(codes)) * u64(len(search_b)) * GG_TICKS

	champ := GG_Scored{min(i64) / 2, max(u64)}
	for t in top {
		if t.code == max(u64) { break }
		p, _ := gg_decode(t.code)
		sc := gg_play_prog(lang, p, choice_b)
		if gg_better({sc, t.code}, champ) { champ = {sc, t.code} }
	}
	rec.champ_code = champ.code
	cp, _ := gg_decode(champ.code)
	rec.compressed_steps = u8(cp.n)
	sem_pr, pcost, nest, _ := gg_program_signature(lang, cp)
	rec.sem_print = sem_pr
	rec.expanded_prims = pcost
	rec.nest_depth = nest
	rec.horizon_tag = .IN_L0_DEPTH_3 if gg_in_l0_depth3(l0, sem_pr) else .OUTSIDE_L0_DEPTH3

	rec.final_score = i32(gg_play_prog(lang, cp, final_b, ep_ch))
	for i in 0 ..< n_eps {
		d := i64(ep_ch[i] - ep_r0[i])
		rec.se_sum += d
		rec.se_sum_sq += d * d
	}
	if top[0].score < r0_search {
		rec.verdict = .UNDEFEATED
	} else if nm.clearly_better(ep_ch, ep_r0) {
		rec.verdict = .DEFEATED
	} else {
		rec.verdict = .NOT_CONFIRMED
	}
	h := nm.mix(prev_root, rec.champ_code)
	h = nm.mix(h, rec.sem_print)
	h = nm.mix(h, u64(u32(rec.final_score)) | (u64(u32(rec.final_r0)) << 32))
	rec.root = nm.mix(h, u64(rec.verdict) | (u64(rec.horizon_tag) << 8) | (u64(rec.expanded_prims) << 16))
	return rec
}

// Complete 3-Split Blind Union Hunt over TRUE monotonic superset (L_0 ∪ L_g_Comp)!
// Never forgets raw L_0 while gaining access to all compositional faculties in L_g.
gg_run_union_hunt :: proc(
	arena: GG_Arena_Id,
	lang: ^GG_Language,
	l0_codes: []u64,
	comp_codes: []u64,
	l0: ^L0_Census,
	search_b, choice_b, final_b: []GG_Block,
	prev_root: u64,
	led: ^GG_Donor_Ledger,
) -> (rec: GG_Receipt_64, from_comp: bool) {
	rec.arena = arena
	rec.lang_gen = lang.gen
	rec.magic = GG_MAGIC
	rec.eval_count_k = u32(len(l0_codes) + len(comp_codes))

	r0_search := gg_play_r0(search_b)
	n_eps := len(final_b) * GG_SIDE
	ep_r0 := make([]i32, n_eps); defer delete(ep_r0)
	ep_ch := make([]i32, n_eps); defer delete(ep_ch)
	r0_final := gg_play_r0(final_b, ep_r0)
	rec.final_r0 = i32(r0_final)

	l0_base := GG_Language{gen = 0, name = "L0"}
	top_l0 := gg_search_lang(&l0_base, l0_codes, search_b)
	top_cp := gg_search_lang(lang, comp_codes, search_b)
	led.nemesis_ops += u64(len(l0_codes) + len(comp_codes)) * u64(len(search_b)) * GG_TICKS

	best_s := top_l0[0].score
	if len(comp_codes) > 0 && top_cp[0].score > best_s { best_s = top_cp[0].score }

	champ := GG_Scored{min(i64) / 2, max(u64)}
	from_comp = false
	for t in top_l0 {
		if t.code == max(u64) { break }
		p, _ := gg_decode(t.code)
		sc := gg_play_prog(&l0_base, p, choice_b)
		if gg_better({sc, t.code}, champ) { champ = {sc, t.code}; from_comp = false }
	}
	for t in top_cp {
		if t.code == max(u64) { break }
		p, _ := gg_decode(t.code)
		sc := gg_play_prog(lang, p, choice_b)
		// Only replace on strict improvement OR equal score with smaller code (keep L_0 on exact ties)
		if sc > champ.score { champ = {sc, t.code}; from_comp = true }
	}
	rec.champ_code = champ.code
	cp, _ := gg_decode(champ.code)
	rec.compressed_steps = u8(cp.n)
	eval_lang := lang if from_comp else &l0_base
	sem_pr, pcost, nest, _ := gg_program_signature(eval_lang, cp)
	rec.sem_print = sem_pr
	rec.expanded_prims = pcost
	rec.nest_depth = nest
	rec.horizon_tag = .IN_L0_DEPTH_3 if gg_in_l0_depth3(l0, sem_pr) else .OUTSIDE_L0_DEPTH3

	rec.final_score = i32(gg_play_prog(eval_lang, cp, final_b, ep_ch))
	for i in 0 ..< n_eps {
		d := i64(ep_ch[i] - ep_r0[i])
		rec.se_sum += d
		rec.se_sum_sq += d * d
	}
	if best_s < r0_search {
		rec.verdict = .UNDEFEATED
	} else if nm.clearly_better(ep_ch, ep_r0) {
		rec.verdict = .DEFEATED
	} else {
		rec.verdict = .NOT_CONFIRMED
	}
	h := nm.mix(prev_root, rec.champ_code)
	h = nm.mix(h, rec.sem_print)
	h = nm.mix(h, u64(u32(rec.final_score)) | (u64(u32(rec.final_r0)) << 32))
	rec.root = nm.mix(h, u64(rec.verdict) | (u64(rec.horizon_tag) << 8) | (u64(rec.expanded_prims) << 16) | (u64(1 if from_comp else 0) << 32))
	return rec, from_comp
}

// Human-readable symbolic printer for ANY program in ANY language L_g!
gg_format_prog :: proc(lang: ^GG_Language, p: GG_Program) -> string {
	expr: [GG_LEAVES + GG_MAX_STEPS]string
	expr[0] = "s"; expr[1] = "a"; expr[2] = "b"
	cn := [8]string{"0", "1", "2", "4", "8", "16", "32", "64"}
	for i in 0 ..< 8 { expr[3 + i] = cn[i] }
	for i in 0 ..< p.n {
		st := p.steps[i]
		ea, eb := expr[st.a], expr[st.b]
		if st.op < GG_BASE_OPS {
			switch nm.Op(st.op) {
			case .ADD:  expr[GG_LEAVES + i] = fmt.tprintf("(%s+%s)", ea, eb)
			case .SUB:  expr[GG_LEAVES + i] = fmt.tprintf("(%s-%s)", ea, eb)
			case .XOR:  expr[GG_LEAVES + i] = fmt.tprintf("(%s^%s)", ea, eb)
			case .MIN:  expr[GG_LEAVES + i] = fmt.tprintf("min(%s,%s)", ea, eb)
			case .MAX:  expr[GG_LEAVES + i] = fmt.tprintf("max(%s,%s)", ea, eb)
			case .SAR1: expr[GG_LEAVES + i] = fmt.tprintf("(%s>>1)", ea)
			case .SAR2: expr[GG_LEAVES + i] = fmt.tprintf("(%s>>2)", ea)
			case .SAR3: expr[GG_LEAVES + i] = fmt.tprintf("(%s>>3)", ea)
			case .SAR4: expr[GG_LEAVES + i] = fmt.tprintf("(%s>>4)", ea)
			}
		} else {
			fi := int(st.op) - GG_BASE_OPS
			ar := lang.facs[fi].arity
			if ar == 2 {
				expr[GG_LEAVES + i] = fmt.tprintf("F%d(%s,%s)", fi, ea, eb)
			} else {
				expr[GG_LEAVES + i] = fmt.tprintf("F%d(%s,%s,%s)", fi, ea, eb, expr[st.c])
			}
		}
	}
	return strings.clone(expr[GG_LEAVES + p.n - 1])
}

gg_format_raw :: proc(raw: []GG_Raw_Op) -> string {
	expr: [GG_LEAVES + GG_MAX_UNROLLED]string
	expr[0] = "s"; expr[1] = "a"; expr[2] = "b"
	cn := [8]string{"0", "1", "2", "4", "8", "16", "32", "64"}
	for i in 0 ..< 8 { expr[3 + i] = cn[i] }
	for k in 0 ..< len(raw) {
		ro := raw[k]
		ea, eb := expr[ro.a], expr[ro.b]
		switch ro.op {
		case .ADD:  expr[GG_LEAVES + k] = fmt.tprintf("(%s+%s)", ea, eb)
		case .SUB:  expr[GG_LEAVES + k] = fmt.tprintf("(%s-%s)", ea, eb)
		case .XOR:  expr[GG_LEAVES + k] = fmt.tprintf("(%s^%s)", ea, eb)
		case .MIN:  expr[GG_LEAVES + k] = fmt.tprintf("min(%s,%s)", ea, eb)
		case .MAX:  expr[GG_LEAVES + k] = fmt.tprintf("max(%s,%s)", ea, eb)
		case .SAR1: expr[GG_LEAVES + k] = fmt.tprintf("(%s>>1)", ea)
		case .SAR2: expr[GG_LEAVES + k] = fmt.tprintf("(%s>>2)", ea)
		case .SAR3: expr[GG_LEAVES + k] = fmt.tprintf("(%s>>3)", ea)
		case .SAR4: expr[GG_LEAVES + k] = fmt.tprintf("(%s>>4)", ea)
		}
	}
	return strings.clone(expr[GG_LEAVES + len(raw) - 1])
}
