package kitsune_trace_a002

import "core:math/bits"

Trace_Lens_Error_Kind :: enum u8 {
	None             = 0,
	Causal_Conflict  = 1,
	Domain_Violation = 2,
}

Trace_Lens_Error :: struct {
	kind:     Trace_Lens_Error_Kind,
	resource: u64,
	layer_a:  int,
	layer_b:  int,
}

Keep_Pred_Fn      :: #type proc(user_data: rawptr, ev: Trace_Event) -> bool
Payload_Xform_Fn  :: #type proc(user_data: rawptr, ev: Trace_Event) -> Trace_Event
Res_Rename_Fn     :: #type proc(user_data: rawptr, res_id: u64) -> u64

Trace_Lens_Kind :: enum u8 {
	Project,
	Map_Payload,
	Rename_Resource,
	Compose,
	Parallel,
}

Trace_Lens :: struct {
	kind:       Trace_Lens_Kind,
	user_data:  rawptr,
	keep_fn:    Keep_Pred_Fn,
	fwd_fn:     Payload_Xform_Fn,
	bwd_fn:     Payload_Xform_Fn,
	res_fwd:    Res_Rename_Fn,
	res_bwd:    Res_Rename_Fn,
	left:       ^Trace_Lens,
	right:      ^Trace_Lens,
	left_mask:  u64,
	right_mask: u64,
	valid:      bool,
}

lens_project :: proc(keep_fn: Keep_Pred_Fn, user_data: rawptr = nil) -> Trace_Lens {
	return Trace_Lens{
		kind      = .Project,
		keep_fn   = keep_fn,
		user_data = user_data,
		valid     = keep_fn != nil,
	}
}

lens_map_payload :: proc(fwd_fn, bwd_fn: Payload_Xform_Fn, user_data: rawptr = nil) -> Trace_Lens {
	return Trace_Lens{
		kind      = .Map_Payload,
		fwd_fn    = fwd_fn,
		bwd_fn    = bwd_fn,
		user_data = user_data,
		valid     = fwd_fn != nil && bwd_fn != nil,
	}
}

lens_rename_resource :: proc(res_fwd, res_bwd: Res_Rename_Fn, user_data: rawptr = nil) -> Trace_Lens {
	return Trace_Lens{
		kind      = .Rename_Resource,
		res_fwd   = res_fwd,
		res_bwd   = res_bwd,
		user_data = user_data,
		valid     = res_fwd != nil && res_bwd != nil,
	}
}

lens_compose :: proc(first, second: ^Trace_Lens) -> Trace_Lens {
	return Trace_Lens{
		kind  = .Compose,
		left  = first,
		right = second,
		valid = first != nil && second != nil && first.valid && second.valid,
	}
}

lens_parallel :: proc(left: ^Trace_Lens, left_mask: u64, right: ^Trace_Lens, right_mask: u64) -> (Trace_Lens, Trace_Lens_Error) {
	if (left_mask & right_mask) != 0 {
		overlap := u64(bits.trailing_zeros(left_mask & right_mask))
		return Trace_Lens{kind = .Parallel, valid = false}, Trace_Lens_Error{
			kind     = .Causal_Conflict,
			resource = overlap,
		}
	}
	return Trace_Lens{
		kind       = .Parallel,
		left       = left,
		right      = right,
		left_mask  = left_mask,
		right_mask = right_mask,
		valid      = left != nil && right != nil && left.valid && right.valid,
	}, {}
}

trace_slice_destroy :: proc(evs: []Trace_Event) {
	for &e in evs {
		ev := e
		trace_event_destroy(&ev)
	}
	delete(evs)
}

trace_remap_mask :: proc(m: u64, fn: Res_Rename_Fn, ud: rawptr) -> u64 {
	out := u64(0)
	for cur := m; cur != 0; cur &= cur - 1 {
		bit := u64(bits.trailing_zeros(cur))
		out |= u64(1) << fn(ud, bit)
	}
	return out
}

trace_remap_event :: proc(ev: Trace_Event, fn: Res_Rename_Fn, ud: rawptr) -> Trace_Event {
	out := ev
	out.footprint.reads = trace_remap_mask(ev.footprint.reads, fn, ud)
	out.footprint.writes = trace_remap_mask(ev.footprint.writes, fn, ud)
	if len(ev.footprint.ext_reads) > 0 {
		er := make([]u64, len(ev.footprint.ext_reads))
		for v, i in ev.footprint.ext_reads { er[i] = fn(ud, v) }
		out.footprint.ext_reads = sort_dedup_ext(er)
		delete(er)
	} else {
		out.footprint.ext_reads = nil
	}
	if len(ev.footprint.ext_writes) > 0 {
		ew := make([]u64, len(ev.footprint.ext_writes))
		for v, i in ev.footprint.ext_writes { ew[i] = fn(ud, v) }
		out.footprint.ext_writes = sort_dedup_ext(ew)
		delete(ew)
	} else {
		out.footprint.ext_writes = nil
	}
	return out
}

