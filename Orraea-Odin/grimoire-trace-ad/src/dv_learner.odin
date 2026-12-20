package grimoire_trace_ad

// Live autodidact learner: conjunction-term law hypotheses, backed by the cbwa-v2.5 governor.
//
//  * hypotheses are conjunctions of up to 3 generic context atoms (positive polarity);
//  * statistics come ONLY from paid oracle probes (target-blind: no gold on unprobed candidates);
//  * admission = Generality-Weighted MDL (net gain over description cost) + Wilson break-even test,
//    strict subsumption (a more general admitted term retires its specialisations);
//  * every admitted term is a cbwa Law_Record taken through proposer_socket_intake (forged /
//    non-terminating / negative-cost proposals are rejected by the governor);
//  * an Empirical (contingent) law is relaxed only as a sandbox probe with concrete re-verification;
//    after DISCHARGE_N clean verifications it is discharged (Auth_Proven) and trusted;
//  * windowed marginal rent (router_update_rent) evicts stale laws;
//  * a counterexample refutes a proven term (law_refute); refined children are admitted through
//    law_admit_rewrite only after the parent is refuted (Servois-style counterexample split).

import cb "../../cbwa-v2/src"
import "core:math"

Cand_Kind :: enum u8 {
	Reg  = 0,
	Eq   = 1,
	Role = 2,
}
NKIND :: 3

// Per-application economics used by the MDL admission rule (units; declared in the receipts).
GAIN :: [Cand_Kind]i64{.Reg = 6, .Eq = 30, .Role = 240}
LOSS :: [Cand_Kind]i64{.Reg = 16, .Eq = 90, .Role = 240}
DESC_COST :: i64(6) // description-length cost per atom
MIN_SUPPORT :: f32(6)
DISCHARGE_N :: 6
DECAY :: f32(0.985)
TAU_EVICT :: i64(120)
W_WARM :: u32(4)
SRC_ID :: u32(7)

Term :: struct {
	pos, neg: f32, // decayed outcome counts from probes
	law_id:   i32,
	active:   bool,
	proven:   bool,
	refuted:  bool,
	vok:      u16, // clean concrete verifications
	vfail:    u16,
}

// ---- lexicon bank (regime-specific cue meaning; snapshots enable restoration) --------------
LEX_TOK :: 6
Lex_Map :: struct {
	votes: [LEX_TOK][NTYPE]u16,
	ema:   f32,
	used:  bool,
}
LEX_BANK_N :: 4

Lex_Bank :: struct {
	maps:   [LEX_BANK_N]Lex_Map,
	active: int,
	n:      int,
}

lex_map_predict :: proc "contextless" (m: ^Lex_Map, tokidx: int) -> (t: u8, margin: u16) {
	if tokidx < 0 || tokidx >= LEX_TOK {return T_UNRES, 0}
	best, second: u16
	bt := -1
	for ty in 0 ..< NTYPE {
		v := m.votes[tokidx][ty]
		if v > best {
			second = best
			best = v
			bt = ty
		} else if v > second {
			second = v
		}
	}
	if bt < 0 {return T_UNRES, 0}
	return u8(bt), best - second
}

lex_predict :: proc "contextless" (b: ^Lex_Bank, tokidx: int) -> (t: u8, margin: u16) {
	return lex_map_predict(&b.maps[b.active], tokidx)
}

// A probe labels one cue token with its true type. Every snapshot's agreement is tracked; the
// best-agreeing snapshot becomes active, or a fresh snapshot is opened when none fits (shift).
lex_total_votes :: proc "contextless" (m: ^Lex_Map) -> int {
	t := 0
	for i in 0 ..< LEX_TOK {
		for j in 0 ..< NTYPE {t += int(m.votes[i][j])}
	}
	return t
}

