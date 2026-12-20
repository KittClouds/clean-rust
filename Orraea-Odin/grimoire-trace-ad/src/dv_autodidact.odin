package grimoire_trace_ad

// Resolvers and the DV-Trace-AD autodidact system.
//
//   DR0     Frozen Local Extractor           (regime-A cue meaning, own clause only)
//   DR1     Enlarged Local Window            (probe-calibrated lexicon, +-2 paragraph window)
//   DR3     Exact Repeated-Surface Register  (k=1 nearest clarification + competing-binding abstention)
//   Eager   Always-On Eager Relaxation       (relax/bind every candidate, no learning, no abstention)
//   Offline Equal-Budget Offline Discovery   (same learner, same probe budget, spent up front, then frozen)
//   DV      Rent_Gated_DV_Trace_AD           (online learner; rent-gated, shift-adaptive probing)
//
// Policies see only the observable layer. The oracle is reached only through paid probes.

import df "../../dragonfly-spanner/src"

// ---- Dragonfly Layer-2 demand gate ---------------------------------------------------------
RULE_REP :: u32(1)
RULE_CLAR :: u32(2)
RULE_ROLE_A :: u32(3)
RULE_ROLE_P :: u32(4)
RULE_TRAIL :: u32(5)

Gate :: struct {
	arena:  df.Pattern_Arena,
	prog:   df.Program,
	sc:     df.Scratch,
	out:    df.Matches,
	region: [1]df.Region,
	ok:     bool,
	n:      [6]int, // matches per rule id of the last scan
}

GATE_LIMITS :: df.Compile_Limits{
	max_rules        = 256,
	max_instructions = 65_536,
	max_match_tokens = 1024,
	max_repetition   = 1024,
	max_depth        = 64,
}

gate_init :: proc(g: ^Gate) -> df.Compile_Error {
	g.arena = df.pat_arena_init()
	a := &g.arena
	surf := df.pat_class(a, CLS_SURF)
	rep := df.pat_seq(a, []df.Pat_Id{df.pat_bind(a, 0, surf), df.pat_gap(a, 0, 40), df.pat_eq(a, 0)})
	clar := df.pat_seq(a, []df.Pat_Id{df.pat_class(a, CLS_SURF), df.pat_class(a, CLS_DESIG), df.pat_class(a, CLS_THE), df.pat_class(a, CLS_CUE)})
	role_a := df.pat_seq(a, []df.Pat_Id{df.pat_class(a, CLS_SURF), df.pat_class(a, CLS_VERB), df.pat_class(a, CLS_SURF)})
	role_p := df.pat_seq(a, []df.Pat_Id{df.pat_class(a, CLS_SURF), df.pat_class(a, CLS_WAS), df.pat_class(a, CLS_VERB), df.pat_class(a, CLS_BY), df.pat_class(a, CLS_SURF)})
	trail := df.pat_seq(a, []df.Pat_Id{df.pat_class(a, CLS_SURF), df.pat_class(a, CLS_TRAIL)})
	rules := []df.Rule{
		{id = RULE_REP, pattern = rep},
		{id = RULE_CLAR, pattern = clar},
		{id = RULE_ROLE_A, pattern = role_a},
		{id = RULE_ROLE_P, pattern = role_p},
		{id = RULE_TRAIL, pattern = trail},
	}
	prog, cerr := df.compile_program(rules, a, GATE_LIMITS)
	g.ok = cerr.status == .Ok
	g.prog = prog
	g.sc = df.scratch_init()
	g.out = df.matches_init()
	return cerr
}

gate_destroy :: proc(g: ^Gate) {
	df.matches_destroy(&g.out)
	df.scratch_destroy(&g.sc)
	df.program_destroy(&g.prog)
	df.pat_arena_destroy(&g.arena)
}

// Scan the whole document once. Bills every token scanned and every dispatched match.
gate_scan :: proc(g: ^Gate, d: ^Doc, m: ^Meter) {
	g.n = {}
	if !g.ok || d.ntok == 0 {return}
	g.region[0] = df.Region{first = 0, end = u32(d.ntok)}
	input := df.Prepared_Input{tokens = d.tok[:d.ntok], regions = g.region[:], normalization = 1, generation = 1}
	err := df.scan(&g.prog, &input, &g.sc, &g.out)
	meter_add(m, .Scan_Token, u64(d.ntok))
	if err.status != .Ok {return}
	for rec in g.out.records {
		if rec.rule < 6 {g.n[rec.rule] += 1}
	}
	meter_add(m, .Dispatch, u64(len(g.out.records)))
}

// ---- lanes and atoms -----------------------------------------------------------------------
Lanes :: struct {
	mc:   [MAX_SLOT]i32, // mention counts
	cc:   [MAX_SLOT]i32, // clarify counts
	mi:   [MAX_SLOT][MAX_EV]i16,
	ci:   [MAX_SLOT][MAX_EV]i16,
	pron_total: i32,
}

