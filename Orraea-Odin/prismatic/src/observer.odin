package prismatic

// P01 OBSERVER, P02 NULLSPACE, P03 TARGET, P07 REPAIR.
// The live observations span a reduced basis: each pivot column appears in exactly one row. Every row remembers
// which observations it is the sum of. An observation that adds no rank gives a check: a set of observations whose
// masks cancel. Its recorded parities must cancel too; when they do not, the check is a contradiction certificate.

OBS_MAX :: 64

Obs_State :: enum u8 { FREE, LIVE, RETIRED, QUARANTINED }

Obs :: struct {
	mask, receipt: u64,
	epoch:         u32,
	instrument:    u16,
	domain:        u8, // 0..63; observations of one domain can fail together
	parity:        u8,
	state:         Obs_State,
	pad:           [7]u8,
}

Check :: struct { from: u64, odd: u64 } // odd = 1: contradiction

Observer :: struct {
	obs:     [OBS_MAX]Obs, // evidence is never overwritten, only marked
	count:   u32,
	n:       u32,
	pivots:  u64,          // columns that have a row
	row:     [64]u64,      // by pivot column
	from:    [64]u64,      // observations that sum to the row
	value:   u64,          // observed parity of each row, by pivot column
	check:   [OBS_MAX]Check,
	checks:  u32,
	pad:     u32,
}

Admit :: enum u8 { INDEPENDENT, REDUNDANT, CONTRADICTION, REFUSED_CAPACITY, REFUSED_INPUT }

observer_init :: proc "contextless" (o: ^Observer, n: int) -> Outcome {
	o^ = {}
	if n < 1 || n > 64 { return .CAPACITY_EXCEEDED }
	o.n = u32(n)
	return .RESOLVED
}

// Subtracts every row whose pivot occurs in m. One pass is enough because rows hold no other pivots.
basis_reduce :: #force_inline proc "contextless" (o: ^Observer, m: u64) -> (rest, from, value: u64) {
	rest = m
	for p := m & o.pivots; p != 0; p &= p - 1 {
		i := low(p)
		rest ~= o.row[i]
		from ~= o.from[i]
		value ~= (o.value >> uint(i)) & 1
	}
	return
}

@(private)
basis_add :: proc "contextless" (o: ^Observer, k: int) -> Admit {
	x := &o.obs[k]
	rest, from, value := basis_reduce(o, x.mask)
	from ~= bit(k)
	value ~= u64(x.parity)
	if rest == 0 {
		o.check[o.checks] = {from, value}
		o.checks += 1
		return .CONTRADICTION if value != 0 else .REDUNDANT
	}
	p := low(rest)
	for q := o.pivots; q != 0; q &= q - 1 {
		i := low(q)
		if (o.row[i] >> uint(p)) & 1 != 0 { o.row[i] ~= rest; o.from[i] ~= from; o.value ~= value << uint(i) }
	}
	o.pivots |= bit(p)
	o.row[p], o.from[p] = rest, from
	o.value = o.value & ~bit(p) | value << uint(p)
	return .INDEPENDENT
}

observe :: proc "contextless" (o: ^Observer, x: Obs) -> (a: Admit, id: int) {
	if o.count >= OBS_MAX { return .REFUSED_CAPACITY, -1 }
	if x.mask & ~ones(int(o.n)) != 0 || x.parity > 1 || x.domain > 63 { return .REFUSED_INPUT, -1 }
	id = int(o.count)
	o.obs[id] = x
	o.obs[id].state = .LIVE
	o.count += 1
	return basis_add(o, id), id
}

observer_rebuild :: proc "contextless" (o: ^Observer) {
	o.pivots, o.value, o.checks = 0, 0, 0
	o.row, o.from, o.check = {}, {}, {}
	for k in 0..<int(o.count) { if o.obs[k].state == .LIVE { _ = basis_add(o, k) } }
}

// Takes one observation out of use without rebuilding. The record stays.
observer_retire :: proc "contextless" (o: ^Observer, k: int, to: Obs_State) -> bool {
	if k < 0 || k >= int(o.count) || o.obs[k].state != .LIVE || (to != .RETIRED && to != .QUARANTINED) { return false }
	o.obs[k].state = to
	for i in 0..<o.checks {
		c := o.check[i]
		if (c.from >> uint(k)) & 1 == 0 { continue }
		// a check holds it: subtract that check wherever the observation is used, then drop the check
		for &d in o.check[:o.checks] { if (d.from >> uint(k)) & 1 != 0 { d.from ~= c.from; d.odd ~= c.odd } }
		for q := o.pivots; q != 0; q &= q - 1 {
			j := low(q)
			if (o.from[j] >> uint(k)) & 1 != 0 { o.from[j] ~= c.from; o.value ~= c.odd << uint(j) }
		}
		o.checks -= 1
		o.check[i] = o.check[o.checks]
		o.check[o.checks] = {}
		return true
	}
	// no check: the rank drops by one
	lead := -1
	for q := o.pivots; q != 0; q &= q - 1 {
		j := low(q)
		if (o.from[j] >> uint(k)) & 1 == 0 { continue }
		if lead < 0 { lead = j; continue }
		o.row[j] ~= o.row[lead]
		o.from[j] ~= o.from[lead]
		o.value ~= ((o.value >> uint(lead)) & 1) << uint(j)
	}
	if lead >= 0 { o.pivots &= ~bit(lead); o.row[lead], o.from[lead] = 0, 0; o.value &= ~bit(lead) }
	return true
}

