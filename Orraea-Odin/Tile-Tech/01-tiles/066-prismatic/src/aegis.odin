package prismatic

// O01 AEGIS, O02 APERTURE, O03 SPECTRUM. The fault model: at most k domains are faulty, and a faulty domain may
// flip any subset of its observations. Independent observations simply have domains of their own.
//
// A fault pattern e is possible exactly when it upsets the same checks as the evidence. A decision q in the row
// span reads support_value xor parity(support & e). So decoding a decision needs fault patterns only, never states.

ATOMS :: 4096 // fault patterns confined to one domain
FAULT_K :: 6

Atom :: struct { syndrome, obs: u64, domain, flip: u8, pad: [6]u8 }

Fault_Scratch :: struct {
	atom:  [ATOMS]Atom, // sorted by syndrome
	tmp:   [ATOMS]Atom,
	count: int,
	want:  u64,         // syndrome of the evidence
	support: u64,
	from:  [OBS_MAX]u64, // the checks and domains the table was built for
	dom:   [64]u64,
	checks: u32,
	builds, reuses: u32,
	ready: b32,
}

Explain :: struct {
	first, touched: u64,
	ways:    u32,
	seen:    [2]u32, // patterns that leave the decision as read / flip it
	work:    int,
	outcome: Outcome, // RESOLVED = enumeration complete
}

@(private)
atoms_build :: proc "contextless" (o: ^Observer, support: u64, s: ^Fault_Scratch) -> bool {
	dom: [64]u64
	for x, k in o.obs[:o.count] { if x.state == .LIVE { dom[x.domain] |= bit(k) } }
	same := bool(s.ready) && s.checks == o.checks && s.dom == dom
	s.want = 0
	for c, i in o.check[:o.checks] { s.want |= c.odd << uint(i); same &&= s.from[i] == c.from }
	if same {
		s.reuses += 1
		if s.support != support { for &a in s.atom[:s.count] { a.flip = u8(par(a.obs & support)) }; s.support = support }
		return true
	}
	s.count, s.support, s.ready, s.checks, s.dom = 0, support, false, o.checks, dom
	s.builds += 1
	for c, i in o.check[:o.checks] { s.from[i] = c.from }
	syn: [64]u64
	for c, i in o.check[:o.checks] { for m := c.from; m != 0; m &= m - 1 { syn[low(m)] |= bit(i) } }
	for all, d in dom {
		if all == 0 { continue }
		if pop(all) > 12 { return false }
		for sub := all; sub != 0; sub = (sub - 1) & all {
			if s.count >= ATOMS { return false }
			a := Atom{obs = sub, domain = u8(d), flip = u8(par(sub & support))}
			for m := sub; m != 0; m &= m - 1 { a.syndrome ~= syn[low(m)] }
			s.atom[s.count] = a
			s.count += 1
		}
	}
	// merge sort by syndrome, bottom up
	from, to := &s.atom, &s.tmp
	for w := 1; w < s.count; w <<= 1 {
		for lo := 0; lo < s.count; lo += 2 * w {
			mid, hi := min(lo + w, s.count), min(lo + 2 * w, s.count)
			i, j := lo, mid
			for k in lo..<hi { if i < mid && (j >= hi || from[i].syndrome <= from[j].syndrome) { to[k] = from[i]; i += 1 } else { to[k] = from[j]; j += 1 } }
		}
		from, to = to, from
	}
	if from != &s.atom { s.atom = from^ }
	s.ready = true
	return true
}

@(private)
atoms_find :: #force_inline proc "contextless" (s: ^Fault_Scratch, syn: u64) -> int {
	lo, hi := 0, s.count
	for lo < hi { m := (lo + hi) >> 1; if s.atom[m].syndrome < syn { lo = m + 1 } else { hi = m } }
	return lo
}

