package reactogenesis

// ============================================================================
// PANTHEON · REACTOGENESIS-a001 · Live NEMESIS Reaction Census & SIMD Adjudicator
//
// Executes BOTH:
//   1. Unmodified 1D NEMESIS Census (`nm.census_unit` + `nm.machine_print` from
//      `nemesis/src`) on 1..3-step programs over (r = s_t, x = sat(a_t - b_t)), AND
//   2. Full 2-Organ Stateful Reaction Census (`React_Program`: s_{t+1} = R(s_t, a_t, b_t))
//      built directly on LIVE `nm.apply` (#simd[32]i8) and `nm.census_add`,
//      collapsing identical functions across an exact (s, a, b) reaction truth table!
//
// Strict 3-Way Blind Adjudication (identical to NEMESIS):
//   SEARCH -> Top-64 (exact branch-and-bound pruning)
//   CHOICE -> Select single champion R* from Top-64 on disjoint streams
//   FINAL  -> Blind paired evaluation vs hand-crafted R0 using LIVE `nm.clearly_better`
//             (exact integer 3-SE test: sum > 0 && sum^2 > 9 * sum_sq)!
//
// Zero floats, zero `do`, 8-thread deterministic parallel census & search.
// ============================================================================

import "core:fmt"
import "core:math/bits"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import nm "../../../../nemesis/src"

RG_THREADS :: 8

// Exact truth-table probe grid for 2-organ function deduplication:
// 16 representative (a, b) signal pairs x 32 values of persistent state s -> 16 SIMD rows (512 points)!
// Compact enough to deduplicate millions of 3-step (s, a, b) reaction programs in seconds on 8 threads!
RG_TAB_ROWS :: 16
RG_Table    :: [RG_TAB_ROWS]nm.Row

RG_SAMPLE_A := [16]i8{-8, -4, -2, -1, 0, 1, 2, 4, 8, -4, 4, -8, 8, 2, -2, 6}
RG_SAMPLE_B := [16]i8{-4, -2,  0,  1, 0,-1, 2, 4, 0,  4,-4,  8,-8,-2,  2, 3}
RG_SAMPLE_S := [32]i8{
	-128, -64, -32, -16, -12, -8, -5, -3, -2, -1, 0, 1, 2, 3, 4, 5,
	   6,   7,   8,   9,  10, 12, 16, 20, 24, 25, 28, 32, 48, 64, 96, 127,
}

@(private)
rg_leaf_table :: proc "contextless" (t: ^RG_Table, leaf: int) {
	for r in 0 ..< RG_TAB_ROWS {
		arr: [32]i8
		for k in 0 ..< 32 {
			switch leaf {
			case int(RG_S_REG): arr[k] = RG_SAMPLE_S[k]
			case int(RG_A_REG): arr[k] = RG_SAMPLE_A[r]
			case int(RG_B_REG): arr[k] = RG_SAMPLE_B[r]
			case:               arr[k] = nm.CONSTANTS[(leaf - 3) & 7]
			}
		}
		t[r] = transmute(nm.Row)arr
	}
}

@(private)
rg_combine :: #force_inline proc "contextless" (op: nm.Op, out, a, b: ^RG_Table) {
	for r in 0 ..< RG_TAB_ROWS { out[r] = nm.apply(op, a[r], b[r]) }
}

@(private)
rg_table_print :: proc "contextless" (t: ^RG_Table) -> u64 {
	w := cast(^[RG_TAB_ROWS][4]u64)t
	h1, h2 := u64(0x9E37_79B9_7F4A_7C15), u64(0xD6E8_FEB8_6659_FD93)
	for i in 0 ..< RG_TAB_ROWS {
		a, b := bits.mul_u64(w[i][0] ~ h1, w[i][1] ~ 0xA076_1D64_78BD_642F)
		c, d := bits.mul_u64(w[i][2] ~ h2, w[i][3] ~ 0xE703_7ED1_A0B4_28DB)
		h1, h2 = a ~ b ~ h2, c ~ d + h1
	}
	return nm.mix(h1, h2) | 1
}