build_lanes :: proc(d: ^Doc, l: ^Lanes) {
	l^ = {}
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		switch ev.op {
		case .Mention:
			s := ev.slot
			l.mi[s][l.mc[s]] = i16(i)
			l.mc[s] += 1
		case .Clarify:
			s := ev.slot
			l.ci[s][l.cc[s]] = i16(i)
			l.cc[s] += 1
		case .Pron:
			l.pron_total += 1
		case .Role, .Noise:
		}
	}
}

// atom bit layout for EQ candidates
EA_CLAR :: u32(1) << 0
EA_BETW0 :: u32(1) << 1
EA_BETW1 :: u32(1) << 2
EA_BETW2P :: u32(1) << 3
EA_ADJ :: u32(1) << 4
EA_SAMEPARA :: u32(1) << 5
EA_ORD1 :: u32(1) << 6
EA_ORD2 :: u32(1) << 7
EA_ORD3 :: u32(1) << 8
EA_TRAIL_EQ :: u32(1) << 9
EA_TRAIL_NE :: u32(1) << 10
EA_CUE_AGREE :: u32(1) << 11
EA_CUE_CONFLICT :: u32(1) << 12
EA_MULTI_CLAR :: u32(1) << 13
EA_X_BEFORE :: u32(1) << 14
EA_LANE_DIVERSE :: u32(1) << 15

eq_atoms :: proc(d: ^Doc, l: ^Lanes, m, x: int) -> u32 {
	em, ex := &d.ev[m], &d.ev[x]
	s := em.slot
	lo, hi := min(m, x), max(m, x)
	// same-slot mentions strictly between
	between := 0
	for k in 0 ..< int(l.mc[s]) {
		e := int(l.mi[s][k])
		if e > lo && e < hi {between += 1}
	}
	a: u32
	if ex.op == .Clarify {a |= EA_CLAR}
	if between == 0 {a |= EA_BETW0} else if between == 1 {a |= EA_BETW1} else {a |= EA_BETW2P}
	if hi - lo == 1 {a |= EA_ADJ}
	if em.para == ex.para {a |= EA_SAMEPARA}
	if ex.op == .Clarify {
		switch ex.ord {
		case 1: a |= EA_ORD1
		case 2: a |= EA_ORD2
		case 3: a |= EA_ORD3
		}
	}
	xt := ex.trail if ex.op == .Mention else u16(0)
	if (em.trail != 0) == (xt != 0) {a |= EA_TRAIL_EQ} else {a |= EA_TRAIL_NE}
	if em.cue != 0 && ex.cue != 0 {
		if em.cue == ex.cue {a |= EA_CUE_AGREE} else {a |= EA_CUE_CONFLICT}
	}
	if l.cc[s] >= 2 {a |= EA_MULTI_CLAR}
	if x < m {a |= EA_X_BEFORE}
	// lane diversity: at least two distinct cue tokens among the lane's mentions
	first: u16 = 0
	div := false
	for k in 0 ..< int(l.mc[s]) {
		c := d.ev[l.mi[s][k]].cue
		if c == 0 {continue}
		if first == 0 {first = c} else if c != first {div = true}
	}
	if div {a |= EA_LANE_DIVERSE}
	return a
}

// ROLE atoms (two spurious atoms are included on purpose: the learner must discover relevance)
RA_BY :: u32(1) << 0
RA_S1_SEEN :: u32(1) << 1
RA_S2_SEEN :: u32(1) << 2
RA_BOTH_SEEN :: u32(1) << 3
RA_NEITHER_SEEN :: u32(1) << 4
RA_S1_CLAR_BEFORE :: u32(1) << 5
RA_IDX_ODD :: u32(1) << 6
RA_PARA_EVEN :: u32(1) << 7
RA_FIRST_ROLE :: u32(1) << 8

role_atoms :: proc(d: ^Doc, r: int) -> u32 {
	ev := &d.ev[r]
	a: u32
	if ev.by {a |= RA_BY}
	s1, s2, c1 := false, false, false
	first_role := true
	for i in 0 ..< r {
		e := &d.ev[i]
		if e.op == .Mention && e.slot == ev.slot {s1 = true}
		if e.op == .Mention && e.slot == ev.slot2 {s2 = true}
		if e.op == .Clarify && e.slot == ev.slot {c1 = true}
		if e.op == .Role {first_role = false}
	}
	if s1 {a |= RA_S1_SEEN}
	if s2 {a |= RA_S2_SEEN}
	if s1 && s2 {a |= RA_BOTH_SEEN}
	if !s1 && !s2 {a |= RA_NEITHER_SEEN}
	if c1 {a |= RA_S1_CLAR_BEFORE}
	if r % 2 == 1 {a |= RA_IDX_ODD}
	if ev.para % 2 == 0 {a |= RA_PARA_EVEN}
	if first_role {a |= RA_FIRST_ROLE}
	return a
}

