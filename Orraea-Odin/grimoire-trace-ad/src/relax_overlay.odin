package grimoire_trace_ad

// Hardened CoW Pomset_Rope overlay over an immutable raw discourse spine.
//
//  * The spine (events + R/W footprints) is never mutated.
//  * Every rope node carries a 4-mask summary: R, W, G (subtree_guard_mask), K (subtree_collapsed_mask).
//  * relax_pair turns an adjacent Seq pair into Par(A,B,witness) under fences:
//      - sibling guard poisoning   : (W_eff(B) & G(A)) | (W_eff(A) & G(B)) == 0
//      - cross-lens guard poisoning: G(phi) & K(prefix) == 0
//      - downstream observer fence : K(new) & R_eff(suffix) == 0
//      - upstream uniformity fence : G(phi) & W_eff(intervening) == 0   (ANCHORED)
//  * Nodes are persistent (path copying). Rollback/discharge are O(log n) path edits and the
//    overlay counts every summary recomputation so that "sibling_recomputed == 0" is a measurement.
//
// The fences are decided by the parent cbwa-v2 law_check_* procedures (imported read-only).

import cb "../../cbwa-v2/src"
import kt "../../kitsune-trace/src"

SCRATCH_BIT :: u64(1) << 34

Spine :: struct {
	n:   int,
	R:   [MAX_EV]u64,
	W:   [MAX_EV]u64,
	tag: [MAX_EV]u16, // op tag used in R2 keys
}

spine_from_doc :: proc(sp: ^Spine, d: ^Doc) {
	sp.n = int(d.n)
	for i in 0 ..< sp.n {
		ev := &d.ev[i]
		sp.tag[i] = u16(ev.op)
		switch ev.op {
		case .Mention:
			sp.R[i] = slot_bit(ev.slot)
			sp.W[i] = slot_bit(ev.slot) | REG_BIT
		case .Clarify:
			sp.R[i] = 0
			sp.W[i] = slot_bit(ev.slot)
		case .Pron:
			sp.R[i] = REG_BIT
			sp.W[i] = 0
		case .Role:
			sp.R[i] = slot_bit(ev.slot) | slot_bit(ev.slot2)
			sp.W[i] = REL_BIT
		case .Noise:
			sp.R[i] = 0
			sp.W[i] = SCRATCH_BIT
		}
	}
}

spine_conflict :: #force_inline proc "contextless" (sp: ^Spine, u, v: int) -> bool {
	return ((sp.W[u] & (sp.R[v] | sp.W[v])) | (sp.W[v] & sp.R[u])) != 0
}

// kind bits of the conflict between u and v: 1=RW 2=WR 4=WW
spine_conflict_kind :: #force_inline proc "contextless" (sp: ^Spine, u, v: int) -> u8 {
	k: u8
	if (sp.R[u] & sp.W[v]) != 0 {k |= 1}
	if (sp.W[u] & sp.R[v]) != 0 {k |= 2}
	if (sp.W[u] & sp.W[v]) != 0 {k |= 4}
	return k
}

spine_trace_events :: proc(sp: ^Spine, out: []kt.Trace_Event) {
	for i in 0 ..< sp.n {
		out[i] = kt.Trace_Event{op = sp.tag[i], event_id = u32(i), footprint = kt.footprint_make(sp.R[i], sp.W[i])}
	}
}

// ---- nodes --------------------------------------------------------------------------------
Node_Id :: distinct i32
NIL :: Node_Id(-1)

Node_Kind :: enum u8 {
	Leaf,
	Seq,
	Par,
}

Grounding :: enum u8 {
	Tautology,
	Anchored,
	Precondition,
}

Overlay_Err :: enum u8 {
	None,
	Causal_Conflict,
	Guard_Poisoned,
	Lens_Observer_Conflict,
	Invalid_Index,
	Cross_Par,
	Bad_Grounding,
	Anchor_Missing,
	Unsupported_Discharge,
	Not_Found,
}

Relax_Witness :: struct {
	law_id:         u32,
	guard_mask:     u64,
	collapsed_mask: u64,
	grounding:      Grounding,
	anchor_node_id: u32, // anchor EVENT id (stable across CoW)
	orig_seq_left:  u8, // 0: child a was the original left; 1: swapped
	is_derived:     bool, // exported precondition (IS_DERIVED = 1)
	discharged:     bool,
}