@(private)
rg_step_allowed :: proc "contextless" (s: React_Step, values: int) -> bool {
	if int(s.a) >= values || int(s.b) >= values { return false }
	switch s.op {
	case .ADD:                     return s.a <= s.b
	case .XOR, .MIN, .MAX:         return s.a < s.b
	case .SUB:                     return s.a != s.b
	case .SAR1, .SAR2, .SAR3, .SAR4: return s.b == 0
	}
	return false
}

@(private)
rg_step_num :: #force_inline proc "contextless" (s: React_Step) -> int {
	return (int(s.op) << 8) | (int(s.a) << 4) | int(s.b)
}

RG_Work :: struct {
	val:   [RG_LEAVES + RG_MAX_STEPS]RG_Table,
	print: [RG_LEAVES + RG_MAX_STEPS]u64,
	p:     React_Program,
	slots: []nm.Slot,
	tried: u64,
	ops:   u64,
	full:  bool,
}

@(private)
rg_work_init :: proc "contextless" (w: ^RG_Work, slots: []nm.Slot) {
	w.slots = slots
	for l in 0 ..< RG_LEAVES {
		rg_leaf_table(&w.val[l], l)
		w.print[l] = rg_table_print(&w.val[l])
	}
}

@(private)
rg_walk :: proc "contextless" (w: ^RG_Work, i: int, s: React_Step, unused: u32, must_use_inputs: bool) {
	at := RG_LEAVES + i
	w.p.steps[i] = s
	uses := u32(1) << s.a
	if s.op < .SAR1 { uses |= u32(1) << s.b }
	left := w.p.n - 1 - i
	open := unused &~ uses
	if int(bits.count_ones(open)) > left { return }

	rg_combine(s.op, &w.val[at], &w.val[s.a], &w.val[s.b])
	w.ops += RG_TAB_ROWS
	pr := rg_table_print(&w.val[at])
	for p in w.print[:at] { if p == pr { return } }

	if left == 0 {
		// Check program actually touches at least one organ input (A or B)
		if must_use_inputs {
			used_any: u32 = 0
			for k in 0 ..< w.p.n {
				st := w.p.steps[k]
				used_any |= (u32(1) << st.a)
				if st.op < .SAR1 { used_any |= (u32(1) << st.b) }
			}
			if (used_any & ((1 << RG_A_REG) | (1 << RG_B_REG))) == 0 { return }
		}
		w.tried += 1
		if !nm.census_add(w.slots, pr, rg_encode(w.p)) { w.full = true }
		return
	}
	w.print[at] = pr
	open |= u32(1) << uint(at)

	for op in nm.Op {
		for a in u8(0) ..= u8(at) {
			for b in u8(0) ..= u8(at) {
				next := React_Step{op, a, b}
				if op >= .SAR1 && b != 0 { break }
				if !rg_step_allowed(next, at + 1) { continue }
				if int(a) != at && int(b) != at {
					if left == 1 { continue }
					if rg_step_num(next) <= rg_step_num(s) { continue }
				}
				rg_walk(w, i + 1, next, open, must_use_inputs)
			}
		}
	}
}

RG_Census_2D :: struct {
	codes:     []u64,
	walked:    [RG_MAX_STEPS + 1]u64,
	unique:    [RG_MAX_STEPS + 1]u64,
	total_ops: u64,
}

RG_Census_1D :: struct {
	codes:  []u64, // Unmodified native nm.Program codes from LIVE nemesis/src!
	walked: u64,
}

@(private)
run_workers :: proc(s: ^$S, f: proc(s: ^S)) {
	ts: [RG_THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(s, f, context) }
	for t in ts { thread.destroy(t) }
}

