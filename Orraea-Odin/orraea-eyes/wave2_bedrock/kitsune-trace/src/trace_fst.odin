package kitsune_trace

import "core:math/bits"
import kitsune "kitsune:."

Footprint_Oracle :: struct {
	fn:        proc(user_data: rawptr, r: rune) -> Footprint,
	user_data: rawptr,
}

eval_footprint_oracle :: #force_inline proc(o: Footprint_Oracle, r: rune) -> Footprint {
	if o.fn == nil {
		// Default non-commuting resource 0 write if no independence oracle supplied
		return Footprint{writes = 1}
	}
	return o.fn(o.user_data, r)
}

Confluence_Status :: enum u8 {
	Confluent                = 0,
	State_Divergence         = 1,
	Output_Divergence        = 2,
	Accept_Reject_Divergence = 3,
	Budget_Exceeded          = 4,
}

Confluence_Counterexample :: struct {
	state_id:  u32,
	minterm_a: u32,
	minterm_b: u32,
	witness_a: rune,
	witness_b: rune,
	reason:    Confluence_Status,
}

Confluence_Report :: struct {
	status:         Confluence_Status,
	states_checked: int,
	pairs_checked:  int,
	counterexample: Confluence_Counterexample,
}

// Mechanically proves Diamond-Confluence over all reachable states up to `max_states`.
verify_diamond_confluence :: proc(
	u:          ^kitsune.Universe,
	root:       kitsune.Expr_Id,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	max_states: int = 4096,
) -> Confluence_Report {
	g := kitsune.lazy_sft_init(u, root)
	defer kitsune.lazy_sft_destroy(&g)

	M := g.num_minterms
	witnesses := make([]rune, M)
	witness_ok := make([]bool, M)
	fps := make([]Footprint, M)
	defer {
		for &f in fps { footprint_destroy(&f) }
		delete(fps)
		delete(witness_ok)
		delete(witnesses)
	}
	for mi in 0..<M {
		w, ok := kitsune.pred_witness(g.minterms[mi].pred)
		witness_ok[mi] = ok
		witnesses[mi] = w
		if ok {
			fps[mi] = eval_footprint_oracle(in_oracle, w)
		}
	}

	step_next := make([]kitsune.Expr_Id, M)
	step_ok := make([]bool, M)
	step_out := make([][dynamic]rune, M)
	for mi in 0..<M {
		step_out[mi] = make([dynamic]rune, 0, 8)
	}
	defer {
		for &so in step_out { delete(so) }
		delete(step_out)
		delete(step_ok)
		delete(step_next)
	}

	out_ab2 := make([dynamic]rune, 0, 8)
	out_ba2 := make([dynamic]rune, 0, 8)
	defer {
		delete(out_ab2)
		delete(out_ba2)
	}

	pairs_checked := 0
	si := 0
	for si < len(g.states) {
		if len(g.states) > max_states {
			return Confluence_Report{
				status         = .Budget_Exceeded,
				states_checked = len(g.states),
				pairs_checked  = pairs_checked,
			}
		}
		ce := g.states[si]

		for mi in 0..<M {
			clear(&step_out[mi])
			if !witness_ok[mi] {
				step_ok[mi] = false
				continue
			}
			nxt, ok := kitsune.deriv_step(u, ce, witnesses[mi], &step_out[mi])
			step_ok[mi] = ok
			step_next[mi] = nxt
			if ok {
				_ = kitsune.lazy_sft_add_state(u, &g, nxt)
				if len(g.states) > max_states {
					return Confluence_Report{
						status         = .Budget_Exceeded,
						states_checked = len(g.states),
						pairs_checked  = pairs_checked,
					}
				}
			}
		}

		for mi in 0..<M {
			if !witness_ok[mi] { continue }
			for mj in mi + 1..<M {
				if !witness_ok[mj] { continue }
				if footprints_conflict(fps[mi], fps[mj]) { continue }
				pairs_checked += 1

				q_ab := kitsune.EXPR_EMPTY
				ok_ab := false
				clear(&out_ab2)
				if step_ok[mi] {
					q_ab, ok_ab = kitsune.deriv_step(u, step_next[mi], witnesses[mj], &out_ab2)
				}

				q_ba := kitsune.EXPR_EMPTY
				ok_ba := false
				clear(&out_ba2)
				if step_ok[mj] {
					q_ba, ok_ba = kitsune.deriv_step(u, step_next[mj], witnesses[mi], &out_ba2)
				}

				if ok_ab != ok_ba {
					return Confluence_Report{
						status         = .Accept_Reject_Divergence,
						states_checked = si + 1,
						pairs_checked  = pairs_checked,
						counterexample = Confluence_Counterexample{
							state_id  = u32(si),
							minterm_a = u32(mi),
							minterm_b = u32(mj),
							witness_a = witnesses[mi],
							witness_b = witnesses[mj],
							reason    = .Accept_Reject_Divergence,
						},
					}
				}
				if !ok_ab { continue }

				if !kitsune.expr_equiv(u, q_ab, q_ba) {
					return Confluence_Report{
						status         = .State_Divergence,
						states_checked = si + 1,
						pairs_checked  = pairs_checked,
						counterexample = Confluence_Counterexample{
							state_id  = u32(si),
							minterm_a = u32(mi),
							minterm_b = u32(mj),
							witness_a = witnesses[mi],
							witness_b = witnesses[mj],
							reason    = .State_Divergence,
						},
					}
				}

				fn_ab := fnf_init(false, 4)
				fn_ba := fnf_init(false, 4)
				for r in step_out[mi] {
					fnf_push(&fn_ab, Trace_Event{op = u16(u32(r)), payload = u64(u32(r)), footprint = eval_footprint_oracle(out_oracle, r)})
				}
				for r in out_ab2 {
					fnf_push(&fn_ab, Trace_Event{op = u16(u32(r)), payload = u64(u32(r)), footprint = eval_footprint_oracle(out_oracle, r)})
				}
				for r in step_out[mj] {
					fnf_push(&fn_ba, Trace_Event{op = u16(u32(r)), payload = u64(u32(r)), footprint = eval_footprint_oracle(out_oracle, r)})
				}
				for r in out_ba2 {
					fnf_push(&fn_ba, Trace_Event{op = u16(u32(r)), payload = u64(u32(r)), footprint = eval_footprint_oracle(out_oracle, r)})
				}
				eq := fnf_equal(&fn_ab, &fn_ba)
				fnf_destroy(&fn_ab)
				fnf_destroy(&fn_ba)

				if !eq {
					return Confluence_Report{
						status         = .Output_Divergence,
						states_checked = si + 1,
						pairs_checked  = pairs_checked,
						counterexample = Confluence_Counterexample{
							state_id  = u32(si),
							minterm_a = u32(mi),
							minterm_b = u32(mj),
							witness_a = witnesses[mi],
							witness_b = witnesses[mj],
							reason    = .Output_Divergence,
						},
					}
				}
			}
		}

		si += 1
	}

	return Confluence_Report{
		status         = .Confluent,
		states_checked = len(g.states),
		pairs_checked  = pairs_checked,
	}
}