// REG atoms: causal (only the prefix and the pair itself are visible when the relax is decided)
GA_PREV_PRON :: u32(1) << 0
GA_RECENT_PRON :: u32(1) << 1
GA_PRON_SEEN :: u32(1) << 2
GA_BOTH_FIRST :: u32(1) << 3
GA_SAMEPARA :: u32(1) << 4
GA_CUE_BOTH_ABSENT :: u32(1) << 5
GA_PARA_START :: u32(1) << 6
GA_ROLE_SEEN :: u32(1) << 7
GA_LATE_PARA :: u32(1) << 8
GA_IDX_ODD :: u32(1) << 9

reg_atoms :: proc(d: ^Doc, i: int) -> u32 {
	// pair is events (i-1, i)
	a: u32
	if i >= 2 && d.ev[i - 2].op == .Pron {a |= GA_PREV_PRON}
	pron_seen, role_seen := false, false
	for k in 0 ..< i - 1 {
		if d.ev[k].op == .Pron {
			pron_seen = true
			if i - 1 - k <= 4 {a |= GA_RECENT_PRON}
		}
		if d.ev[k].op == .Role {role_seen = true}
	}
	if pron_seen {a |= GA_PRON_SEEN}
	if role_seen {a |= GA_ROLE_SEEN}
	f1, f2 := true, true
	for k in 0 ..< i - 1 {
		if d.ev[k].op == .Mention && d.ev[k].slot == d.ev[i - 1].slot {f1 = false}
		if d.ev[k].op == .Mention && d.ev[k].slot == d.ev[i].slot {f2 = false}
	}
	if f1 && f2 {a |= GA_BOTH_FIRST}
	if d.ev[i - 1].para == d.ev[i].para {a |= GA_SAMEPARA}
	if d.ev[i - 1].cue == 0 && d.ev[i].cue == 0 {a |= GA_CUE_BOTH_ABSENT}
	if i - 1 == 0 || d.ev[i - 2].para != d.ev[i - 1].para {a |= GA_PARA_START}
	if d.ev[i].para >= 3 {a |= GA_LATE_PARA}
	if i % 2 == 1 {a |= GA_IDX_ODD}
	return a
}

// ---- system ----------------------------------------------------------------------------------
System_Kind :: enum u8 {
	DR0     = 0,
	DR1     = 1,
	DR3     = 2,
	Eager   = 3,
	Offline = 4,
	DV      = 5,
}
SYSTEM_NAMES :: [System_Kind]string{.DR0 = "DR0", .DR1 = "DR1", .DR3 = "DR3", .Eager = "Eager", .Offline = "Offline", .DV = "DV-Trace-AD"}

System :: struct {
	kind:     System_Kind,
	L:        Learner,
	meter:    Meter,
	gate:     ^Gate,
	rng:      Rng,
	budget:   u32, // remaining oracle probes
	spent:    u32,
	learning: bool,
	per_doc:  int, // fixed probe rate (Offline / DR calibration)
	dis_ema:  f32, // disagreement EMA (DV adaptive probing)
	ov:       Overlay,
	sp:       Spine,
	docs:     int,
	unsound:  int, // committed relax/links later refuted by the oracle on probe (DV audit)
	// F3-A arm switches and audit counters (oracle-side; never read by a decision)
	bar_reg:       bool, // effect bar: no REG relaxation may fire, whatever law proposes it
	sham_reg_pct:  int, // >0: a label-independent sham fires REG relaxations at this rate
	noise_pct:     int, // injected wrong-type witness rate on type/lexicon probes
	par_committed: int, // REG relaxations that survived to the end of the document
	par_unsound:   int, // ... of which the exact oracle says do not commute
	eq_fired:      int,
	eq_wrong:      int,
	eq_proven_fired: int,
	eq_proven_wrong: int,
}

probe_truth :: proc(S: ^System, truth: u8) -> u8 {
	if S.noise_pct > 0 && truth < NTYPE && rng_chance(&S.rng, S.noise_pct, 100) {
		return u8((int(truth) + 1 + rng_below(&S.rng, NTYPE - 1)) % NTYPE)
	}
	return truth
}

system_init :: proc(S: ^System, kind: System_Kind, gate: ^Gate, seed: u64, budget: u32) {
	S^ = {}
	S.kind = kind
	S.gate = gate
	S.rng = rng_make(seed, u64(kind) + 77)
	S.budget = budget
	learner_init(&S.L)
	ov_init(&S.ov, &S.sp)
	S.dis_ema = 0.5
	switch kind {
	case .DV:
		S.learning = true
	case .Offline, .DR1, .DR3, .Eager:
		S.learning = true
		S.per_doc = 3
	case .DR0:
	}
}

system_destroy :: proc(S: ^System) {
	learner_destroy(&S.L)
	ov_destroy(&S.ov)
}