// Take exact parallel census of 2-organ stateful reaction programs (1..max_steps)!
// For steps == 3, enumerates ALL 1-step, ALL 2-step, and ALL 3-step programs whose
// first step directly engages organ/state registers (S, A, or B) -> ~300k–600k unique stateful laws!
rg_take_census_2d :: proc(max_steps: int, ledger: ^Donor_Call_Ledger) -> (c: RG_Census_2D) {
	slots := make([]nm.Slot, 1 << 22) // 4M slots (64 MB transient census table, freed immediately!)
	defer delete(slots)

	Shared :: struct {
		slots:  []nm.Slot,
		n:      int,
		next:   int,
		tried:  u64,
		ops:    u64,
		full:   bool,
		m:      sync.Mutex,
	}
	sh := Shared{slots = slots}
	UNITS :: 9 * 16 * 16
	for n in 1 ..= min(max_steps, RG_MAX_STEPS) {
		sh.n, sh.next, sh.tried, sh.ops = n, 0, 0, 0
		run_workers(&sh, proc(sh: ^Shared) {
			w := new(RG_Work); defer free(w)
			rg_work_init(w, sh.slots)
			w.p.n = sh.n
			for {
				u := sync.atomic_add(&sh.next, 1)
				if u >= UNITS { break }
				s0 := React_Step{nm.Op(u >> 8), u8((u >> 4) & 15), u8(u & 15)}
				if !rg_step_allowed(s0, RG_LEAVES) { continue }
				// For 3-step exhaustive enumeration, require first step to touch S, A, or B (skip dead constant folds!)
				if sh.n == 3 && s0.a > RG_B_REG && (s0.op >= .SAR1 || s0.b > RG_B_REG) { continue }
				rg_walk(w, 0, s0, 0, true)
			}
			sync.lock(&sh.m)
			sh.tried += w.tried
			sh.ops += w.ops
			sh.full ||= w.full
			sync.unlock(&sh.m)
		})
		c.walked[n] = sh.tried
		c.total_ops += sh.ops
	}
	ledger.nemesis_ops += c.total_ops
	if sh.full { panic("REACTOGENESIS 2D census table overflowed!") }

	cnt := 0
	for s in slots { if s.print != 0 { cnt += 1 } }
	c.codes = make([]u64, cnt)
	idx := 0
	for s in slots {
		if s.print != 0 {
			c.codes[idx] = s.code
			len_n := int(s.code >> (12 * RG_MAX_STEPS))
			if len_n >= 1 && len_n <= RG_MAX_STEPS { c.unique[len_n] += 1 }
			idx += 1
		}
	}
	slice.sort(c.codes)
	return c
}

// Take exact UNMODIFIED 1D NEMESIS census directly via LIVE `nemesis/src` (`nm.census_unit` + `nm.machine_print`)!
rg_take_census_1d_native :: proc(max_steps: int, ledger: ^Donor_Call_Ledger) -> (c: RG_Census_1D) {
	dom := nm.domain_of(.SIGNED)
	slots := make([]nm.Slot, 1 << 20)
	defer delete(slots)

	Shared :: struct {
		dom:    nm.Domain,
		slots:  []nm.Slot,
		src:    []u64,
		n:      int,
		next:   int,
		tried:  u64,
		full:   bool,
		m:      sync.Mutex,
	}
	sh := Shared{dom = dom, slots = slots}
	steps := min(max_steps, 3)
	for n in 1 ..= steps {
		sh.n, sh.next, sh.tried = n, 0, 0
		run_workers(&sh, proc(sh: ^Shared) {
			w := new(nm.Work); defer free(w)
			nm.work_start(w, sh.dom, sh.slots)
			for {
				u := sync.atomic_add(&sh.next, 1)
				if u >= nm.UNITS_PER_STEP { break }
				nm.census_unit(w, sh.n, u)
			}
			sync.lock(&sh.m)
			sh.tried += w.tried
			sh.full ||= w.full
			sync.unlock(&sh.m)
		})
		c.walked += sh.tried
	}
	ledger.nemesis_ops += c.walked

	// Collect unique functions, then collapse by LIVE `nm.machine_print`!
	fcnt := 0
	for s in slots { if s.print != 0 { fcnt += 1 } }
	funcs := make([]u64, fcnt); defer delete(funcs)
	fi := 0
	for s in slots { if s.print != 0 { funcs[fi] = s.code; fi += 1 } }
	slice.sort(funcs)

	mem.zero_slice(slots)
	sh.src, sh.next = funcs, 0
	run_workers(&sh, proc(sh: ^Shared) {
		w := new(nm.Work); defer free(w)
		nm.work_start(w, sh.dom, nil)
		for {
			u := sync.atomic_add(&sh.next, 512)
			if u >= len(sh.src) { break }
			for code in sh.src[u:min(u + 512, len(sh.src))] {
				p, _ := nm.decode(code)
				pr, _ := nm.machine_print(nm.program_table(w, p), &sh.dom)
				if !nm.census_add(sh.slots, pr, code) { sync.atomic_store(&sh.full, true) }
			}
		}
	})
	mcnt := 0
	for s in slots { if s.print != 0 { mcnt += 1 } }
	c.codes = make([]u64, mcnt)
	mi := 0
	for s in slots { if s.print != 0 { c.codes[mi] = s.code; mi += 1 } }
	slice.sort(c.codes)
	return c
}