Node :: struct {
	kind:   Node_Kind,
	height: i16,
	wit:    i32,
	l, r:   Node_Id,
	ev:     i32,
	count:  i32,
	lo:     i32,
	R, W, G, K: u64,
	anch:   u64, // bloom of anchored witnesses in the subtree
}

Overlay :: struct {
	nodes:        [dynamic]Node,
	wits:         [dynamic]Relax_Witness,
	sp:           ^Spine,
	required_pre: u64,
	// instrumentation
	recomputed:         u64, // summary recomputations (all ops)
	sibling_recomputed: u64, // recomputations outside an edit's ancestor path (must stay 0)
	path_rebuilt:       u64,
	op_mark:            u64,
}

ov_init :: proc(o: ^Overlay, sp: ^Spine) {
	o.nodes = make([dynamic]Node, 0, 8192)
	o.wits = make([dynamic]Relax_Witness, 0, 512)
	o.sp = sp
	o.required_pre = 0
	o.recomputed = 0
	o.sibling_recomputed = 0
	o.path_rebuilt = 0
}

ov_reset :: proc(o: ^Overlay, sp: ^Spine) {
	clear(&o.nodes)
	clear(&o.wits)
	o.sp = sp
	o.required_pre = 0
	o.recomputed = 0
	o.sibling_recomputed = 0
	o.path_rebuilt = 0
}

ov_destroy :: proc(o: ^Overlay) {
	delete(o.nodes)
	delete(o.wits)
	o^ = {}
}

@(private = "file")
ov_h :: #force_inline proc(o: ^Overlay, id: Node_Id) -> i16 {
	if id == NIL {return 0}
	return o.nodes[id].height
}

ov_count :: #force_inline proc(o: ^Overlay, id: Node_Id) -> i32 {
	if id == NIL {return 0}
	return o.nodes[id].count
}

ov_mk_leaf :: proc(o: ^Overlay, ev: int) -> Node_Id {
	o.recomputed += 1
	append(&o.nodes, Node{kind = .Leaf, height = 1, wit = -1, l = NIL, r = NIL, ev = i32(ev), count = 1, lo = i32(ev), R = o.sp.R[ev], W = o.sp.W[ev]})
	return Node_Id(len(o.nodes) - 1)
}

@(private = "file")
ov_combine :: proc(o: ^Overlay, kind: Node_Kind, a, b: Node_Id, wit: i32) -> Node_Id {
	o.recomputed += 1
	na := o.nodes[a]
	nb := o.nodes[b]
	n := Node{
		kind   = kind,
		height = 1 + max(na.height, nb.height),
		wit    = wit,
		l      = a,
		r      = b,
		ev     = -1,
		count  = na.count + nb.count,
		lo     = na.lo,
		R      = na.R | nb.R,
		W      = na.W | nb.W,
		G      = na.G | nb.G,
		K      = na.K | nb.K,
		anch   = na.anch | nb.anch,
	}
	if kind == .Par && wit >= 0 {
		w := o.wits[wit]
		n.G |= w.guard_mask
		if !w.discharged {n.K |= w.collapsed_mask}
		if w.grounding == .Anchored {n.anch |= u64(1) << (u64(w.anchor_node_id) % 64)}
	}
	append(&o.nodes, n)
	return Node_Id(len(o.nodes) - 1)
}

ov_mk_seq :: proc(o: ^Overlay, a, b: Node_Id) -> Node_Id {
	if a == NIL {return b}
	if b == NIL {return a}
	return ov_combine(o, .Seq, a, b, -1)
}

@(private = "file")
ov_balance :: proc(o: ^Overlay, l, r: Node_Id) -> Node_Id {
	hl, hr := ov_h(o, l), ov_h(o, r)
	if hl > hr + 1 && o.nodes[l].kind == .Seq {
		ll, lr := o.nodes[l].l, o.nodes[l].r
		if ov_h(o, ll) >= ov_h(o, lr) {
			return ov_mk_seq(o, ll, ov_mk_seq(o, lr, r))
		} else if o.nodes[lr].kind == .Seq {
			lrl, lrr := o.nodes[lr].l, o.nodes[lr].r
			return ov_mk_seq(o, ov_mk_seq(o, ll, lrl), ov_mk_seq(o, lrr, r))
		}
	} else if hr > hl + 1 && o.nodes[r].kind == .Seq {
		rl, rr := o.nodes[r].l, o.nodes[r].r
		if ov_h(o, rr) >= ov_h(o, rl) {
			return ov_mk_seq(o, ov_mk_seq(o, l, rl), rr)
		} else if o.nodes[rl].kind == .Seq {
			rll, rlr := o.nodes[rl].l, o.nodes[rl].r
			return ov_mk_seq(o, ov_mk_seq(o, l, rll), ov_mk_seq(o, rlr, rr))
		}
	}
	return ov_mk_seq(o, l, r)
}