// ---- per-document answers and scores --------------------------------------------------------
NO_QUERY :: u8(8)

Answers :: struct {
	typ:  [MAX_EV]u8, // type answer, T_UNRES = abstain, NO_QUERY = not a type query
	pos:  [MAX_EV]u8, // role: predicted agent position 0/1, 2 = n/a
}

Cell :: struct {
	nq, correct, wrong, abstain: int,
}

cell_add :: proc(c: ^Cell, truth_ok: bool, abstain: bool) {
	c.nq += 1
	if abstain {c.abstain += 1} else if truth_ok {c.correct += 1} else {c.wrong += 1}
}

Score :: struct {
	all:       Cell,
	mention:   Cell,
	pron:      Cell,
	role:      Cell,
	twin_m:    Cell, // mention queries whose entity belongs to an identical-twin pair
	trail_m:   Cell, // mention queries on super-entity (trail) mentions
	poly_m:    Cell, // mention queries on polysemous surfaces
	passive_r: Cell, // passive (role-reversed) clauses
	docs:      int,
	meter:     Meter,
	probes:    u32,
	wrong_commit_tw: int, // wrong answers on twin entities (leaks)
}

score_doc :: proc(sc: ^Score, d: ^Doc, ans: ^Answers) {
	sc.docs += 1
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		tr := &d.tr[i]
		switch ev.op {
		case .Mention:
			a := ans.typ[i]
			ab := a == T_UNRES
			ok := a == tr.qtype
			cell_add(&sc.all, ok, ab)
			cell_add(&sc.mention, ok, ab)
			e := int(tr.ent)
			if e >= 0 && d.ent_twin[e] {
				cell_add(&sc.twin_m, ok, ab)
				if !ab && !ok {sc.wrong_commit_tw += 1}
			}
			if ev.trail != 0 {cell_add(&sc.trail_m, ok, ab)}
			if LEX.alt_t[ev.surf] != T_NONE {cell_add(&sc.poly_m, ok, ab)}
		case .Pron:
			if tr.ent < 0 {continue}
			a := ans.typ[i]
			ab := a == T_UNRES
			ok := a == tr.qtype
			cell_add(&sc.all, ok, ab)
			cell_add(&sc.pron, ok, ab)
		case .Role:
			ok := ans.pos[i] == tr.agent_pos
			cell_add(&sc.all, ok, false)
			cell_add(&sc.role, ok, false)
			if tr.agent_pos == 1 {cell_add(&sc.passive_r, ok, false)}
		case .Clarify, .Noise:
		}
	}
}

utility :: proc(sc: ^Score) -> i64 {
	return V_CORRECT * i64(sc.all.correct) - P_WRONG * i64(sc.all.wrong) - i64(meter_units(sc.meter))
}

// ---- helpers --------------------------------------------------------------------------------
@(private = "file")
tokidx :: #force_inline proc "contextless" (cue: u16) -> int {
	if cue < u16(TOK_CUE_BASE) {return -1}
	return int(cue) - int(TOK_CUE_BASE)
}

@(private = "file")
referent_of :: proc(d: ^Doc, p: int) -> int {
	for i := p - 1; i >= 0; i -= 1 {
		if d.ev[i].op == .Mention {return i}
	}
	return -1
}

@(private = "file")
init_answers :: proc(a: ^Answers, d: ^Doc) {
	for i in 0 ..< int(d.n) {
		a.typ[i] = NO_QUERY
		a.pos[i] = 2
		switch d.ev[i].op {
		case .Mention, .Pron:
			a.typ[i] = T_UNRES
		case .Role:
			a.pos[i] = 0
		case .Clarify, .Noise:
		}
	}
}

@(private = "file")
fill_pron :: proc(d: ^Doc, a: ^Answers) {
	for i in 0 ..< int(d.n) {
		if d.ev[i].op == .Pron {
			r := referent_of(d, i)
			a.typ[i] = a.typ[r] if r >= 0 else T_UNRES
		}
	}
}

// ---- DR0 -------------------------------------------------------------------------------------
@(private = "file")
run_dr0 :: proc(S: ^System, d: ^Doc, a: ^Answers) {
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		switch ev.op {
		case .Mention:
			meter_add(&S.meter, .Scan_Token, u64(ev.ntok))
			meter_add(&S.meter, .Dispatch)
			ti := tokidx(ev.cue)
			if ti >= 0 && ti < NTYPE {a.typ[i] = u8(ti)} // frozen regime-A meaning
		case .Role:
			meter_add(&S.meter, .Scan_Token, u64(ev.ntok))
			meter_add(&S.meter, .Dispatch)
		case .Pron, .Clarify, .Noise:
		}
	}
	fill_pron(d, a)
}