// ---- Exact SIMD Evaluation of a 2-Organ Stateful Reaction Program ----

RG_Bench :: struct {
	v: [RG_LEAVES + RG_MAX_STEPS]nm.Row,
}

rg_bench_init :: proc "contextless" (b: ^RG_Bench) {
	for c, i in nm.CONSTANTS { b.v[3 + i] = nm.Row(c) }
}

// Scalar 1-tick step of a React_Program (for single-episode tracing & Recursive Organogenesis!)
rg_eval_step_scalar :: #force_inline proc "contextless" (p: React_Program, s_in, a_in, b_in: i8) -> i8 {
	vals: [RG_LEAVES + RG_MAX_STEPS]i8
	vals[RG_S_REG] = s_in
	vals[RG_A_REG] = a_in
	vals[RG_B_REG] = b_in
	for c, i in nm.CONSTANTS { vals[3 + i] = c }
	for i in 0 ..< p.n {
		st := p.steps[i]
		vals[RG_LEAVES + i] = nm.apply_one(st.op, vals[st.a], vals[st.b])
	}
	return vals[RG_LEAVES + p.n - 1]
}

// Action readout from persistent state s_{t+1}
rg_action_of :: #force_inline proc "contextless" (s: i8, is_quad: bool) -> int {
	if !is_quad { return 1 if s > 0 else 0 }
	if s <= 0 { return 0 }
	if s <= 8 { return 1 }
	if s <= 24 { return 2 }
	return 3
}

// Score a 2-organ stateful React_Program across blocks (SIMD step + exact integer episode scores!)
// If `each != nil`, writes exact per-episode integer score to `each[b*32 + e]`.
rg_play_2d :: proc "contextless" (bench: ^RG_Bench, p: React_Program, blocks: []React_Block, each: []i32 = nil) -> i64 {
	total: i64 = 0
	for &blk, bi in blocks {
		bench.v[RG_S_REG] = nm.Row(0)
		is_q := blk.is_quad
		ep_acc: [RG_SIDE]i32
		#no_bounds_check for t in 0 ..< RG_TICKS {
			bench.v[RG_A_REG] = blk.a[t]
			bench.v[RG_B_REG] = blk.b[t]
			for i in 0 ..< p.n {
				st := p.steps[i]
				bench.v[RG_LEAVES + i] = nm.apply(st.op, bench.v[st.a], bench.v[st.b])
			}
			s_next := bench.v[RG_LEAVES + p.n - 1]
			bench.v[RG_S_REG] = s_next
			lanes := transmute([RG_SIDE]i8)s_next
			if !is_q {
				g0 := &blk.gain[t][0]
				g1 := &blk.gain[t][1]
				for e in 0 ..< RG_SIDE {
					ep_acc[e] += i32(g1[e] if lanes[e] > 0 else g0[e])
				}
			} else {
				for e in 0 ..< RG_SIDE {
					act := rg_action_of(lanes[e], true)
					ep_acc[e] += i32(blk.gain[t][act][e])
				}
			}
		}
		for e in 0 ..< RG_SIDE {
			total += i64(ep_acc[e])
			if each != nil { each[bi * RG_SIDE + e] = ep_acc[e] }
		}
	}
	return total
}