// Enumerates fault patterns of exactly w (exact) or at most w domains that explain the evidence. The last domain is
// looked up by syndrome instead of tried. Each set of domains with its flips is visited once.
faults_explain :: proc "contextless" (o: ^Observer, support: u64, w: int, exact: bool, s: ^Fault_Scratch, budget: int, quit_on_split := false) -> (e: Explain) {
	if w < 0 || w > FAULT_K { e.outcome = .UNSUPPORTED; return }
	if !atoms_build(o, support, s) { e.outcome = .CAPACITY_EXCEEDED; return }
	hit :: #force_inline proc "contextless" (e: ^Explain, obs: u64, flip: u8) {
		if e.ways == 0 { e.first = obs }
		if e.ways < 1 << 31 { e.ways += 1 }
		e.touched |= obs
		e.seen[flip] += 1
	}
	for size in (w if exact else 0)..=w {
		if size == 0 { if s.want == 0 { hit(&e, 0, 0) }; continue }
		at: [FAULT_K]int       // chosen atoms, by position; domains rise with depth to avoid repeats
		syn, obs: [FAULT_K + 1]u64
		flip: [FAULT_K + 1]u8
		top: [FAULT_K + 1]int  // highest domain chosen so far
		syn[0] = s.want
		top[0] = -1
		d := 0
		for d >= 0 {
			if d == size - 1 {
				for i := atoms_find(s, syn[d]); i < s.count && s.atom[i].syndrome == syn[d]; i += 1 {
					e.work += 1
					if int(s.atom[i].domain) > top[d] { hit(&e, obs[d] | s.atom[i].obs, flip[d] ~ s.atom[i].flip) }
				}
				e.work += 1
				if quit_on_split && e.seen[0] > 0 && e.seen[1] > 0 { return }
				if e.work > budget { e.outcome = .BUDGET_EXHAUSTED; return }
				d -= 1
				continue
			}
			i := at[d]
			for i < s.count && int(s.atom[i].domain) <= top[d] { i += 1 }
			if i >= s.count { at[d] = 0; d -= 1; continue }
			at[d] = i + 1
			a := s.atom[i]
			syn[d + 1], obs[d + 1], flip[d + 1], top[d + 1] = syn[d] ~ a.syndrome, obs[d] | a.obs, flip[d] ~ a.flip, int(a.domain)
			d += 1
		}
	}
	return
}

Verdict :: struct {
	outcome: Outcome,
	value:   u8,
	patterns: u32, // explanations found; all of them when RESOLVED
	work:    int,
}

// The decision q under at most k faulty domains, through fault patterns. Works for up to 64 state bits.
aegis_decide :: proc "contextless" (o: ^Observer, q: u64, k: int, s: ^Fault_Scratch, budget: int) -> (v: Verdict) {
	rest, support, value := basis_reduce(o, q)
	e := faults_explain(o, support, k, false, s, budget, rest == 0)
	v.work, v.patterns = e.work, e.ways
	if e.seen[0] > 0 && e.seen[1] > 0 { v.outcome = .AMBIGUOUS; return } // two explanations already disagree
	if e.outcome != .RESOLVED { v.outcome = e.outcome; return }
	if e.ways == 0 { v.outcome = .INCONSISTENT; return }
	if rest != 0 { v.outcome = .AMBIGUOUS; return }
	v.outcome, v.value = .RESOLVED, u8(value) ~ (1 if e.seen[1] > 0 else 0)
	return
}

// The same question by trying every state modulo what no observation can see. rank up to 24.
aegis_decide_states :: proc "contextless" (o: ^Observer, q: u64, k: int, budget: int) -> (v: Verdict) {
	r := observer_rank(o)
	if r > 24 { v.outcome = .CAPACITY_EXCEEDED; return }
	if 1 << uint(r) > budget { v.outcome = .BUDGET_EXHAUSTED; return }
	rest, _, _ := basis_reduce(o, q)
	col, live, dom := columns(o)
	wrong: u64 // observations the current state contradicts
	for x, i in o.obs[:o.count] { if x.state == .LIVE { wrong |= u64(x.parity) << uint(i) } }
	piv: [64]int
	np := 0
	for p := o.pivots; p != 0; p &= p - 1 { piv[np] = low(p); np += 1 }
	seen: [2]u32
	now: u64
	for g in 0..<1 << uint(r) {
		if g > 0 { j := piv[low(u64(g))]; wrong ~= col[j]; now ~= (q >> uint(j)) & 1 }
		if domains_hit(wrong & live, &dom) <= k { seen[now] += 1 }
		v.work += 1
	}
	v.patterns = seen[0] + seen[1]
	if v.patterns == 0 { v.outcome = .INCONSISTENT; return }
	if rest != 0 || (seen[0] > 0 && seen[1] > 0) { v.outcome = .AMBIGUOUS; return }
	v.outcome, v.value = .RESOLVED, 1 if seen[1] > 0 else 0
	return
}

Domains :: struct { shared: [64]u64, groups: int, single: u64 }

// col[j]: observations that read state bit j.
@(private)
columns :: proc "contextless" (o: ^Observer) -> (col: [64]u64, live: u64, dom: Domains) {
	by: [64]u64
	for x, k in o.obs[:o.count] {
		if x.state != .LIVE { continue }
		live |= bit(k)
		by[x.domain] |= bit(k)
		for m := x.mask; m != 0; m &= m - 1 { col[low(m)] |= bit(k) }
	}
	for b in by { if b != 0 && b & (b - 1) == 0 { dom.single |= b } else if b != 0 { dom.shared[dom.groups] = b; dom.groups += 1 } }
	return
}

@(private)
domains_hit :: #force_inline proc "contextless" (e: u64, d: ^Domains) -> (n: int) {
	n = pop(e & d.single)
	for g in d.shared[:d.groups] { if e & g != 0 { n += 1 } }
	return n
}

// --- distances ---

DIST_CONSTANT :: u8(255) // q = 0: no state change can alter it