observer_window :: proc "contextless" (o: ^Observer, oldest: u32) -> (retired: int) {
	for k in 0..<int(o.count) { if o.obs[k].state == .LIVE && o.obs[k].epoch < oldest { _ = observer_retire(o, k, .RETIRED); retired += 1 } }
	return retired
}

observer_rank :: proc "contextless" (o: ^Observer) -> int { return pop(o.pivots) }

contradiction :: proc "contextless" (o: ^Observer) -> (from: u64, found: bool) {
	for c in o.check[:o.checks] { if c.odd != 0 { return c.from, true } }
	return 0, false
}

// A state difference no live observation can see, made from free column f.
null_vector :: proc "contextless" (o: ^Observer, f: int) -> (h: u64) {
	h = bit(f)
	for q := o.pivots; q != 0; q &= q - 1 { i := low(q); if (o.row[i] >> uint(f)) & 1 != 0 { h |= bit(i) } }
	return h
}

nullspace :: proc "contextless" (o: ^Observer, out: ^[64]u64) -> (dim: int) {
	for f := ones(int(o.n)) & ~o.pivots; f != 0; f &= f - 1 { out[dim] = null_vector(o, low(f)); dim += 1 }
	return dim
}

// Decision "parity(q & x) xor offset". Assumes free states and correct observations; faults are AEGIS's business.
Decision :: struct {
	support: u64, // observations that add up to q
	witness: u64, // h with A h = 0 and q h = 1
	open:    u64, // what is missing: q modulo the basis
	outcome: Outcome,
	value:   u8,
	pad:     [6]u8,
}

target_query :: proc "contextless" (o: ^Observer, q: u64, offset: u8 = 0) -> (d: Decision) {
	if q & ~ones(int(o.n)) != 0 || offset > 1 { d.outcome = .UNSUPPORTED; return }
	if from, bad := contradiction(o); bad { d.outcome = .INCONSISTENT; d.support = from; return }
	rest, from, value := basis_reduce(o, q)
	d.open = rest
	if rest == 0 { d.outcome, d.support, d.value = .RESOLVED, from, u8(value) ~ offset; return }
	d.outcome = .AMBIGUOUS
	d.witness = null_vector(o, low(rest))
	return
}

// --- independent checks against the original records ---

verify_support :: proc "contextless" (o: ^Observer, q: u64, support: u64, value: u8) -> bool {
	m, v := q, u64(value)
	for s := support; s != 0; s &= s - 1 {
		x := o.obs[low(s)]
		if x.state != .LIVE { return false }
		m ~= x.mask
		v ~= u64(x.parity)
	}
	return m == 0 && v == 0
}

verify_contradiction :: proc "contextless" (o: ^Observer, from: u64) -> bool { return from != 0 && verify_support(o, 0, from, 1) }

verify_witness :: proc "contextless" (o: ^Observer, q, h: u64) -> bool {
	for x in o.obs[:o.count] { if x.state == .LIVE && par(x.mask & h) != 0 { return false } }
	return par(q & h) == 1
}

// --- repair ---

Repair :: struct {
	suspects: u64,  // observations that some admissible explanation blames
	blamed:   u64,  // the one explanation, when there is only one
	ways:     u32,  // explanations within the budget
	size:     u8,   // faulty domains in the smallest explanation
	outcome:  Outcome, // RESOLVED: unique; AMBIGUOUS: several; INCONSISTENT: none within the budget
	pad:      [2]u8,
}

// Lists every set of at most k faulty domains that explains all contradictions. Blame is only certain when a
// single explanation exists within the budget, larger ones included.
repair_locate :: proc "contextless" (o: ^Observer, k: int, s: ^Fault_Scratch, budget: int) -> (r: Repair) {
	if _, bad := contradiction(o); !bad { r.outcome = .RESOLVED; return }
	e := faults_explain(o, 0, k, false, s, budget)
	if e.outcome != .RESOLVED { r.outcome = e.outcome; return }
	if e.ways == 0 { r.outcome = .INCONSISTENT; return }
	dom: u64
	for z := e.first; z != 0; z &= z - 1 { dom |= bit(int(o.obs[low(z)].domain)) }
	r.suspects, r.ways, r.size = e.touched, e.ways, u8(pop(dom)) // smaller sets are tried first
	if e.ways == 1 { r.outcome, r.blamed = .RESOLVED, e.first } else { r.outcome = .AMBIGUOUS }
	return
}

// Quarantines a uniquely blamed set and proves that what is left agrees. Evidence stays on record. When the blame
// is shared nothing is touched: the caller should reread the suspects.
repair_apply :: proc "contextless" (o: ^Observer, r: Repair) -> bool {
	if r.outcome != .RESOLVED || r.blamed == 0 { return false }
	keep := o^
	for s := r.blamed; s != 0; s &= s - 1 { _ = observer_retire(o, low(s), .QUARANTINED) }
	if _, bad := contradiction(o); bad { o^ = keep; return false }
	return true
}