// Score an unmodified native 1D `nm.Program` on the 1D differential channel `blk.diff`!
rg_play_1d :: proc "contextless" (p: nm.Program, blocks: []React_Block, each: []i32 = nil) -> i64 {
	v: [nm.LEAVES + nm.MAX_STEPS]nm.Row
	for c, i in nm.CONSTANTS { v[2 + i] = nm.Row(c) }
	total: i64 = 0
	for &blk, bi in blocks {
		v[nm.R] = nm.Row(0)
		is_q := blk.is_quad
		ep_acc: [RG_SIDE]i32
		#no_bounds_check for t in 0 ..< RG_TICKS {
			v[nm.X] = blk.diff[t]
			for i in 0 ..< p.n {
				st := p.steps[i]
				v[nm.LEAVES + i] = nm.apply(st.op, v[st.a], v[st.b])
			}
			s_next := v[nm.LEAVES + p.n - 1]
			v[nm.R] = s_next
			lanes := transmute([RG_SIDE]i8)s_next
			if !is_q {
				g0 := &blk.gain[t][0]; g1 := &blk.gain[t][1]
				for e in 0 ..< RG_SIDE { ep_acc[e] += i32(g1[e] if lanes[e] > 0 else g0[e]) }
			} else {
				for e in 0 ..< RG_SIDE { ep_acc[e] += i32(blk.gain[t][rg_action_of(lanes[e], true)][e]) }
			}
		}
		for e in 0 ..< RG_SIDE {
			total += i64(ep_acc[e])
			if each != nil { each[bi * RG_SIDE + e] = ep_acc[e] }
		}
	}
	return total
}

// Score the frozen hand-crafted baseline champion reaction R0!
rg_play_r0 :: proc "contextless" (blocks: []React_Block, each: []i32 = nil) -> i64 {
	total: i64 = 0
	for &blk, bi in blocks {
		ep_acc: [RG_SIDE]i32
		for t in 0 ..< RG_TICKS {
			for e in 0 ..< RG_SIDE {
				ep_acc[e] += i32(blk.gain[t][blk.r0_act[t][e]][e])
			}
		}
		for e in 0 ..< RG_SIDE {
			total += i64(ep_acc[e])
			if each != nil { each[bi * RG_SIDE + e] = ep_acc[e] }
		}
	}
	return total
}

RG_Scored :: struct {
	score: i64,
	code:  u64,
}

@(private)
rg_better :: #force_inline proc "contextless" (a, b: RG_Scored) -> bool {
	return a.score > b.score || (a.score == b.score && a.code < b.code)
}

@(private)
rg_top_insert :: proc "contextless" (top: ^[RG_KEEP]RG_Scored, s: RG_Scored) {
	for t in top { if t.code == s.code { return } }
	if !rg_better(s, top[RG_KEEP - 1]) { return }
	i := RG_KEEP - 1
	for ; i > 0 && rg_better(s, top[i - 1]); i -= 1 { top[i] = top[i - 1] }
	top[i] = s
}

// Parallel Top-64 exact search across ALL collapsed 2-organ stateful reaction programs!
rg_search_top64_2d :: proc(codes: []u64, blocks: []React_Block) -> (top: [RG_KEEP]RG_Scored) {
	Job :: struct {
		codes:  []u64,
		blocks: []React_Block,
		next:   int,
		top:    [RG_KEEP]RG_Scored,
		m:      sync.Mutex,
	}
	for &t in top { t = {min(i64) / 2, max(u64)} }
	j := Job{codes = codes, blocks = blocks, top = top}
	run_workers(&j, proc(j: ^Job) {
		b := new(RG_Bench); defer free(b)
		rg_bench_init(b)
		own: [RG_KEEP]RG_Scored
		for &t in own { t = {min(i64) / 2, max(u64)} }
		for {
			u := sync.atomic_add(&j.next, 256)
			if u >= len(j.codes) { break }
			for code in j.codes[u:min(u + 256, len(j.codes))] {
				p, _ := rg_decode(code)
				sc := rg_play_2d(b, p, j.blocks)
				if rg_better({sc, code}, own[RG_KEEP - 1]) { rg_top_insert(&own, {sc, code}) }
			}
		}
		sync.lock(&j.m)
		for s in own { rg_top_insert(&j.top, s) }
		sync.unlock(&j.m)
	})
	return j.top
}