Distance :: struct {
	witness: u64, // a state change that flips q and upsets only `exact` domains
	low, high: u8, // proven bounds; equal when exact
	outcome: Outcome,
	pad:     [5]u8,
	work:    int,
}

// Exact d_q for several decisions at once, over all changes of the seen part of the state. rank up to 24.
spectrum :: proc "contextless" (o: ^Observer, targets: []u64, out: []Distance, budget: int) -> Outcome {
	if len(out) < len(targets) || len(targets) > 64 { return .CAPACITY_EXCEEDED }
	r := observer_rank(o)
	if r > 24 { return .CAPACITY_EXCEEDED }
	if 1 << uint(r) > budget { return .BUDGET_EXHAUSTED }
	open: u64
	for q, i in targets {
		out[i] = {low = DIST_CONSTANT, high = DIST_CONSTANT}
		if q == 0 { continue }
		rest, _, _ := basis_reduce(o, q)
		if rest != 0 { out[i] = {witness = null_vector(o, low(rest))} } else { open |= bit(i) }
	}
	col, live, dom := columns(o)
	piv: [64]int
	np := 0
	for p := o.pivots; p != 0; p &= p - 1 { piv[np] = low(p); np += 1 }
	reads: [64]u64 // decisions that read pivot j
	for q, i in targets { if (open >> uint(i)) & 1 != 0 { for j in 0..<np { reads[j] |= ((q >> uint(piv[j])) & 1) << uint(i) } } }
	h, hit, flips: u64
	for g in 1..<1 << uint(r) {
		j := low(u64(g))
		h ~= bit(piv[j]); hit ~= col[piv[j]]; flips ~= reads[j]
		w := u8(domains_hit(hit & live, &dom))
		for f := flips; f != 0; f &= f - 1 { i := low(f); if w < out[i].high { out[i].high, out[i].low, out[i].witness = w, w, h } }
	}
	for &d in out[:len(targets)] { d.work = 1 << uint(r) }
	return .RESOLVED
}

// Lower bound without touching states: no set of fewer than `low` domains can hide a change of q. Exact when a
// smallest set is found within max_w. The witness is the state change it hides.
distance_bound :: proc "contextless" (o: ^Observer, q: u64, max_w: int, s: ^Fault_Scratch, budget: int) -> (d: Distance) {
	if q == 0 { d.low, d.high = DIST_CONSTANT, DIST_CONSTANT; return }
	rest, support, _ := basis_reduce(o, q)
	if rest != 0 { d.witness = null_vector(o, low(rest)); return }
	d.low, d.high = 1, DIST_CONSTANT
	col, live, dom := columns(o)
	for p := q & o.pivots; p != 0; p &= p - 1 { // any single pivot that flips q gives an upper bound
		j := low(p)
		if v := u8(domains_hit(col[j] & live, &dom)); v < d.high { d.high, d.witness = v, bit(j) }
	}
	clean := o^ // same checks, no evidence against any of them
	for &c in clean.check[:clean.checks] { c.odd = 0 }
	for w in 1..=min(max_w, FAULT_K) {
		e := faults_explain(&clean, support, w, true, s, budget)
		d.work += e.work
		if e.seen[1] > 0 {
			d.low, d.high = u8(w), u8(w)
			d.witness = hidden_change(o, s, w)
			return
		}
		if e.outcome != .RESOLVED { d.outcome = e.outcome; return }
		d.low = u8(w + 1)
	}
	if d.low < d.high { d.outcome = .BUDGET_EXHAUSTED }
	return
}

// The state change behind the first pattern of w domains that keeps every check and flips the decision.
@(private)
hidden_change :: proc "contextless" (o: ^Observer, s: ^Fault_Scratch, w: int) -> (h: u64) {
	at: [FAULT_K]int
	syn, obs: [FAULT_K + 1]u64
	flip: [FAULT_K + 1]u8
	top: [FAULT_K + 1]int
	top[0] = -1
	d := 0
	found: u64
	outer: for d >= 0 {
		if d == w - 1 {
			for i := atoms_find(s, syn[d]); i < s.count && s.atom[i].syndrome == syn[d]; i += 1 {
				if int(s.atom[i].domain) > top[d] && flip[d] ~ s.atom[i].flip != 0 { found = obs[d] | s.atom[i].obs; break outer }
			}
			d -= 1
			continue
		}
		i := at[d]
		for i < s.count && int(s.atom[i].domain) <= top[d] { i += 1 }
		if i >= s.count { at[d] = 0; d -= 1; continue }
		at[d] = i + 1
		a := s.atom[i]
		syn[d + 1], obs[d + 1], flip[d + 1], top[d + 1] = syn[d] ~ a.syndrome, obs[d] | a.obs, flip[d] ~ a.flip, int(a.domain)
		d += 1
	}
	// a change on the pivots whose rows read the pattern oddly
	for q := o.pivots; q != 0; q &= q - 1 { i := low(q); h |= par(o.from[i] & found) << uint(i) }
	return h
}