Lens_Src_Item :: struct {
	ev:    Trace_Event,
	layer: int,
	kept:  bool,
}

Lens_View_Item :: struct {
	ev:    Trace_Event,
	layer: int,
}

LENS_WS_MAX_DEPTH :: 8

Trace_Lens_Workspace :: struct {
	fn_a:       Foata_Normalizer,
	fn_b:       Foata_Normalizer,
	fn_c:       Foata_Normalizer,
	src_items:  [dynamic]Lens_Src_Item,
	view_items: [dynamic]Lens_View_Item,
	att_pos:    [dynamic]int,
	src_pre:    [dynamic]int,
	src_post:   [dynamic]int,
	view_conf:  [dynamic]int,
	mid_s:      [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
	mid_upd:    [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
	par_ls:     [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
	par_rs:     [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
	par_lv:     [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
	par_rv:     [LENS_WS_MAX_DEPTH][dynamic]Trace_Event,
}

lens_ws_init :: proc(reserve_events := 32) -> Trace_Lens_Workspace {
	ws: Trace_Lens_Workspace
	ws.fn_a = fnf_init(false, reserve_events, reserve_events)
	ws.fn_b = fnf_init(false, reserve_events, reserve_events)
	ws.fn_c = fnf_init(false, reserve_events, reserve_events)
	ws.src_items = make([dynamic]Lens_Src_Item, 0, reserve_events)
	ws.view_items = make([dynamic]Lens_View_Item, 0, reserve_events)
	ws.att_pos = make([dynamic]int, 0, reserve_events)
	ws.src_pre = make([dynamic]int, 0, reserve_events)
	ws.src_post = make([dynamic]int, 0, reserve_events)
	ws.view_conf = make([dynamic]int, 0, reserve_events)
	return ws
}

clear_ev_vec :: proc(v: ^[dynamic]Trace_Event) {
	for &e in v^ { trace_event_destroy(&e) }
	clear(v)
}

lens_ws_destroy :: proc(ws: ^Trace_Lens_Workspace) {
	fnf_destroy(&ws.fn_a)
	fnf_destroy(&ws.fn_b)
	fnf_destroy(&ws.fn_c)
	delete(ws.src_items)
	delete(ws.view_items)
	delete(ws.att_pos)
	delete(ws.src_pre)
	delete(ws.src_post)
	delete(ws.view_conf)
	for d in 0..<LENS_WS_MAX_DEPTH {
		clear_ev_vec(&ws.mid_s[d]); delete(ws.mid_s[d])
		clear_ev_vec(&ws.mid_upd[d]); delete(ws.mid_upd[d])
		clear_ev_vec(&ws.par_ls[d]); delete(ws.par_ls[d])
		clear_ev_vec(&ws.par_rs[d]); delete(ws.par_rs[d])
		clear_ev_vec(&ws.par_lv[d]); delete(ws.par_lv[d])
		clear_ev_vec(&ws.par_rv[d]); delete(ws.par_rv[d])
	}
	ws^ = {}
}

fnf_flatten_into :: proc(fn: ^Foata_Normalizer, dst: ^[dynamic]Trace_Event) {
	if !fn.has_ext {
		clear(dst)
		fnf_finalize(fn)
		n := len(fn.events)
		if cap(dst^) < n { reserve(dst, n) }
		for ev in fn.events {
			append(dst, ev)
		}
		return
	}
	clear_ev_vec(dst)
	fnf_finalize(fn)
	for &L in fn.layers {
		for ev in L.events {
			append(dst, trace_event_fast_copy(ev))
		}
	}
}

// ---- Forward `get(s) -> v` (Zero-Alloc Workspace + Convenience Wrapper) ----

trace_lens_get_into :: proc(ws: ^Trace_Lens_Workspace, L: ^Trace_Lens, src: []Trace_Event, out: ^[dynamic]Trace_Event, depth := 0) -> Trace_Lens_Error {
	if !L.valid || depth >= LENS_WS_MAX_DEPTH {
		return Trace_Lens_Error{kind = .Domain_Violation}
	}
	switch L.kind {
	case .Project:
		fnf_normalize_into(&ws.fn_a, src)
		fnf_reset(&ws.fn_b)
		for &layer in ws.fn_a.layers {
			for ev in layer.events {
				if L.keep_fn(L.user_data, ev) {
					fnf_push(&ws.fn_b, ev)
				}
			}
		}
		fnf_flatten_into(&ws.fn_b, out)
		return {}

	case .Map_Payload:
		fnf_normalize_into(&ws.fn_a, src)
		fnf_reset(&ws.fn_b)
		for &layer in ws.fn_a.layers {
			for ev in layer.events {
				mapped := L.fwd_fn(L.user_data, ev)
				fnf_push(&ws.fn_b, mapped)
				trace_event_destroy(&mapped)
			}
		}
		fnf_flatten_into(&ws.fn_b, out)
		return {}

	case .Rename_Resource:
		fnf_normalize_into(&ws.fn_a, src)
		fnf_reset(&ws.fn_b)
		for &layer in ws.fn_a.layers {
			for ev in layer.events {
				mapped := trace_remap_event(ev, L.res_fwd, L.user_data)
				fnf_push(&ws.fn_b, mapped)
				trace_event_destroy(&mapped)
			}
		}
		fnf_flatten_into(&ws.fn_b, out)
		return {}

	case .Compose:
		err1 := trace_lens_get_into(ws, L.left, src, &ws.mid_s[depth], depth + 1)
		if err1.kind != .None { return err1 }
		return trace_lens_get_into(ws, L.right, ws.mid_s[depth][:], out, depth + 1)

	case .Parallel:
		fnf_normalize_into(&ws.fn_a, src)
		clear_ev_vec(&ws.par_ls[depth])
		clear_ev_vec(&ws.par_rs[depth])
		for &layer in ws.fn_a.layers {
			for ev in layer.events {
				touched := ev.footprint.reads | ev.footprint.writes
				in_l := (touched & L.left_mask) != 0
				in_r := (touched & L.right_mask) != 0
				if in_l && in_r {
					return Trace_Lens_Error{kind = .Causal_Conflict, resource = u64(bits.trailing_zeros(touched & L.left_mask))}
				}
				if in_l {
					append(&ws.par_ls[depth], trace_event_fast_copy(ev))
				} else if in_r {
					append(&ws.par_rs[depth], trace_event_fast_copy(ev))
				} else {
					return Trace_Lens_Error{kind = .Domain_Violation}
				}
			}
		}
		if el := trace_lens_get_into(ws, L.left, ws.par_ls[depth][:], &ws.par_lv[depth], depth + 1); el.kind != .None { return el }
		if er := trace_lens_get_into(ws, L.right, ws.par_rs[depth][:], &ws.par_rv[depth], depth + 1); er.kind != .None { return er }

		fnf_reset(&ws.fn_b)
		for ev in ws.par_lv[depth] { fnf_push(&ws.fn_b, ev) }
		for ev in ws.par_rv[depth] { fnf_push(&ws.fn_b, ev) }
		fnf_flatten_into(&ws.fn_b, out)
		return {}
	}
	return Trace_Lens_Error{kind = .Domain_Violation}
}

trace_lens_get_ws :: proc(ws: ^Trace_Lens_Workspace, L: ^Trace_Lens, src: []Trace_Event, out: ^[dynamic]Trace_Event) -> Trace_Lens_Error {
	return trace_lens_get_into(ws, L, src, out, 0)
}

trace_lens_get :: proc(L: ^Trace_Lens, src: []Trace_Event) -> ([]Trace_Event, Trace_Lens_Error) {
	ws := lens_ws_init(max(16, len(src)))
	defer lens_ws_destroy(&ws)
	out := make([dynamic]Trace_Event, 0, len(src))
	err := trace_lens_get_into(&ws, L, src, &out, 0)
	if err.kind != .None {
		clear_ev_vec(&out)
		delete(out)
		return nil, err
	}
	return out[:], {}
}

// ---- Backward `put(s, v') -> s'` with Independence Preservation & Causal Conflict Refusal ----

project_put_into :: proc(ws: ^Trace_Lens_Workspace, L: ^Trace_Lens, src, view: []Trace_Event, out: ^[dynamic]Trace_Event) -> Trace_Lens_Error {
	fnf_normalize_into(&ws.fn_a, src)
	fnf_normalize_into(&ws.fn_b, view)

	// Verify view contains strictly kept events
	for &vl in ws.fn_b.layers {
		for ev in vl.events {
			if !L.keep_fn(L.user_data, ev) {
				return Trace_Lens_Error{kind = .Domain_Violation}
			}
		}
	}

	clear(&ws.src_items)
	for &sl, li in ws.fn_a.layers {
		for ev in sl.events {
			append(&ws.src_items, Lens_Src_Item{ev = ev, layer = li, kept = L.keep_fn(L.user_data, ev)})
		}
	}

	clear(&ws.view_items)
	for &vl, li in ws.fn_b.layers {
		for ev in vl.events {
			append(&ws.view_items, Lens_View_Item{ev = ev, layer = li})
		}
	}

	resize(&ws.att_pos, len(ws.src_items))
	for &p in ws.att_pos { p = -1 }

	for hi in 0..<len(ws.src_items) {
		if ws.src_items[hi].kept { continue }
		h := &ws.src_items[hi]

		clear(&ws.src_pre)
		clear(&ws.src_post)
		for ki in 0..<len(ws.src_items) {
			if !ws.src_items[ki].kept { continue }
			if !footprints_conflict(ws.src_items[ki].ev.footprint, h.ev.footprint) { continue }
			if ws.src_items[ki].layer < h.layer {
				append(&ws.src_pre, ki)
			} else {
				append(&ws.src_post, ki)
			}
		}

		clear(&ws.view_conf)
		for vi in 0..<len(ws.view_items) {
			if footprints_conflict(ws.view_items[vi].ev.footprint, h.ev.footprint) {
				append(&ws.view_conf, vi)
			}
		}

		if len(ws.src_pre) == 0 && len(ws.src_post) == 0 && len(ws.view_conf) == 0 {
			ws.att_pos[hi] = 0
			continue
		}

		expected_total := len(ws.src_pre) + len(ws.src_post)
		if len(ws.view_conf) != expected_total {
			res_mask := h.ev.footprint.writes | h.ev.footprint.reads
			res_id := u64(bits.trailing_zeros(res_mask)) if res_mask != 0 else 0
			return Trace_Lens_Error{
				kind     = .Causal_Conflict,
				resource = res_id,
				layer_a  = h.layer,
				layer_b  = len(ws.view_conf),
			}
		}

		max_pre_layer := -1
		max_pre_vi := -1
		for pi in 0..<len(ws.src_pre) {
			si := ws.src_pre[pi]
			vi := ws.view_conf[pi]
			if !trace_event_equals(ws.src_items[si].ev, ws.view_items[vi].ev) {
				res_mask := h.ev.footprint.writes | h.ev.footprint.reads
				return Trace_Lens_Error{
					kind     = .Causal_Conflict,
					resource = u64(bits.trailing_zeros(res_mask)) if res_mask != 0 else 0,
					layer_a  = ws.src_items[si].layer,
					layer_b  = ws.view_items[vi].layer,
				}
			}
			if ws.view_items[vi].layer > max_pre_layer { max_pre_layer = ws.view_items[vi].layer }
			if vi > max_pre_vi { max_pre_vi = vi }
		}
		for qi in 0..<len(ws.src_post) {
			si := ws.src_post[qi]
			vi := ws.view_conf[len(ws.src_pre) + qi]
			if !trace_event_equals(ws.src_items[si].ev, ws.view_items[vi].ev) || ws.view_items[vi].layer <= max_pre_layer {
				res_mask := h.ev.footprint.writes | h.ev.footprint.reads
				return Trace_Lens_Error{
					kind     = .Causal_Conflict,
					resource = u64(bits.trailing_zeros(res_mask)) if res_mask != 0 else 0,
					layer_a  = h.layer,
					layer_b  = ws.view_items[vi].layer,
				}
			}
		}
		ws.att_pos[hi] = max_pre_vi + 1
	}

	fnf_reset(&ws.fn_c)
	for pos in 0..=len(ws.view_items) {
		for hi in 0..<len(ws.src_items) {
			if !ws.src_items[hi].kept && ws.att_pos[hi] == pos {
				fnf_push(&ws.fn_c, ws.src_items[hi].ev)
			}
		}
		if pos < len(ws.view_items) {
			fnf_push(&ws.fn_c, ws.view_items[pos].ev)
		}
	}
	fnf_flatten_into(&ws.fn_c, out)
	return {}
}

trace_lens_put_into :: proc(ws: ^Trace_Lens_Workspace, L: ^Trace_Lens, src, view: []Trace_Event, out: ^[dynamic]Trace_Event, depth := 0) -> Trace_Lens_Error {
	if !L.valid || depth >= LENS_WS_MAX_DEPTH {
		return Trace_Lens_Error{kind = .Domain_Violation}
	}
	switch L.kind {
	case .Project:
		return project_put_into(ws, L, src, view, out)

	case .Map_Payload:
		fnf_normalize_into(&ws.fn_a, view)
		fnf_reset(&ws.fn_b)
		for &vl in ws.fn_a.layers {
			for ev in vl.events {
				rev := L.bwd_fn(L.user_data, ev)
				fnf_push(&ws.fn_b, rev)
				if len(rev.footprint.ext_reads) > 0 || len(rev.footprint.ext_writes) > 0 {
					e := rev
					trace_event_destroy(&e)
				}
			}
		}
		fnf_flatten_into(&ws.fn_b, out)
		return {}

	case .Rename_Resource:
		fnf_normalize_into(&ws.fn_a, view)
		fnf_reset(&ws.fn_b)
		for &vl in ws.fn_a.layers {
			for ev in vl.events {
				rev := trace_remap_event(ev, L.res_bwd, L.user_data)
				fnf_push(&ws.fn_b, rev)
				trace_event_destroy(&rev)
			}
		}
		fnf_flatten_into(&ws.fn_b, out)
		return {}

	case .Compose:
		if eg := trace_lens_get_into(ws, L.left, src, &ws.mid_s[depth], depth + 1); eg.kind != .None { return eg }
		if er := trace_lens_put_into(ws, L.right, ws.mid_s[depth][:], view, &ws.mid_upd[depth], depth + 1); er.kind != .None { return er }
		return trace_lens_put_into(ws, L.left, src, ws.mid_upd[depth][:], out, depth + 1)

	case .Parallel:
		fnf_normalize_into(&ws.fn_a, src)
		fnf_normalize_into(&ws.fn_b, view)
		clear_ev_vec(&ws.par_ls[depth])
		clear_ev_vec(&ws.par_rs[depth])
		clear_ev_vec(&ws.par_lv[depth])
		clear_ev_vec(&ws.par_rv[depth])

		for &sl in ws.fn_a.layers {
			for ev in sl.events {
				t := ev.footprint.reads | ev.footprint.writes
				if (t & L.left_mask) != 0 && (t & L.right_mask) == 0 {
					append(&ws.par_ls[depth], trace_event_fast_copy(ev))
				} else if (t & L.right_mask) != 0 && (t & L.left_mask) == 0 {
					append(&ws.par_rs[depth], trace_event_fast_copy(ev))
				} else {
					return Trace_Lens_Error{kind = .Causal_Conflict}
				}
			}
		}
		for &vl in ws.fn_b.layers {
			for ev in vl.events {
				t := ev.footprint.reads | ev.footprint.writes
				if (t & L.left_mask) != 0 && (t & L.right_mask) == 0 {
					append(&ws.par_lv[depth], trace_event_fast_copy(ev))
				} else if (t & L.right_mask) != 0 && (t & L.left_mask) == 0 {
					append(&ws.par_rv[depth], trace_event_fast_copy(ev))
				} else {
					return Trace_Lens_Error{kind = .Causal_Conflict, resource = u64(bits.trailing_zeros(t))}
				}
			}
		}

		if el := trace_lens_put_into(ws, L.left, ws.par_ls[depth][:], ws.par_lv[depth][:], &ws.mid_s[depth], depth + 1); el.kind != .None { return el }
		if er := trace_lens_put_into(ws, L.right, ws.par_rs[depth][:], ws.par_rv[depth][:], &ws.mid_upd[depth], depth + 1); er.kind != .None { return er }

		fnf_reset(&ws.fn_c)
		for ev in ws.mid_s[depth] { fnf_push(&ws.fn_c, ev) }
		for ev in ws.mid_upd[depth] { fnf_push(&ws.fn_c, ev) }
		fnf_flatten_into(&ws.fn_c, out)
		return {}
	}
	return Trace_Lens_Error{kind = .Domain_Violation}
}

trace_lens_put_ws :: proc(ws: ^Trace_Lens_Workspace, L: ^Trace_Lens, src, view: []Trace_Event, out: ^[dynamic]Trace_Event) -> Trace_Lens_Error {
	return trace_lens_put_into(ws, L, src, view, out, 0)
}

trace_lens_put :: proc(L: ^Trace_Lens, src, view: []Trace_Event) -> ([]Trace_Event, Trace_Lens_Error) {
	ws := lens_ws_init(max(16, len(src) + len(view)))
	defer lens_ws_destroy(&ws)
	out := make([dynamic]Trace_Event, 0, len(src) + len(view))
	err := trace_lens_put_into(&ws, L, src, view, &out, 0)
	if err.kind != .None {
		clear_ev_vec(&out)
		delete(out)
		return nil, err
	}
	return out[:], {}
}