// AVL-balanced concatenation. Par nodes are atomic: descent only follows Seq spines.
ov_join :: proc(o: ^Overlay, a, b: Node_Id) -> Node_Id {
	if a == NIL {return b}
	if b == NIL {return a}
	ha, hb := ov_h(o, a), ov_h(o, b)
	if ha > hb + 1 && o.nodes[a].kind == .Seq {
		al, ar := o.nodes[a].l, o.nodes[a].r
		j := ov_join(o, ar, b)
		return ov_balance(o, al, j)
	} else if hb > ha + 1 && o.nodes[b].kind == .Seq {
		bl, br := o.nodes[b].l, o.nodes[b].r
		j := ov_join(o, a, bl)
		return ov_balance(o, j, br)
	}
	return ov_mk_seq(o, a, b)
}

// Persistent split by event count. err=true when k falls strictly inside a Par.
ov_split :: proc(o: ^Overlay, id: Node_Id, k: i32) -> (a, b: Node_Id, err: bool) {
	if id == NIL {return NIL, NIL, false}
	if k <= 0 {return NIL, id, false}
	n := o.nodes[id]
	if k >= n.count {return id, NIL, false}
	switch n.kind {
	case .Leaf:
		return id, NIL, false
	case .Par:
		return NIL, NIL, true
	case .Seq:
		lc := o.nodes[n.l].count
		if k == lc {return n.l, n.r, false}
		if k < lc {
			x, y, e := ov_split(o, n.l, k)
			if e {return NIL, NIL, true}
			return x, ov_join(o, y, n.r), false
		}
		x, y, e := ov_split(o, n.r, k - lc)
		if e {return NIL, NIL, true}
		return ov_join(o, n.l, x), y, false
	}
	return NIL, NIL, true
}

// ---- builders (different rope shapes over the same event sequence) ------------------------
Shape :: enum u8 {
	Balanced,
	Left_Deep,
	Right_Deep,
	Random,
	Incremental_Join, // AVL append one event at a time
}

ov_build :: proc(o: ^Overlay, lo, hi: int, shape: Shape, r: ^Rng) -> Node_Id {
	if hi <= lo {return NIL}
	if hi - lo == 1 {return ov_mk_leaf(o, lo)}
	switch shape {
	case .Balanced:
		mid := (lo + hi) / 2
		return ov_mk_seq(o, ov_build(o, lo, mid, shape, r), ov_build(o, mid, hi, shape, r))
	case .Left_Deep:
		acc := ov_mk_leaf(o, lo)
		for i in lo + 1 ..< hi {acc = ov_mk_seq(o, acc, ov_mk_leaf(o, i))}
		return acc
	case .Right_Deep:
		acc := ov_mk_leaf(o, hi - 1)
		for i := hi - 2; i >= lo; i -= 1 {acc = ov_mk_seq(o, ov_mk_leaf(o, i), acc)}
		return acc
	case .Random:
		mid := lo + 1 + rng_below(r, hi - lo - 1)
		return ov_mk_seq(o, ov_build(o, lo, mid, shape, r), ov_build(o, mid, hi, shape, r))
	case .Incremental_Join:
		acc := ov_mk_leaf(o, lo)
		for i in lo + 1 ..< hi {acc = ov_join(o, acc, ov_mk_leaf(o, i))}
		return acc
	}
	return NIL
}

// ---- plain Par (no relax witness): requires real footprint independence --------------------
ov_par_plain :: proc(o: ^Overlay, a, b: Node_Id) -> (Node_Id, Overlay_Err) {
	na, nb := o.nodes[a], o.nodes[b]
	// raw footprint conflict between branches
	if ((na.W & (nb.R | nb.W)) | (nb.W & na.R)) != 0 {return NIL, .Causal_Conflict}
	if cb.law_check_concurrent_guard(na.G, na.W | na.K, nb.G, nb.W | nb.K) != .None {return NIL, .Guard_Poisoned}
	return ov_combine(o, .Par, a, b, -1), .None
}