// ---- DR1 -------------------------------------------------------------------------------------
@(private = "file")
run_dr1 :: proc(S: ^System, d: ^Doc, a: ^Answers) {
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		if ev.op == .Role {
			meter_add(&S.meter, .Scan_Token, u64(ev.ntok))
			meter_add(&S.meter, .Dispatch)
			continue
		}
		if ev.op != .Mention {continue}
		votes: [NTYPE]int
		for j in 0 ..< int(d.n) {
			e2 := &d.ev[j]
			if abs(int(e2.para) - int(ev.para)) > 2 {continue}
			meter_add(&S.meter, .Scan_Token, u64(e2.ntok))
			if (e2.op == .Mention || e2.op == .Clarify) && e2.slot == ev.slot {
				t, mg := lex_predict(&S.L.lex, tokidx(e2.cue))
				if t != T_UNRES && mg > 0 {votes[t] += 1}
			}
		}
		meter_add(&S.meter, .Dispatch)
		best, bt := 0, -1
		for t in 0 ..< NTYPE {
			if votes[t] > best {
				best = votes[t]
				bt = t
			}
		}
		if bt >= 0 {a.typ[i] = u8(bt)}
	}
	fill_pron(d, a)
}

// ---- DR3 -------------------------------------------------------------------------------------
@(private = "file")
run_dr3 :: proc(S: ^System, d: ^Doc, a: ^Answers) {
	meter_add(&S.meter, .Scan_Token, u64(d.ntok)) // one pass builds the repeated-surface register
	lanes: Lanes
	build_lanes(d, &lanes)
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		if ev.op == .Role {meter_add(&S.meter, .Dispatch);continue}
		if ev.op != .Mention {continue}
		meter_add(&S.meter, .Dispatch)
		s := ev.slot
		// nearest clarification witness (k=1) with competing-binding abstention
		first_ct: u8 = T_UNRES
		compete := false
		for k in 0 ..< int(lanes.cc[s]) {
			c := &d.ev[lanes.ci[s][k]]
			t, mg := lex_predict(&S.L.lex, tokidx(c.cue))
			if t == T_UNRES || mg == 0 {continue}
			if first_ct == T_UNRES {first_ct = t} else if first_ct != t {compete = true}
		}
		if lanes.cc[s] > 0 {
			if !compete && first_ct != T_UNRES {a.typ[i] = first_ct}
			continue
		}
		// no clarification: lane cues must agree
		ct: u8 = T_UNRES
		for k in 0 ..< int(lanes.mc[s]) {
			m2 := &d.ev[lanes.mi[s][k]]
			t, mg := lex_predict(&S.L.lex, tokidx(m2.cue))
			if t == T_UNRES || mg == 0 {continue}
			if ct == T_UNRES {ct = t} else if ct != t {compete = true}
		}
		if !compete && ct != T_UNRES {a.typ[i] = ct}
	}
	fill_pron(d, a)
}

// ---- union-find over events -----------------------------------------------------------------
@(private = "file")
uf_find :: proc "contextless" (p: ^[MAX_EV]i16, x: int) -> int {
	r := x
	for int(p[r]) != r {r = int(p[r])}
	c := x
	for int(p[c]) != r {
		nx := int(p[c])
		p[c] = i16(r)
		c = nx
	}
	return r
}

// ---- Trace systems: Offline / Eager / DV -------------------------------------------------------
Stream_Ctx :: struct {
	d:    ^Doc,
	keys: Keys,
	m:    ^Meter,
}

@(private = "file")
verify_stream :: proc(user: rawptr, pos: int, appended_ev: int) -> bool {
	c := cast(^Stream_Ctx)user
	meter_add(c.m, .Verify)
	return oracle_commutes_adjacent(c.d, &c.keys, pos, appended_ev + 1)
}

Probe_Item :: struct {
	kind:  u8, // 0 reg, 1 eq, 2 role, 3 type
	a, b:  i16,
	atoms: u32,
	fired: bool,
	fmask: u32,
}

MAX_POOL :: 384

Pool :: struct {
	n: int,
	v: [MAX_POOL]Probe_Item,
}

pool_add :: #force_inline proc "contextless" (p: ^Pool, it: Probe_Item) {
	if p.n < MAX_POOL {
		p.v[p.n] = it
		p.n += 1
	}
}