// `clean` = the label comes from an exact clarification cue. Only clean probes drive snapshot
// selection and shift detection; noisy mention-cue labels merely add votes to the active map.
lex_probe :: proc(b: ^Lex_Bank, tokidx: int, truth: u8, clean: bool) {
	if tokidx < 0 || tokidx >= LEX_TOK || truth >= NTYPE {return}
	if b.n == 0 {
		b.n = 1
		b.active = 0
		b.maps[0].used = true
		b.maps[0].ema = 0.5
	}
	if clean {
		for i in 0 ..< b.n {
			m := &b.maps[i]
			p, mg := lex_map_predict(m, tokidx)
			hit: f32 = 0.5 // unknown token: neutral
			if p != T_UNRES && mg > 0 {hit = 1 if p == truth else 0}
			m.ema = 0.85 * m.ema + 0.15 * hit
		}
		best := b.active
		for i in 0 ..< b.n {
			if b.maps[i].ema > b.maps[best].ema + 0.08 {best = i}
		}
		b.active = best
		if b.maps[b.active].ema < 0.4 && lex_total_votes(&b.maps[b.active]) >= 12 {
			// nothing fits: open a new snapshot (or recycle the worst)
			if b.n < LEX_BANK_N {
				b.maps[b.n] = Lex_Map{used = true, ema = 0.5}
				b.active = b.n
				b.n += 1
			} else {
				worst := 0
				for i in 0 ..< b.n {
					if b.maps[i].ema < b.maps[worst].ema {worst = i}
				}
				b.maps[worst] = Lex_Map{used = true, ema = 0.5}
				b.active = worst
			}
		}
	}
	m := &b.maps[b.active]
	add := u16(2) if clean else u16(1)
	if m.votes[tokidx][truth] < 60000 {m.votes[tokidx][truth] += add}
}

// ---- answer calibration (evidence class -> empirical precision) ------------------------------
Ev_Class :: enum u8 {
	Single_Cue = 0,
	Vote_Weak = 1,
	Vote_Strong = 2,
	Clar_Alone = 3,
	Clar_Agree = 4,
	Clar_Conflict = 5,
}
NCLASS :: 6

Calib :: struct {
	ok, n: [NCLASS]f32,
}

V_CORRECT :: i64(60)
P_WRONG :: i64(180)
ANSWER_THRESHOLD :: f32(0.78) // break-even precision is P/(V+P) = 0.75, with a margin for estimation noise

calib_precision :: proc "contextless" (c: ^Calib, cls: Ev_Class) -> f32 {
	return (c.ok[cls] + 1.5) / (c.n[cls] + 2)
}

calib_update :: proc(c: ^Calib, cls: Ev_Class, correct: bool) {
	for k in 0 ..< NCLASS {
		c.ok[k] *= 0.995
		c.n[k] *= 0.995
	}
	c.n[cls] += 1
	if correct {c.ok[cls] += 1}
}

// ---- learner --------------------------------------------------------------------------------
Learner :: struct {
	terms:     [NKIND]map[u32]Term,
	active:    [NKIND][dynamic]u32, // active masks, ascending popcount (general first)
	reg:       cb.Law_Registry,
	cs:        cb.Conditioning_State,
	origins:   cb.Origin_Trust_Registry,
	receipts:  cb.Proposal_Receipt_Registry,
	prop_seq:  u64,
	lex:       Lex_Bank,
	calib:     Calib,
	frozen:    bool,
	no_children: bool, // F3-A arm C: no counterexample-split / rewrite descendants
	fires:     u64, // candidate evaluations (learner_fire calls)
	rewrites:  u32, // admissions through law_admit_rewrite (counterexample-split lineage)
	probes:    u32,
	admitted:  u32,
	evicted:   u32,
	refuted:   u32,
	discharged: u32,
	rejected:  u32,
	subsumed:  u32,
}

learner_init :: proc(L: ^Learner) {
	L^ = {}
	for k in 0 ..< NKIND {
		L.terms[k] = make(map[u32]Term)
		L.active[k] = make([dynamic]u32, 0, 16)
	}
	L.reg = cb.law_registry_init()
	L.cs = cb.cond_state_init(0)
	L.origins = cb.origin_trust_init()
	L.receipts = cb.proposal_receipts_init()
}

learner_destroy :: proc(L: ^Learner) {
	for k in 0 ..< NKIND {
		delete(L.terms[k])
		delete(L.active[k])
	}
	cb.law_registry_destroy(&L.reg)
	cb.cond_state_destroy(&L.cs)
	cb.origin_trust_destroy(&L.origins)
	cb.proposal_receipts_destroy(&L.receipts)
	L^ = {}
}

// read-only: first active general term whose atoms are all present (0 allocations)
learner_fire :: proc(L: ^Learner, kind: Cand_Kind, atoms: u32, m: ^Meter) -> (fired: bool, mask: u32, proven: bool) {
	L.fires += 1
	for am in L.active[kind] {
		meter_add(m, .Match_Attempt)
		if (atoms & am) == am {
			t, ok := L.terms[kind][am]
			if ok {return true, am, t.proven}
		}
	}
	return false, 0, false
}

@(private = "file")
wilson_lb :: proc(pos, n: f32) -> f32 {
	if n <= 0 {return 0}
	z := f32(1.28)
	p := pos / n
	den := 1 + z * z / n
	ctr := p + z * z / (2 * n)
	rad := z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
	return (ctr - rad) / den
}

@(private = "file")
popc :: #force_inline proc "contextless" (x: u32) -> i64 {
	return i64(popcount64(u64(x)))
}