// ---- relax ---------------------------------------------------------------------------------
// Relax the adjacent pair of events (i, i+1) into Par(A, B, witness).
ov_relax_pair :: proc(o: ^Overlay, root: Node_Id, i: int, w: Relax_Witness) -> (Node_Id, Overlay_Err) {
	if i < 0 || i + 1 >= int(ov_count(o, root)) {return root, .Invalid_Index}
	L, rest, e1 := ov_split(o, root, i32(i))
	X, R, e2 := ov_split(o, rest, 2)
	if e1 || e2 {return root, .Cross_Par}
	if X == NIL || o.nodes[X].kind != .Seq {return root, .Cross_Par}
	aid, bid := o.nodes[X].l, o.nodes[X].r
	if o.nodes[aid].kind != .Leaf || o.nodes[bid].kind != .Leaf {return root, .Cross_Par}
	na, nb := o.nodes[aid], o.nodes[bid]

	// grounding
	switch w.grounding {
	case .Tautology:
		if w.guard_mask != 0 {return root, .Bad_Grounding}
	case .Anchored:
		ap := int(w.anchor_node_id)
		if ap >= i || ap < 0 {return root, .Anchor_Missing}
		_, interv, e3 := ov_split(o, L, i32(ap + 1))
		if e3 {return root, .Cross_Par}
		if interv != NIL {
			ni := o.nodes[interv]
			if (w.guard_mask & (ni.W | ni.K)) != 0 {return root, .Guard_Poisoned} // upstream uniformity fence
		}
	case .Precondition:
	}

	// sibling guard poisoning (concurrent Par branches)
	ag := na.G | w.guard_mask
	bg := nb.G | w.guard_mask
	if cb.law_check_concurrent_guard(ag, na.W | na.K, bg, nb.W | nb.K) != .None {return root, .Guard_Poisoned}

	// cross-lens guard poisoning: an earlier collapsed bit may not feed a later guard
	if L != NIL && cb.law_check_lens_observer(o.nodes[L].K, w.guard_mask) != .None {return root, .Lens_Observer_Conflict}

	// downstream observer fence
	if R != NIL {
		rn := o.nodes[R]
		if cb.law_check_lens_observer(w.collapsed_mask, rn.R | rn.G) != .None {return root, .Lens_Observer_Conflict}
	}

	w2 := w
	if w.grounding == .Precondition {
		w2.is_derived = true
		o.required_pre |= w.guard_mask
	}
	append(&o.wits, w2)
	par := ov_combine(o, .Par, aid, bid, i32(len(o.wits) - 1))
	return ov_join(o, ov_join(o, L, par), R), .None
}

// ---- path edits: rollback and discharge ---------------------------------------------------
Edit_Mode :: enum u8 {
	Rollback,
	Discharge,
}

@(private = "file")
ov_edit_rec :: proc(o: ^Overlay, id: Node_Id, pos: i32, mode: Edit_Mode, depth: ^int, found: ^bool) -> Node_Id {
	n := o.nodes[id]
	switch n.kind {
	case .Leaf:
		return id
	case .Par:
		if n.lo == pos && n.wit >= 0 && !found^ {
			found^ = true
			switch mode {
			case .Rollback:
				w := o.wits[n.wit]
				a, b := n.l, n.r
				if w.orig_seq_left == 1 {a, b = b, a}
				return ov_mk_seq(o, a, b)
			case .Discharge:
				w := o.wits[n.wit]
				w.discharged = true
				append(&o.wits, w)
				return ov_combine(o, .Par, n.l, n.r, i32(len(o.wits) - 1))
			}
		}
		return id
	case .Seq:
		lc := o.nodes[n.l].count
		if pos < n.lo + lc {
			depth^ += 1
			nl := ov_edit_rec(o, n.l, pos, mode, depth, found)
			if nl == n.l {return id}
			return ov_mk_seq_exact(o, nl, n.r)
		}
		depth^ += 1
		nr := ov_edit_rec(o, n.r, pos, mode, depth, found)
		if nr == n.r {return id}
		return ov_mk_seq_exact(o, n.l, nr)
	}
	return id
}

// path-copy Seq (no rebalancing: keeps the edit strictly on the ancestor path)
@(private = "file")
ov_mk_seq_exact :: proc(o: ^Overlay, a, b: Node_Id) -> Node_Id {
	return ov_combine(o, .Seq, a, b, -1)
}