// ---- Tier 1: Verified Lazy Trace Transducer ----

Lazy_Trace_sFT :: struct {
	u:          ^kitsune.Universe,
	dfa:        kitsune.Lazy_sFT,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	verified:   bool,
}

lazy_trace_init :: proc(
	u:          ^kitsune.Universe,
	root:       kitsune.Expr_Id,
	in_oracle:  Footprint_Oracle,
	out_oracle: Footprint_Oracle,
	max_states: int = 4096,
) -> (lt: Lazy_Trace_sFT, report: Confluence_Report) {
	report = verify_diamond_confluence(u, root, in_oracle, out_oracle, max_states)
	lt.u = u
	lt.dfa = kitsune.lazy_sft_init(u, root)
	lt.in_oracle = in_oracle
	lt.out_oracle = out_oracle
	lt.verified = report.status == .Confluent
	return lt, report
}

lazy_trace_destroy :: proc(lt: ^Lazy_Trace_sFT) {
	kitsune.lazy_sft_destroy(&lt.dfa)
	lt^ = {}
}

// Runs FNF canonicalization then executes canonical layers through the cached Lazy_sFT.
lazy_trace_transduce :: proc(lt: ^Lazy_Trace_sFT, events: []Trace_Event) -> (out: []Trace_Event, ok: bool, states_used: int) {
	fn := fnf_normalize_slice(events)
	defer fnf_destroy(&fn)

	out_runes := make([dynamic]rune, 0, len(events))
	defer delete(out_runes)

	st := u32(0)
	M := lt.dfa.num_minterms
	for &L in fn.layers {
		for ev in L.events {
			r := rune(ev.op)
			mt := kitsune.lazy_find_minterm(&lt.dfa, r)
			if mt < 0 {
				return nil, false, len(lt.dfa.states)
			}
			tr := &lt.dfa.delta[int(st) * M + mt]
			if tr.next_state == kitsune.LAZY_UNCOMPUTED {
				tr = kitsune.lazy_fill_transition(lt.u, &lt.dfa, st, mt)
			}
			if tr.next_state == kitsune.LAZY_DEAD {
				return nil, false, len(lt.dfa.states)
			}
			switch tr.out_kind {
			case .Drop:
			case .Echo:
				append(&out_runes, r)
			case .Offset:
				append(&out_runes, rune(i32(r) + tr.delta))
			case .Constant:
				cs := int(tr.const_start)
				append(&out_runes, ..lt.dfa.const_pool[cs : cs + int(tr.const_len)])
			}
			st = tr.next_state
		}
	}

	if !lt.dfa.state_final[int(st)] {
		return nil, false, len(lt.dfa.states)
	}
	fl := int(lt.dfa.state_final_len[int(st)])
	if fl > 0 {
		fs := int(lt.dfa.state_final_start[int(st)])
		append(&out_runes, ..lt.dfa.const_pool[fs : fs + fl])
	}

	res := make([]Trace_Event, len(out_runes))
	for r, i in out_runes {
		res[i] = Trace_Event{
			op        = u16(u32(r)),
			payload   = u64(u32(r)),
			footprint = eval_footprint_oracle(lt.out_oracle, r),
		}
	}
	return res, true, len(lt.dfa.states)
}