@(private = "file")
classify_group :: proc(S: ^System, d: ^Doc, root: int, uf: ^[MAX_EV]i16, a: ^Answers, m: int) -> (typ: u8, cls: Ev_Class, have: bool) {
	// gather evidence of the group containing event m
	votes: [NTYPE]int
	nv := 0
	clar_t: u8 = T_UNRES
	clar_conflict := false
	nclar := 0
	for j in 0 ..< int(d.n) {
		e2 := &d.ev[j]
		if e2.op != .Mention && e2.op != .Clarify {continue}
		if uf_find(uf, j) != root {continue}
		meter_add(&S.meter, .Evidence_Read)
		t, mg := lex_predict(&S.L.lex, tokidx(e2.cue))
		if t == T_UNRES || mg == 0 {continue}
		if e2.op == .Clarify {
			nclar += 1
			if clar_t == T_UNRES {clar_t = t} else if clar_t != t {clar_conflict = true}
		} else {
			votes[t] += 1
			nv += 1
		}
	}
	_ = a
	if clar_conflict {return T_UNRES, .Clar_Conflict, false}
	best, second := 0, 0
	bt := -1
	for t in 0 ..< NTYPE {
		if votes[t] > best {
			second = best
			best = votes[t]
			bt = t
		} else if votes[t] > second {
			second = votes[t]
		}
	}
	if clar_t != T_UNRES {
		if nv == 0 {return clar_t, .Clar_Alone, true}
		if bt == int(clar_t) && best > second {return clar_t, .Clar_Agree, true}
		return clar_t, .Clar_Conflict, true
	}
	if nv == 0 {return T_UNRES, .Single_Cue, false}
	if best == second {return T_UNRES, .Vote_Weak, false}
	if nv == 1 {return u8(bt), .Single_Cue, true}
	if best - second >= 2 {return u8(bt), .Vote_Strong, true}
	return u8(bt), .Vote_Weak, true
}