ov_edit_par :: proc(o: ^Overlay, root: Node_Id, pos: int, mode: Edit_Mode) -> (Node_Id, Overlay_Err) {
	if root == NIL {return root, .Not_Found}
	mark := o.recomputed
	depth := 0
	found := false
	nr := ov_edit_rec(o, root, i32(pos), mode, &depth, &found)
	if !found {return root, .Not_Found}
	did := o.recomputed - mark
	// rebuilt nodes expected: one replaced Par/Seq node (+1 for the rebuilt target) plus the ancestors
	expected := u64(depth) + 1
	o.path_rebuilt += expected
	if did > expected {o.sibling_recomputed += did - expected}
	return nr, .None
}

ov_rollback :: proc(o: ^Overlay, root: Node_Id, pos: int) -> (Node_Id, Overlay_Err) {
	return ov_edit_par(o, root, pos, .Rollback)
}

// Discharge the lens-collapsed hole of an abstract Par once a concrete re-verification passed.
ov_discharge :: proc(o: ^Overlay, root: Node_Id, pos: int, concrete_ok: bool) -> (Node_Id, Overlay_Err) {
	if !concrete_ok {return root, .Unsupported_Discharge}
	return ov_edit_par(o, root, pos, .Discharge)
}

// fixed-capacity position list (keeps the append/read path free of heap allocation)
Poslist :: struct {
	n: int,
	v: [64]int,
}

poslist_add :: #force_inline proc "contextless" (p: ^Poslist, x: int) {
	if p.n < 64 {
		p.v[p.n] = x
		p.n += 1
	}
}

// positions of undischarged Par nodes whose collapsed mask hits `obs_r`
ov_collect_conflicts :: proc(o: ^Overlay, id: Node_Id, obs_r: u64, out: ^Poslist) {
	if id == NIL {return}
	n := o.nodes[id]
	if (n.K & obs_r) == 0 {return}
	switch n.kind {
	case .Leaf:
	case .Par:
		if n.wit >= 0 && !o.wits[n.wit].discharged && (o.wits[n.wit].collapsed_mask & obs_r) != 0 {
			poslist_add(out, int(n.lo))
		}
	case .Seq:
		ov_collect_conflicts(o, n.l, obs_r, out)
		ov_collect_conflicts(o, n.r, obs_r, out)
	}
}

// positions of Par nodes anchored at event `anchor`
ov_collect_anchored :: proc(o: ^Overlay, id: Node_Id, anchor: u32, out: ^[dynamic]int) {
	if id == NIL {return}
	n := o.nodes[id]
	if (n.anch & (u64(1) << (u64(anchor) % 64))) == 0 {return}
	switch n.kind {
	case .Leaf:
	case .Par:
		if n.wit >= 0 && o.wits[n.wit].grounding == .Anchored && o.wits[n.wit].anchor_node_id == anchor {
			append(out, int(n.lo))
		}
	case .Seq:
		ov_collect_anchored(o, n.l, anchor, out)
		ov_collect_anchored(o, n.r, anchor, out)
	}
}

// Retract/edit an anchor antecedent: every dependent Par snaps back to Seq via orig_seq_left.
ov_retract_anchor :: proc(o: ^Overlay, root: Node_Id, anchor: u32) -> (Node_Id, int) {
	tmp := make([dynamic]int, 0, 8, context.temp_allocator)
	ov_collect_anchored(o, root, anchor, &tmp)
	r := root
	n := 0
	for pos in tmp {
		nr, e := ov_rollback(o, r, pos)
		if e == .None {
			r = nr
			n += 1
		}
	}
	return r, n
}

Verify_Proc :: #type proc(user: rawptr, pos: int, appended_ev: int) -> bool

// Append an observer event after the rope. Undischarged collapsed holes the observer can read are
// re-verified concretely (discharge) or rolled back. Returns the new root and counts.
ov_append_event :: proc(o: ^Overlay, root: Node_Id, ev: int, verify: Verify_Proc, user: rawptr) -> (nr: Node_Id, discharged, rolled: int, err: Overlay_Err) {
	r := root
	obs_r := o.sp.R[ev] | o.sp.W[ev] // an observer reads (and a writer re-opens) collapsed bits
	if r != NIL && (o.nodes[r].K & obs_r) != 0 {
		tmp: Poslist
		ov_collect_conflicts(o, r, obs_r, &tmp)
		for pi in 0 ..< tmp.n {
			pos := tmp.v[pi]
			ok := verify != nil && verify(user, pos, ev)
			if ok {
				x, e := ov_discharge(o, r, pos, true)
				if e == .None {
					r = x
					discharged += 1
				}
			} else {
				x, e := ov_rollback(o, r, pos)
				if e == .None {
					r = x
					rolled += 1
				}
			}
		}
	}
	leaf := ov_mk_leaf(o, ev)
	return ov_join(o, r, leaf), discharged, rolled, .None
}