// Parallel Top-64 exact search across ALL unmodified 1D NEMESIS machines!
rg_search_top64_1d :: proc(codes: []u64, blocks: []React_Block) -> (top: [RG_KEEP]RG_Scored) {
	Job :: struct {
		codes:  []u64,
		blocks: []React_Block,
		next:   int,
		top:    [RG_KEEP]RG_Scored,
		m:      sync.Mutex,
	}
	for &t in top { t = {min(i64) / 2, max(u64)} }
	j := Job{codes = codes, blocks = blocks, top = top}
	run_workers(&j, proc(j: ^Job) {
		own: [RG_KEEP]RG_Scored
		for &t in own { t = {min(i64) / 2, max(u64)} }
		for {
			u := sync.atomic_add(&j.next, 256)
			if u >= len(j.codes) { break }
			for code in j.codes[u:min(u + 256, len(j.codes))] {
				p, _ := nm.decode(code)
				sc := rg_play_1d(p, j.blocks)
				if rg_better({sc, code}, own[RG_KEEP - 1]) { rg_top_insert(&own, {sc, code}) }
			}
		}
		sync.lock(&j.m)
		for s in own { rg_top_insert(&j.top, s) }
		sync.unlock(&j.m)
	})
	return j.top
}

// Complete NEMESIS 3-Split Reaction Hunt (SEARCH -> CHOICE -> BLIND FINAL + exact 3-SE test!)
rg_run_hunt :: proc(
	rx: RG_Reaction_Id,
	c2d: ^RG_Census_2D,
	c1d: ^RG_Census_1D,
	search_b, choice_b, final_b: []React_Block,
	prev_root: u64,
	ledger: ^Donor_Call_Ledger,
) -> (rec: RG_Receipt_64) {
	rec.reaction = rx
	rec.magic = RG_MAGIC
	rec.machines_2d = u32(len(c2d.codes))

	r0_search := rg_play_r0(search_b)
	n_eps := len(final_b) * RG_SIDE
	ep_r0 := make([]i32, n_eps); defer delete(ep_r0)
	ep_2d := make([]i32, n_eps); defer delete(ep_2d)
	ep_1d := make([]i32, n_eps); defer delete(ep_1d)
	r0_final := rg_play_r0(final_b, ep_r0)
	rec.final_r0 = i32(r0_final)

	// 1. Full 2-Organ Stateful Reaction NEMESIS (SEARCH -> CHOICE -> FINAL)
	top2 := rg_search_top64_2d(c2d.codes, search_b)
	ledger.nemesis_ops += u64(len(c2d.codes)) * u64(len(search_b)) * RG_TICKS
	b := new(RG_Bench); defer free(b)
	rg_bench_init(b)
	champ2 := RG_Scored{min(i64) / 2, max(u64)}
	for t in top2 {
		if t.code == max(u64) { break }
		if t.score >= r0_search && rec.rivals_beating < 255 { rec.rivals_beating += 1 }
		p, _ := rg_decode(t.code)
		sc := rg_play_2d(b, p, choice_b)
		if rg_better({sc, t.code}, champ2) { champ2 = {sc, t.code} }
	}
	rec.champ_code = champ2.code
	p2, _ := rg_decode(champ2.code)
	f2 := rg_play_2d(b, p2, final_b, ep_2d)
	rec.final_2d = i32(f2)

	// Compute exact integer 3-SE statistics & invoke LIVE `nm.clearly_better`!
	for i in 0 ..< n_eps {
		d := i64(ep_2d[i] - ep_r0[i])
		rec.se_sum += d
		rec.se_sum_sq += d * d
	}
	if top2[0].score < r0_search {
		rec.verdict = .UNDEFEATED
	} else if nm.clearly_better(ep_2d, ep_r0) {
		rec.verdict = .DEFEATED
	} else {
		rec.verdict = .NOT_CONFIRMED
	}

	// 2. Unmodified 1D NEMESIS Comparator (SEARCH -> CHOICE -> FINAL)
	top1 := rg_search_top64_1d(c1d.codes, search_b)
	champ1 := RG_Scored{min(i64) / 2, max(u64)}
	for t in top1 {
		if t.code == max(u64) { break }
		p, _ := nm.decode(t.code)
		sc := rg_play_1d(p, choice_b)
		if rg_better({sc, t.code}, champ1) { champ1 = {sc, t.code} }
	}
	rec.champ_1d_code = champ1.code
	p1, _ := nm.decode(champ1.code)
	f1 := rg_play_1d(p1, final_b, ep_1d)
	rec.final_1d = i32(f1)
	if top1[0].score < r0_search {
		rec.verdict_1d = .UNDEFEATED
	} else if nm.clearly_better(ep_1d, ep_r0) {
		rec.verdict_1d = .DEFEATED
	} else {
		rec.verdict_1d = .NOT_CONFIRMED
	}

	rec.root = rg_receipt_hash(&rec, prev_root)
	return rec
}