@(private = "file")
term_admissible :: proc(kind: Cand_Kind, t: ^Term, mask: u32) -> bool {
	n := t.pos + t.neg
	if n < MIN_SUPPORT {return false}
	g := GAIN
	l := LOSS
	net := i64(t.pos) * g[kind] - i64(t.neg) * l[kind] - DESC_COST * popc(mask)
	if net <= 0 {return false}
	thr := f32(l[kind]) / f32(g[kind] + l[kind]) + 0.05
	return wilson_lb(t.pos, n) >= thr
}

@(private = "file")
insert_active :: proc(L: ^Learner, kind: Cand_Kind, mask: u32) {
	for am in L.active[kind] {
		if am == mask {return}
	}
	append(&L.active[kind], mask)
	// keep ascending by popcount (general first): insertion pass
	a := &L.active[kind]
	i := len(a) - 1
	for i > 0 && popc(a[i - 1]) > popc(a[i]) {
		a[i - 1], a[i] = a[i], a[i - 1]
		i -= 1
	}
}

@(private = "file")
remove_active :: proc(L: ^Learner, kind: Cand_Kind, mask: u32) {
	a := &L.active[kind]
	for i in 0 ..< len(a) {
		if a[i] == mask {
			ordered_remove(a, i)
			return
		}
	}
}

// Take a term through the governor. Returns the law id or -1 if the governor rejects it.
@(private = "file")
admit_term :: proc(L: ^Learner, kind: Cand_Kind, mask: u32) -> i32 {
	// counterexample-split lineage: a refuted general parent must exist for a refined child
	parent: i32 = -1
	best_pc := i64(99)
	for pm, pt in L.terms[kind] {
		if L.no_children {break}
		if pt.refuted && pt.law_id >= 0 && (pm & mask) == pm && pm != mask && popc(pm) < best_pc {
			best_pc = popc(pm)
			parent = pt.law_id
		}
	}
	if parent >= 0 {
		id, err := cb.law_admit_rewrite(&L.reg, &L.cs, u32(parent), cb.Formula_Id(1), 0, 32, 31)
		if err == .None {
			L.rewrites += 1
			return i32(id)
		}
	}
	L.prop_seq += 1
	prop := cb.Untrusted_Law_Proposal{
		source_id = SRC_ID,
		proposal_id = L.prop_seq,
		support_psi = cb.Formula_Id(1),
		guard_psi = cb.Formula_Id(1),
		measure_before = 32,
		measure_after = 31,
		attempt_cost = 2,
		acq_cost = 4,
	}
	res := cb.proposer_socket_intake(&L.reg, &L.cs, &L.origins, &L.receipts, SRC_ID, prop)
	if res.status != .Accepted {
		L.rejected += 1
		return -1
	}
	return i32(res.law_id)
}

@(private = "file")
reevaluate :: proc(L: ^Learner, kind: Cand_Kind) {
	// admission (ascending size so the most general admissible term wins)
	cand := make([dynamic]u32, 0, 64, context.temp_allocator)
	for mask, t in L.terms[kind] {
		tt := t
		// a refuted term may return once fresh evidence clears the (stricter) admission bar:
		// refutation is evidence about a window, not a permanent verdict (found by F1 T7)
		if !t.active && term_admissible(kind, &tt, mask) {append(&cand, mask)}
	}
	// ascending popcount, then mask for determinism
	for i in 1 ..< len(cand) {
		x := cand[i]
		j := i - 1
		for j >= 0 && (popc(cand[j]) > popc(x) || (popc(cand[j]) == popc(x) && cand[j] > x)) {
			cand[j + 1] = cand[j]
			j -= 1
		}
		cand[j + 1] = x
	}
	for mask in cand {
		// strict subsumption: a more general active term already covers it
		subsumed := false
		for am in L.active[kind] {
			if (am & mask) == am && am != mask {
				subsumed = true
				break
			}
		}
		if subsumed {continue}
		id := admit_term(L, kind, mask)
		if id < 0 {continue}
		t := L.terms[kind][mask]
		t.law_id = id
		t.active = true
		t.refuted = false
		t.proven = false
		t.vok = 0
		t.vfail = 0
		L.terms[kind][mask] = t
		insert_active(L, kind, mask)
		L.admitted += 1
		// retire strictly more specific active terms that this one covers
		retire := make([dynamic]u32, 0, 8, context.temp_allocator)
		for am in L.active[kind] {
			if (am & mask) == mask && am != mask {append(&retire, am)}
		}
		for rm in retire {
			rt := L.terms[kind][rm]
			rt.active = false
			L.terms[kind][rm] = rt
			remove_active(L, kind, rm)
			L.subsumed += 1
		}
	}
	// retire admitted terms whose evidence turned bad (counterexamples)
	bad := make([dynamic]u32, 0, 8, context.temp_allocator)
	gtab := GAIN
	ltab := LOSS
	for am in L.active[kind] {
		t := L.terms[kind][am]
		n := t.pos + t.neg
		if n >= MIN_SUPPORT && wilson_lb(t.pos, n) < f32(ltab[kind]) / f32(gtab[kind] + ltab[kind]) - 0.02 {append(&bad, am)}
	}
	for bm in bad {
		t := L.terms[kind][bm]
		t.active = false
		if t.law_id >= 0 {
			cb.law_refute(&L.reg, &L.cs, u32(t.law_id))
			t.refuted = true
			L.refuted += 1
		}
		L.terms[kind][bm] = t
		remove_active(L, kind, bm)
	}
}