// ---- order, layers, cones, R2 keys ---------------------------------------------------------
// u < v are event positions. Ordered iff their lowest common ancestor is a Seq node.
ov_ordered :: proc(o: ^Overlay, root: Node_Id, u, v: int) -> bool {
	id := root
	for id != NIL {
		n := o.nodes[id]
		if n.kind == .Leaf {return false}
		lc := int(o.nodes[n.l].count)
		lo := int(n.lo)
		in_u_left := u < lo + lc
		in_v_left := v < lo + lc
		if in_u_left && in_v_left {
			id = n.l
		} else if !in_u_left && !in_v_left {
			id = n.r
		} else {
			return n.kind == .Seq
		}
	}
	return false
}

// Cartier-Foata layer of each event under the pomset order (Par pairs impose no edge).
ov_layers :: proc(o: ^Overlay, root: Node_Id, layers: []i32) -> int {
	n := int(ov_count(o, root))
	maxl := 0
	for v in 0 ..< n {
		l := i32(0)
		for u in 0 ..< v {
			if spine_conflict(o.sp, u, v) && ov_ordered(o, root, u, v) {
				if layers[u] + 1 > l {l = layers[u] + 1}
			}
		}
		layers[v] = l
		if int(l) + 1 > maxl {maxl = int(l) + 1}
	}
	return maxl
}

R2_Key :: struct {
	hash:     u64, // commutative multiset hash over canonical FNF cover edges
	presence: u64, // monotone 64-bit presence mask of edge classes
	edges:    int,
	layers:   int,
}

// Canonical FNF causal-edge key: edges (op_tag(u), op_tag(v), conflict_kind) between conflicting
// pairs in adjacent Foata layers. Depends only on the pomset, never on the rope shape.
ov_r2_key :: proc(o: ^Overlay, root: Node_Id) -> R2_Key {
	n := int(ov_count(o, root))
	lay: [MAX_EV]i32
	k: R2_Key
	k.layers = ov_layers(o, root, lay[:n])
	for v in 0 ..< n {
		for u in 0 ..< v {
			if lay[v] == lay[u] + 1 && spine_conflict(o.sp, u, v) && ov_ordered(o, root, u, v) {
				cls := hash_mix(u64(o.sp.tag[u]), hash_mix(u64(o.sp.tag[v]), u64(spine_conflict_kind(o.sp, u, v))))
				k.hash += cls
				k.presence |= u64(1) << (cls % 64)
				k.edges += 1
			}
		}
	}
	return k
}

// Dependency cone of `target`: all events that causally precede it.
ov_cone :: proc(o: ^Overlay, root: Node_Id, target: int, mark: ^[MAX_EV]bool) -> int {
	mark^ = {}
	mark[target] = true
	cnt := 1
	for v := target; v >= 0; v -= 1 {
		if !mark[v] {continue}
		for u in 0 ..< v {
			if !mark[u] && spine_conflict(o.sp, u, v) && ov_ordered(o, root, u, v) {
				mark[u] = true
				cnt += 1
			}
		}
	}
	return cnt
}

// in-order events (for structural equality checks)
ov_inorder :: proc(o: ^Overlay, id: Node_Id, out: ^[dynamic]i32) {
	if id == NIL {return}
	n := o.nodes[id]
	if n.kind == .Leaf {
		append(out, n.ev)
		return
	}
	ov_inorder(o, n.l, out)
	ov_inorder(o, n.r, out)
}

// pomset signature: in-order events plus, for every Par node, the (lo, count) of its two branches
ov_signature :: proc(o: ^Overlay, id: Node_Id, h: u64) -> u64 {
	if id == NIL {return h}
	n := o.nodes[id]
	if n.kind == .Leaf {return hash_mix(h, u64(n.ev) + 1)}
	hh := ov_signature(o, n.l, h)
	hh = ov_signature(o, n.r, hh)
	if n.kind == .Par {hh = hash_mix(hh, hash_mix(u64(n.lo), u64(n.count) + 0x77))}
	return hh
}