// ---- Tier 2: Factored Zielonka-Style Asynchronous Product Transducer ----

ASYNC_MAX_STATES :: 16
ASYNC_MAX_OPS    :: 16

Sync_Rule :: struct {
	op:           u16,
	participants: u64,
	guard_states: [MAX_FAST_RESOURCES]u8,
	next_states:  [MAX_FAST_RESOURCES]u8,
	emits:        bool,
	emit_op:      u16,
	emit_writes:  u64,
}

Async_Trace_sFT :: struct {
	num_channels: u8,
	num_states:   u8,
	num_ops:      u8,
	local_next:   [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]u8, // 0xFF = dead
	local_emit:   [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]bool,
	local_out_op: [MAX_FAST_RESOURCES][ASYNC_MAX_STATES][ASYNC_MAX_OPS]u16,
	init_state:   [MAX_FAST_RESOURCES]u8,
	accept_mask:  [MAX_FAST_RESOURCES]u16,
	sync_rules:   [dynamic]Sync_Rule,
}

async_trace_init :: proc(num_channels, num_states, num_ops: u8) -> Async_Trace_sFT {
	m: Async_Trace_sFT
	m.num_channels = num_channels
	m.num_states = num_states
	m.num_ops = num_ops
	for c in 0..<MAX_FAST_RESOURCES {
		for s in 0..<ASYNC_MAX_STATES {
			for o in 0..<ASYNC_MAX_OPS {
				m.local_next[c][s][o] = 0xFF
			}
		}
		m.accept_mask[c] = 1 // state 0 accepting by default
	}
	m.sync_rules = make([dynamic]Sync_Rule)
	return m
}

async_trace_destroy :: proc(m: ^Async_Trace_sFT) {
	delete(m.sync_rules)
	m^ = {}
}

async_trace_transduce :: proc(m: ^Async_Trace_sFT, events: []Trace_Event) -> (out: []Trace_Event, ok: bool, coord_ops: int) {
	state := m.init_state // 64 bytes total!
	res := make([dynamic]Trace_Event, 0, len(events))
	op_mod := int(max(m.num_ops, 1))

	for ev in events {
		touched := ev.footprint.writes | ev.footprint.reads
		if touched == 0 { continue }

		if bits.count_ones(touched) == 1 {
			ch := int(bits.trailing_zeros(touched))
			st := int(state[ch])
			opc := int(ev.op) % op_mod
			nxt := m.local_next[ch][st][opc]
			if nxt == 0xFF {
				delete(res)
				return nil, false, coord_ops
			}
			coord_ops += 1
			state[ch] = nxt
			if m.local_emit[ch][st][opc] {
				append(&res, Trace_Event{
					op        = m.local_out_op[ch][st][opc],
					payload   = ev.payload,
					footprint = Footprint{writes = u64(1) << uint(ch)},
				})
			}
		} else {
			matched := false
			for &sr in m.sync_rules {
				if sr.op != ev.op || sr.participants != touched { continue }
				guard_ok := true
				for pm := touched; pm != 0; pm &= pm - 1 {
					ch := bits.trailing_zeros(pm)
					if state[ch] != sr.guard_states[ch] {
						guard_ok = false
						break
					}
				}
				if !guard_ok { continue }
				for pm := touched; pm != 0; pm &= pm - 1 {
					ch := bits.trailing_zeros(pm)
					state[ch] = sr.next_states[ch]
				}
				coord_ops += int(bits.count_ones(touched))
				if sr.emits {
					append(&res, Trace_Event{
						op        = sr.emit_op,
						payload   = ev.payload,
						footprint = Footprint{writes = sr.emit_writes},
					})
				}
				matched = true
				break
			}
			if !matched {
				delete(res)
				return nil, false, coord_ops
			}
		}
	}

	for c in 0..<int(m.num_channels) {
		if (m.accept_mask[c] & (u16(1) << uint(state[c]))) == 0 {
			delete(res)
			return nil, false, coord_ops
		}
	}
	return res[:], true, coord_ops
}

// Verify confluence for sync rules on non-conflicting coordinates; disjoint single-coord moves commute by construction.
verify_async_confluence :: proc(m: ^Async_Trace_sFT) -> bool {
	for i in 0..<len(m.sync_rules) {
		a := &m.sync_rules[i]
		for j in i + 1..<len(m.sync_rules) {
			b := &m.sync_rules[j]
			if (a.participants & b.participants) != 0 { continue }
			// Disjoint barrier participants cannot conflict unless their emitted outputs write the same target.
			if a.emits && b.emits && (a.emit_writes & b.emit_writes) != 0 {
				return false
			}
		}
	}
	return true
}