// One paid oracle probe of a candidate: update every conjunction term the candidate satisfies.
learner_observe :: proc(L: ^Learner, kind: Cand_Kind, atoms: u32, label: bool, fired_mask: u32, m: ^Meter) {
	if L.frozen {return}
	meter_add(m, .Hyp_Update)
	m_ := &L.terms[kind]
	// decay (forgetting makes the learner plastic to regime shift)
	for k, &t in m_ {
		_ = k
		t.pos *= DECAY
		t.neg *= DECAY
	}
	// enumerate non-empty subsets of up to 3 set atoms
	idx: [16]u32
	ni := 0
	for b in u32(0) ..< 16 {
		if (atoms & (u32(1) << b)) != 0 {
			idx[ni] = u32(1) << b
			ni += 1
		}
	}
	upd :: proc(m_: ^map[u32]Term, mask: u32, label: bool) {
		t, ok := m_[mask]
		if !ok {t = Term{law_id = -1}}
		if label {t.pos += 1} else {t.neg += 1}
		m_[mask] = t
	}
	for i in 0 ..< ni {
		upd(m_, idx[i], label)
		for j in i + 1 ..< ni {
			upd(m_, idx[i] | idx[j], label)
			for k in j + 1 ..< ni {
				upd(m_, idx[i] | idx[j] | idx[k], label)
			}
		}
	}
	// outcome bookkeeping for the term that actually fired (rent, counterexamples)
	if fired_mask != 0 {
		if t, ok := L.terms[kind][fired_mask]; ok && t.law_id >= 0 {
			g := GAIN
			l := LOSS
			saved := g[kind] if label else -l[kind]
			rr := cb.router_update_rent(&L.reg.laws[t.law_id], saved, 2, W_WARM, TAU_EVICT)
			if rr.action == .Evicted {
				t.active = false
				L.terms[kind][fired_mask] = t
				remove_active(L, kind, fired_mask)
				L.evicted += 1
			}
			if !label && t.proven {
				// counterexample to a discharged law: refute it; refined children may follow
				cb.law_refute(&L.reg, &L.cs, u32(t.law_id))
				t.proven = false
				t.refuted = true
				t.active = false
				L.terms[kind][fired_mask] = t
				remove_active(L, kind, fired_mask)
				L.refuted += 1
			}
		}
	}
	reevaluate(L, kind)
}

// concrete re-verification outcome of a contingent term's relax (observable check, no oracle)
learner_note_verify :: proc(L: ^Learner, kind: Cand_Kind, mask: u32, ok: bool) {
	t, found := L.terms[kind][mask]
	if !found || t.law_id < 0 || t.proven {return}
	if ok {t.vok += 1} else {t.vfail += 1}
	if t.vok >= DISCHARGE_N && t.vfail == 0 {
		if cb.law_discharge(&L.reg, u32(t.law_id), true) == .None {
			t.proven = true
			L.discharged += 1
		}
	}
	L.terms[kind][mask] = t
}

// Retract every active law of one kind through the governor (F3-A arm D parent retraction).
learner_retract_kind :: proc(L: ^Learner, kind: Cand_Kind) -> int {
	n := 0
	for len(L.active[kind]) > 0 {
		am := L.active[kind][0]
		t := L.terms[kind][am]
		if t.law_id >= 0 {cb.law_refute(&L.reg, &L.cs, u32(t.law_id))}
		t.active = false
		t.refuted = true
		t.proven = false
		L.terms[kind][am] = t
		remove_active(L, kind, am)
		n += 1
	}
	return n
}

learner_active_count :: proc(L: ^Learner) -> int {
	n := 0
	for k in 0 ..< NKIND {n += len(L.active[k])}
	return n
}