run_trace :: proc(S: ^System, d: ^Doc, a: ^Answers) {
	meter := &S.meter
	n := int(d.n)
	gate_scan(S.gate, d, meter)
	lanes: Lanes
	build_lanes(d, &lanes)
	spine_from_doc(&S.sp, d)
	ov_reset(&S.ov, &S.sp)
	ctx := Stream_Ctx{d = d, m = meter}
	observable_keys(d, &ctx.keys)
	okeys: Keys
	oracle_keys(d, &okeys)

	pool: Pool
	eager := S.kind == .Eager
	use_laws := S.kind == .Offline || S.kind == .DV

	// ---- 1. stream the document through the overlay, deciding REG relaxations online ----
	root := NIL
	paired_until := -1
	for i in 0 ..< n {
		nr, dd, rb, _ := ov_append_event(&S.ov, root, i, verify_stream, &ctx)
		root = nr
		meter_add(meter, .Fnf_Edge, 2)
		meter_add(meter, .Rollback, u64(rb))
		// bookkeeping of discharge/rollback outcomes on the laws that produced those relaxes
		_ = dd
		if i >= 1 && i - 1 > paired_until && d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot {
			atoms := reg_atoms(d, i)
			fired, fmask := true, u32(0)
			proven := false
			if use_laws {fired, fmask, proven = learner_fire(&S.L, .Reg, atoms, meter)}
			_ = proven
			if use_laws {
				if S.bar_reg {
					// effect bar: the candidate is not considered at all (no firing, no probe, no disagreement signal)
					continue
				} else if S.sham_reg_pct > 0 {
					fired = hash_mix(d.seed, u64(i) * 31 + 7) % 100 < u64(S.sham_reg_pct)
					fmask = 0
				}
			}
			pool_add(&pool, Probe_Item{kind = 0, a = i16(i - 1), b = i16(i), atoms = atoms, fired = fired, fmask = fmask})
			if fired {
				x, e := ov_relax_pair(&S.ov, root, i - 1, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
				if e == .None {
					root = x
					paired_until = i
					meter_add(meter, .Relax)
				}
			}
		}
	}
	// oracle-side audit of surviving relaxations (diagnostic only)
	for i in 1 ..< n {
		if d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot && !ov_ordered(&S.ov, root, i - 1, i) {
			S.par_committed += 1
			if !oracle_commutes_adjacent(d, &okeys, i - 1) {S.par_unsound += 1}
		}
	}

	// ---- 2. EQ candidates: every (mention, clarify) and (mention, mention) pair in a lane ----
	uf: [MAX_EV]i16
	for i in 0 ..< n {uf[i] = i16(i)}
	for s in 0 ..< int(d.n_slot) {
		for ka in 0 ..< int(lanes.mc[s]) {
			m := int(lanes.mi[s][ka])
			// mention-mention pairs (each unordered pair once)
			for kb in ka + 1 ..< int(lanes.mc[s]) {
				x := int(lanes.mi[s][kb])
				eq_candidate(S, d, &lanes, &uf, &pool, meter, m, x, eager, use_laws)
			}
			for kc in 0 ..< int(lanes.cc[s]) {
				x := int(lanes.ci[s][kc])
				eq_candidate(S, d, &lanes, &uf, &pool, meter, m, x, eager, use_laws)
			}
		}
	}

	// ---- 3. ROLE candidates ----
	for i in 0 ..< n {
		if d.ev[i].op != .Role {continue}
		atoms := role_atoms(d, i)
		fired := false
		fmask: u32 = 0
		if use_laws {fired, fmask, _ = learner_fire(&S.L, .Role, atoms, meter)}
		pool_add(&pool, Probe_Item{kind = 2, a = i16(i), atoms = atoms, fired = fired, fmask = fmask})
		if fired {a.pos[i] = 1}
		meter_add(meter, .Dispatch)
	}

	// ---- 4. answers ----
	for i in 0 ..< n {
		if d.ev[i].op != .Mention {continue}
		root_i := uf_find(&uf, i)
		t, cls, have := classify_group(S, d, root_i, &uf, a, i)
		if !have {continue}
		if eager {
			a.typ[i] = t
			continue
		}
		if calib_precision(&S.L.calib, cls) >= ANSWER_THRESHOLD {a.typ[i] = t}
		pool_add(&pool, Probe_Item{kind = 3, a = i16(i), atoms = u32(cls), fired = true, fmask = u32(t)})
	}
	fill_pron(d, a)

	// ---- 5. cone reads for every answered query (the evidence a causal reader must consult) ----
	// Primary billing: one summary-mask descent per query (the rope summaries exist so that a query
	// does not traverse its cone). The full cone size is metered separately as a sensitivity counter.
	mark: [MAX_EV]bool
	hgt := u64(S.ov.nodes[root].height) if root != NIL else 0
	meter_add(meter, .Index_Update, u64(n)) // lane index construction
	for i in 0 ..< n {
		op := d.ev[i].op
		if op == .Mention || op == .Pron || op == .Role {
			c := ov_cone(&S.ov, root, i, &mark)
			meter_add(meter, .Cone_Read, u64(c))
			meter_add(meter, .Evidence_Read, hgt)
		}
	}

	// ---- 6. learning: paid oracle probes (DV online; Offline up front) ----
	if S.learning && S.budget > 0 {
		k := probe_count(S)
		for _ in 0 ..< k {
			if S.budget == 0 || pool.n == 0 {break}
			// stratified draw: a uniform kind among the non-empty kinds, then a uniform item of it
			kinds: [4]int
			nk := 0
			for ki in 0 ..< 4 {
				for pj in 0 ..< pool.n {
					if int(pool.v[pj].kind) == ki {
						kinds[nk] = ki
						nk += 1
						break
					}
				}
			}
			if nk == 0 {break}
			want := kinds[rng_below(&S.rng, nk)]
			cnt := 0
			for pj in 0 ..< pool.n {
				if int(pool.v[pj].kind) == want {cnt += 1}
			}
			pick := rng_below(&S.rng, cnt)
			it: Probe_Item
			ci := 0
			for pj in 0 ..< pool.n {
				if int(pool.v[pj].kind) == want {
					if ci == pick {
						it = pool.v[pj]
						break
					}
					ci += 1
				}
			}
			S.budget -= 1
			S.spent += 1
			S.L.probes += 1
			meter_add(meter, .Oracle_Probe)
			dis := false
			switch it.kind {
			case 0:
				label := oracle_commutes_adjacent(d, &okeys, int(it.a))
				learner_observe(&S.L, .Reg, it.atoms, label, it.fmask if it.fired else 0, meter)
				dis = it.fired != label
			case 1:
				label := d.tr[it.a].ent == d.tr[it.b].ent
				learner_observe(&S.L, .Eq, it.atoms, label, it.fmask if it.fired else 0, meter)
				dis = it.fired != label
				if it.fired && !label {S.unsound += 1}
			case 2:
				label := d.tr[it.a].agent_pos == 1
				learner_observe(&S.L, .Role, it.atoms, label, it.fmask if it.fired else 0, meter)
				dis = it.fired != label
			case 3:
				// calibration + lexicon probe on a mention query
				m := int(it.a)
				truth := probe_truth(S, d.tr[m].qtype)
				correct := truth == u8(it.fmask)
				calib_update(&S.L.calib, Ev_Class(it.atoms), correct)
				ti := tokidx(d.ev[m].cue)
				lex_probe(&S.L.lex, ti, truth, false) // mention cues are noisy labels
				dis = !correct
			}
			S.dis_ema = 0.9 * S.dis_ema + 0.1 * (1 if dis else 0)
		}
	}
	// lexicon probes on exact clarification cues (clean labels) at the same per-probe price
	if S.learning && S.budget > 0 && S.kind != .Eager {
		k := 0
		if S.kind == .DV {k = 1 if S.dis_ema < 0.2 else 2} else {k = 1}
		for _ in 0 ..< k {
			if S.budget == 0 {break}
			// pick a clarify event with a cue
			cands := make([dynamic]int, 0, 8, context.temp_allocator)
			for i in 0 ..< n {
				if d.ev[i].op == .Clarify {append(&cands, i)}
			}
			if len(cands) == 0 {break}
			c := cands[rng_below(&S.rng, len(cands))]
			S.budget -= 1
			S.spent += 1
			S.L.probes += 1
			meter_add(meter, .Oracle_Probe)
			lex_probe(&S.L.lex, tokidx(d.ev[c].cue), probe_truth(S, d.tr[c].qtype), true)
		}
	}
}

@(private = "file")
probe_count :: proc(S: ^System) -> int {
	switch S.kind {
	case .DV:
		// rent-gated: spend more when predictions disagree with labels (shift / novelty), else maintain
		if S.dis_ema > 0.25 {return 6}
		if S.dis_ema > 0.12 {return 3}
		return 1
	case .Offline, .DR1, .DR3:
		return S.per_doc
	case .DR0, .Eager:
		return 0
	}
	return 0
}

@(private = "file")
eq_candidate :: proc(S: ^System, d: ^Doc, lanes: ^Lanes, uf: ^[MAX_EV]i16, pool: ^Pool, meter: ^Meter, m, x: int, eager, use_laws: bool) {
	atoms := eq_atoms(d, lanes, m, x)
	fired := false
	fmask: u32 = 0
	proven := false
	if eager {
		fired = true
	} else if use_laws {
		fired, fmask, proven = learner_fire(&S.L, .Eq, atoms, meter)
	}
	pool_add(pool, Probe_Item{kind = 1, a = i16(m), b = i16(x), atoms = atoms, fired = fired, fmask = fmask})
	if !fired {return}
	rm, rx := uf_find(uf, m), uf_find(uf, x)
	if rm == rx {return}
	S.eq_fired += 1
	wrong_link := d.tr[m].ent != d.tr[x].ent
	if wrong_link {S.eq_wrong += 1}
	if proven {
		S.eq_proven_fired += 1
		if wrong_link {S.eq_proven_wrong += 1}
	}
	meter_add(meter, .Relax)
	if !proven && !eager {
		// concrete re-verification: the merge must not unify conflicting clarifications or lane types
		meter_add(meter, .Verify)
		ok := !merge_conflicts(S, d, uf, rm, rx)
		if use_laws {learner_note_verify(&S.L, .Eq, fmask, ok)}
		if !ok {
			meter_add(meter, .Rollback)
			return
		}
	}
	uf[rm] = i16(rx)
}

@(private = "file")
merge_conflicts :: proc(S: ^System, d: ^Doc, uf: ^[MAX_EV]i16, ra, rb: int) -> bool {
	ta, tb: u8 = T_UNRES, T_UNRES
	trail_a, trail_b := false, false
	for j in 0 ..< int(d.n) {
		e := &d.ev[j]
		if e.op != .Clarify && e.op != .Mention {continue}
		r := uf_find(uf, j)
		if r != ra && r != rb {continue}
		if e.op == .Mention && e.trail != 0 {
			if r == ra {trail_a = true} else {trail_b = true}
		}
		if e.op == .Clarify {
			t, mg := lex_predict(&S.L.lex, tokidx(e.cue))
			if t == T_UNRES || mg == 0 {continue}
			if r == ra {ta = t} else {tb = t}
		}
	}
	if ta != T_UNRES && tb != T_UNRES && ta != tb {return true}
	if trail_a != trail_b {return true}
	return false
}

// ---- dispatch ---------------------------------------------------------------------------------
system_run_doc :: proc(S: ^System, d: ^Doc, a: ^Answers) {
	init_answers(a, d)
	S.docs += 1
	switch S.kind {
	case .DR0:
		run_dr0(S, d, a)
	case .DR1:
		dr_calibrate(S, d)
		run_dr1(S, d, a)
	case .DR3:
		dr_calibrate(S, d)
		run_dr3(S, d, a)
	case .Eager:
		// eager has no laws: its lexicon comes from the same equal-budget calibration as DR1/DR3
		dr_calibrate(S, d)
		run_trace(S, d, a)
	case .Offline, .DV:
		run_trace(S, d, a)
	}
	free_all(context.temp_allocator)
}

// DR1/DR3 spend their (equal) probe budget on lexicon calibration: clean clarification cues first.
@(private = "file")
dr_calibrate :: proc(S: ^System, d: ^Doc) {
	if S.budget == 0 {return}
	for _ in 0 ..< S.per_doc {
		if S.budget == 0 {break}
		cands := make([dynamic]int, 0, 8, context.temp_allocator)
		for i in 0 ..< int(d.n) {
			if d.ev[i].op == .Clarify {append(&cands, i)}
		}
		if len(cands) == 0 {
			// no exact cue in this document: fall back to a noisy mention cue
			for i in 0 ..< int(d.n) {
				if d.ev[i].op == .Mention && d.ev[i].cue != 0 {append(&cands, i)}
			}
		}
		if len(cands) == 0 {break}
		c := cands[rng_below(&S.rng, len(cands))]
		S.budget -= 1
		S.spent += 1
		S.L.probes += 1
		meter_add(&S.meter, .Oracle_Probe)
		lex_probe(&S.L.lex, tokidx(d.ev[c].cue), probe_truth(S, d.tr[c].qtype), d.ev[c].op == .Clarify)
	}
}