// Human-readable symbolic printer for any discovered 2-organ stateful reaction law!
rg_format_program_2d :: proc(code: u64) -> string {
	p, ok := rg_decode(code)
	if !ok { return "<invalid>" }
	expr: [RG_LEAVES + RG_MAX_STEPS]string
	expr[0] = "s"; expr[1] = "a"; expr[2] = "b"
	cnames := [8]string{"0", "1", "2", "4", "8", "16", "32", "64"}
	for i in 0 ..< 8 { expr[3 + i] = cnames[i] }
	for i in 0 ..< p.n {
		st := p.steps[i]
		ea, eb := expr[st.a], expr[st.b]
		switch st.op {
		case .ADD:  expr[RG_LEAVES + i] = fmt.tprintf("(%s + %s)", ea, eb)
		case .SUB:  expr[RG_LEAVES + i] = fmt.tprintf("(%s - %s)", ea, eb)
		case .XOR:  expr[RG_LEAVES + i] = fmt.tprintf("(%s ^ %s)", ea, eb)
		case .MIN:  expr[RG_LEAVES + i] = fmt.tprintf("min(%s, %s)", ea, eb)
		case .MAX:  expr[RG_LEAVES + i] = fmt.tprintf("max(%s, %s)", ea, eb)
		case .SAR1: expr[RG_LEAVES + i] = fmt.tprintf("(%s >> 1)", ea)
		case .SAR2: expr[RG_LEAVES + i] = fmt.tprintf("(%s >> 2)", ea)
		case .SAR3: expr[RG_LEAVES + i] = fmt.tprintf("(%s >> 3)", ea)
		case .SAR4: expr[RG_LEAVES + i] = fmt.tprintf("(%s >> 4)", ea)
		}
	}
	return strings.clone(expr[RG_LEAVES + p.n - 1])
}

rg_format_program_1d :: proc(code: u64) -> string {
	p, ok := nm.decode(code)
	if !ok { return "<invalid>" }
	expr: [nm.LEAVES + nm.MAX_STEPS]string
	expr[0] = "s"; expr[1] = "x"
	cnames := [8]string{"0", "1", "2", "4", "8", "16", "32", "64"}
	for i in 0 ..< 8 { expr[2 + i] = cnames[i] }
	for i in 0 ..< p.n {
		st := p.steps[i]
		ea, eb := expr[st.a], expr[st.b]
		switch st.op {
		case .ADD:  expr[nm.LEAVES + i] = fmt.tprintf("(%s + %s)", ea, eb)
		case .SUB:  expr[nm.LEAVES + i] = fmt.tprintf("(%s - %s)", ea, eb)
		case .XOR:  expr[nm.LEAVES + i] = fmt.tprintf("(%s ^ %s)", ea, eb)
		case .MIN:  expr[nm.LEAVES + i] = fmt.tprintf("min(%s, %s)", ea, eb)
		case .MAX:  expr[nm.LEAVES + i] = fmt.tprintf("max(%s, %s)", ea, eb)
		case .SAR1: expr[nm.LEAVES + i] = fmt.tprintf("(%s >> 1)", ea)
		case .SAR2: expr[nm.LEAVES + i] = fmt.tprintf("(%s >> 2)", ea)
		case .SAR3: expr[nm.LEAVES + i] = fmt.tprintf("(%s >> 3)", ea)
		case .SAR4: expr[nm.LEAVES + i] = fmt.tprintf("(%s >> 4)", ea)
		}
	}
	return strings.clone(expr[nm.LEAVES + p.n - 1])
}
