package grimoire_trace_ad

// GR06 Discovery-Virus linguistic trace world + independent exact discourse oracle.
//
// The generator emits multi-clause documents from hidden entities. The ORACLE holds the
// truth (entity identity, type, role binding) and can run an exact discourse state machine
// over TRUE entity keys. Policies only ever see the observable layer (Ev + tokens).

import df "../../dragonfly-spanner/src"

// ---- sizes --------------------------------------------------------------------------------
MAX_EV :: 96
MAX_TOK :: 768
MAX_ENT :: 10
MAX_SLOT :: 16
NSURF_TOTAL :: 64

// ---- token ids and Dragonfly class ids ----------------------------------------------------
TOK_SURF_BASE :: u32(1000) // + surface id
TOK_CUE_BASE :: u32(200) // + perm[type] (regime dependent)
TOK_TRAIL_BASE :: u32(300) // + 0..3
TOK_ORD_BASE :: u32(310) // + 1..3
TOK_IT :: u32(320)
TOK_WAS :: u32(321)
TOK_BY :: u32(322)
TOK_DESIG :: u32(323)
TOK_THE :: u32(325)
TOK_VERB_BASE :: u32(330) // + 0..7
TOK_FILL_BASE :: u32(5000)

CLS_SURF :: u8(0)
CLS_CUE :: u8(1)
CLS_TRAIL :: u8(2)
CLS_ORD :: u8(3)
CLS_IT :: u8(4)
CLS_WAS :: u8(5)
CLS_BY :: u8(6)
CLS_VERB :: u8(7)
CLS_DESIG :: u8(8)
CLS_FILL :: u8(9)
CLS_THE :: u8(10)

// ---- regimes ------------------------------------------------------------------------------
Regime :: enum u8 {
	A = 0,
	B = 1,
	C = 2,
}

// cue token for type t in regime r is TOK_CUE_BASE + perm[r][t]
REGIME_PERM :: [3][NTYPE]u8{
	{0, 1, 2, 3, 4, 5},
	{1, 2, 3, 4, 5, 0},
	{2, 3, 4, 5, 0, 1},
}

REGIME_POOL_LO :: [3]int{0, 20, 40}
REGIME_POOL_N :: [3]int{32, 32, 24}
// per-mille rates: twin, trail, passive, pron, clarify-extra
REGIME_P_TWIN :: [3]int{300, 400, 300}
REGIME_P_TRAIL :: [3]int{250, 250, 300}
REGIME_P_PASSIVE :: [3]int{350, 500, 250}

cue_token :: #force_inline proc "contextless" (r: Regime, t: u8) -> u32 {
	p := REGIME_PERM
	return TOK_CUE_BASE + u32(p[int(r)][t])
}

// the true meaning of a cue token under a regime (oracle/lexicon truth)
cue_token_type :: proc "contextless" (r: Regime, tok: u32) -> u8 {
	p := REGIME_PERM
	idx := tok - TOK_CUE_BASE
	for t in 0 ..< NTYPE {
		if u32(p[int(r)][t]) == idx {return u8(t)}
	}
	return T_NONE
}

// ---- lexicon ------------------------------------------------------------------------------
Lexicon_Truth :: struct {
	main_t:   [NSURF_TOTAL]u8,
	alt_t:    [NSURF_TOTAL]u8, // T_NONE when monosemous
	has_trail: [NSURF_TOTAL]bool,
	super_t:  [NSURF_TOTAL]u8, // type of the trail (super) entity
}

LEX: Lexicon_Truth

lex_init :: proc() {
	r := rng_make(0x6C65_7869_636F_6E00)
	for s in 0 ..< NSURF_TOTAL {
		LEX.main_t[s] = u8(rng_below(&r, NTYPE))
		LEX.alt_t[s] = T_NONE
		if rng_chance(&r, 25, 100) {
			a := u8(rng_below(&r, NTYPE))
			if a == LEX.main_t[s] {a = (a + 1) % NTYPE}
			LEX.alt_t[s] = a
		}
		LEX.has_trail[s] = rng_chance(&r, 28, 100)
		LEX.super_t[s] = (LEX.main_t[s] + 3) % NTYPE
	}
}

// ---- events -------------------------------------------------------------------------------
Op :: enum u8 {
	Mention = 0,
	Pron    = 1,
	Clarify = 2,
	Role    = 3,
	Noise   = 4,
}
OP_COUNT :: 5

// Observable event (what policies may read).
Ev :: struct {
	op:    Op,
	para:  u8,
	surf:  u8, // surface id (Role: first surface in the clause)
	surf2: u8, // Role: second surface in the clause
	slot:  u8, // doc-local lane of surf (first-appearance order)
	slot2: u8,
	by:    bool, // Role: passive marker token present
	ord:   u8, // Clarify: ordinal token 0 none, 1..3
	cue:   u16, // Mention/Clarify: observed type-noun token (0 none)
	trail: u16, // Mention: trail token (0 none)
	tok0:  u16,
	ntok:  u16,
}

// Oracle truth for an event (policies must NOT read).
Truth :: struct {
	ent:    i8, // Mention/Clarify: entity; Pron: referent; Role: agent entity
	ent2:   i8, // Role: patient entity
	agent_pos: u8, // Role: 0 first surface is agent, 1 second
	qtype:  u8, // type truth for Mention/Pron queries (T_NONE if none)
}

Doc :: struct {
	seed:      u64,
	regime:    Regime,
	hazard_pct: u8,
	n_para:    u8,
	n:         i32,
	ev:        [MAX_EV]Ev,
	tr:        [MAX_EV]Truth,
	ntok:      i32,
	tok:       [MAX_TOK]df.Token,
	// oracle-only entity table
	n_ent:     i32,
	ent_surf:  [MAX_ENT]u8,
	ent_type:  [MAX_ENT]u8,
	ent_trail: [MAX_ENT]bool,
	ent_twin:  [MAX_ENT]bool,
	// observable lanes
	n_slot:    i32,
	slot_surf: [MAX_SLOT]u8,
	// phenomenon flags (oracle-side bookkeeping, for the atlas only)
	has_twin:  bool,
	has_poly:  bool,
	has_trail: bool,
	has_passive: bool,
}

// ---- generation ---------------------------------------------------------------------------
@(private = "file")
Pending :: struct {
	para: u8,
	key:  i32,
	ev:   Ev,
	tr:   Truth,
}

@(private = "file")
sort_pending :: proc(p: []Pending) {
	// insertion sort by (para, key): n <= MAX_EV
	for i in 1 ..< len(p) {
		x := p[i]
		j := i - 1
		for j >= 0 && (p[j].para > x.para || (p[j].para == x.para && p[j].key > x.key)) {
			p[j + 1] = p[j]
			j -= 1
		}
		p[j + 1] = x
	}
}

gen_doc :: proc(d: ^Doc, seed: u64, regime: Regime) {
	d^ = {}
	d.seed = seed
	d.regime = regime
	r := rng_make(seed, 0xD0C + u64(regime))
	ri := int(regime)

	d.hazard_pct = u8(25 + rng_below(&r, 16)) // 25..40
	d.n_para = u8(3 + rng_below(&r, 4)) // 3..6
	np := int(d.n_para)

	pool_lo := REGIME_POOL_LO
	pool_n := REGIME_POOL_N
	p_twin_a := REGIME_P_TWIN
	p_trail_a := REGIME_P_TRAIL
	p_pass_a := REGIME_P_PASSIVE

	// ---- entities ----
	nbase := 3 + rng_below(&r, 3) // 3..5 base entities
	used: [NSURF_TOTAL]bool
	pick_surf :: proc(r: ^Rng, lo, n: int, used: ^[NSURF_TOTAL]bool, need_trail: bool) -> u8 {
		for _ in 0 ..< 200 {
			s := lo + rng_below(r, n)
			if used[s] {continue}
			if need_trail && !LEX.has_trail[s] {continue}
			return u8(s)
		}
		for s in lo ..< lo + n {
			if !used[s] {return u8(s)}
		}
		return u8(lo)
	}

	ne := 0
	for i in 0 ..< nbase {
		s := pick_surf(&r, pool_lo[ri], pool_n[ri], &used, false)
		used[s] = true
		d.ent_surf[ne] = s
		t := LEX.main_t[s]
		if LEX.alt_t[s] != T_NONE {
			d.has_poly = true
			if rng_chance(&r, 50, 100) {t = LEX.alt_t[s]}
		}
		d.ent_type[ne] = t
		ne += 1
		_ = i
	}
	// identical local twin: second entity with the same surface and a different type
	if rng_chance(&r, p_twin_a[ri], 1000) {
		src := rng_below(&r, ne)
		s := d.ent_surf[src]
		t := d.ent_type[src]
		alt := LEX.alt_t[s] if LEX.alt_t[s] != T_NONE && LEX.alt_t[s] != t else u8((int(t) + 1 + rng_below(&r, NTYPE - 1)) % NTYPE)
		if alt == t {alt = (t + 1) % NTYPE}
		d.ent_surf[ne] = s
		d.ent_type[ne] = alt
		d.ent_twin[src] = true
		d.ent_twin[ne] = true
		d.has_twin = true
		ne += 1
	}
	// super-entity nesting: base surface plus its trail variant ("China" / "China Daily")
	if rng_chance(&r, p_trail_a[ri], 1000) && ne + 2 <= MAX_ENT {
		s := pick_surf(&r, pool_lo[ri], pool_n[ri], &used, true)
		if LEX.has_trail[s] {
			used[s] = true
			d.ent_surf[ne] = s
			d.ent_type[ne] = LEX.main_t[s]
			ne += 1
			d.ent_surf[ne] = s
			d.ent_type[ne] = LEX.super_t[s]
			d.ent_trail[ne] = true
			d.has_trail = true
			ne += 1
		}
	}
	d.n_ent = i32(ne)

	// ---- pending events ----
	pend: [MAX_EV]Pending
	np_ev := 0
	add :: proc(pend: ^[MAX_EV]Pending, n: ^int, p: Pending) {
		if n^ < MAX_EV {
			pend[n^] = p
			n^ += 1
		}
	}

	first_para: [MAX_ENT]int
	mention_idx: [MAX_ENT][6]int // indices into pend of each entity's mentions
	mention_cnt: [MAX_ENT]int
	for e in 0 ..< ne {
		nm := 2 + rng_below(&r, 3)
		first_para[e] = np
		for _ in 0 ..< nm {
			para := rng_below(&r, np)
			if para < first_para[e] {first_para[e] = para}
			key := i32(rng_below(&r, 1000)) * 4
			// observed cue: present 70%; wrong-type with hazard
			cue: u16 = 0
			if rng_chance(&r, 70, 100) {
				ct := d.ent_type[e]
				if rng_chance(&r, int(d.hazard_pct), 100) {
					ct = u8((int(ct) + 1 + rng_below(&r, NTYPE - 1)) % NTYPE)
				}
				cue = u16(cue_token(regime, ct))
			}
			ev := Ev{op = .Mention, para = u8(para), surf = d.ent_surf[e], cue = cue}
			if d.ent_trail[e] {ev.trail = u16(TOK_TRAIL_BASE + u32(d.ent_surf[e]) % 4)}
			mention_idx[e][mention_cnt[e]] = np_ev
			mention_cnt[e] += 1
			add(&pend, &np_ev, Pending{para = u8(para), key = key, ev = ev, tr = Truth{ent = i8(e), ent2 = -1, qtype = d.ent_type[e]}})
		}
	}
	// clarifications (delayed): exact type noun, optional ordinal for twins
	ord_of: [MAX_ENT]u8
	{
		cnt: [NSURF_TOTAL]u8
		for e in 0 ..< ne {
			cnt[d.ent_surf[e]] += 1
			ord_of[e] = cnt[d.ent_surf[e]]
		}
	}
	for e in 0 ..< ne {
		if d.ent_trail[e] {continue}
		p_clar := 900 if d.ent_twin[e] else 550
		if !rng_chance(&r, p_clar, 1000) {continue}
		ev := Ev{op = .Clarify, surf = d.ent_surf[e], cue = u16(cue_token(regime, d.ent_type[e]))}
		para := first_para[e] + 1 + rng_below(&r, 3)
		if para >= np {para = np - 1}
		key := i32(2000 + rng_below(&r, 1000)) * 4
		if d.ent_twin[e] {
			if rng_chance(&r, 55, 100) {
				ev.ord = ord_of[e] // ordinal-marked clarification
			}
			// adjacent placement right after one of this entity's own mentions
			if rng_chance(&r, 60, 100) && mention_cnt[e] > 0 {
				mi := mention_idx[e][rng_below(&r, mention_cnt[e])]
				para = int(pend[mi].para)
				key = pend[mi].key + 1 + i32(e % 2)
			}
		}
		ev.para = u8(para)
		add(&pend, &np_ev, Pending{para = u8(para), key = key, ev = ev, tr = Truth{ent = i8(e), ent2 = -1, qtype = d.ent_type[e]}})
	}
	// roles
	n_role := rng_below(&r, 3)
	for _ in 0 ..< n_role {
		a := rng_below(&r, ne)
		b := rng_below(&r, ne)
		if a == b || d.ent_surf[a] == d.ent_surf[b] {continue}
		passive := rng_chance(&r, p_pass_a[ri], 1000)
		ev := Ev{op = .Role, by = passive}
		if passive {
			ev.surf = d.ent_surf[b] // clause order: patient first
			ev.surf2 = d.ent_surf[a]
			d.has_passive = true
		} else {
			ev.surf = d.ent_surf[a]
			ev.surf2 = d.ent_surf[b]
		}
		para := rng_below(&r, np)
		ev.para = u8(para)
		tr := Truth{ent = i8(a), ent2 = i8(b), agent_pos = 1 if passive else 0, qtype = T_NONE}
		add(&pend, &np_ev, Pending{para = u8(para), key = i32(rng_below(&r, 1000)) * 4, ev = ev, tr = tr})
	}
	// pronouns and noise
	n_pron := rng_below(&r, 3)
	for _ in 0 ..< n_pron {
		para := rng_below(&r, np)
		add(&pend, &np_ev, Pending{para = u8(para), key = i32(rng_below(&r, 1000)) * 4 + 3, ev = Ev{op = .Pron, para = u8(para)}, tr = Truth{ent = -1, ent2 = -1, qtype = T_NONE}})
	}
	n_noise := 1 + rng_below(&r, 3)
	for _ in 0 ..< n_noise {
		para := rng_below(&r, np)
		add(&pend, &np_ev, Pending{para = u8(para), key = i32(rng_below(&r, 1000)) * 4 + 2, ev = Ev{op = .Noise, para = u8(para)}, tr = Truth{ent = -1, ent2 = -1, qtype = T_NONE}})
	}

	sort_pending(pend[:np_ev])

	// ---- slots, pronoun referents, tokens ----
	slot_of: [NSURF_TOTAL]i16
	for i in 0 ..< NSURF_TOTAL {slot_of[i] = -1}
	get_slot :: proc(d: ^Doc, slot_of: ^[NSURF_TOTAL]i16, s: u8) -> u8 {
		if slot_of[s] < 0 {
			if int(d.n_slot) < MAX_SLOT {
				slot_of[s] = i16(d.n_slot)
				d.slot_surf[d.n_slot] = s
				d.n_slot += 1
			} else {
				slot_of[s] = i16(MAX_SLOT - 1)
			}
		}
		return u8(slot_of[s])
	}

	last_ent: i8 = -1
	d.n = i32(np_ev)
	for i in 0 ..< np_ev {
		ev := pend[i].ev
		tr := pend[i].tr
		switch ev.op {
		case .Mention:
			ev.slot = get_slot(d, &slot_of, ev.surf)
			last_ent = tr.ent
		case .Clarify:
			ev.slot = get_slot(d, &slot_of, ev.surf)
		case .Role:
			ev.slot = get_slot(d, &slot_of, ev.surf)
			ev.slot2 = get_slot(d, &slot_of, ev.surf2)
		case .Pron:
			tr.ent = last_ent
			if last_ent >= 0 {tr.qtype = d.ent_type[last_ent]}
		case .Noise:
		}
		d.ev[i] = ev
		d.tr[i] = tr
	}
	render_tokens(d, &r)
}

@(private = "file")
push_tok :: proc(d: ^Doc, id: u32, cls: u8) {
	if int(d.ntok) >= MAX_TOK {return}
	pos := u32(d.ntok) * 4
	d.tok[d.ntok] = df.Token{id = id, start = pos, end = pos + 3, classes = u64(1) << cls}
	d.ntok += 1
}

render_tokens :: proc(d: ^Doc, r: ^Rng) {
	d.ntok = 0
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		ev.tok0 = u16(d.ntok)
		nf := rng_below(r, 3)
		for _ in 0 ..< nf {push_tok(d, TOK_FILL_BASE + u32(rng_below(r, 200)), CLS_FILL)}
		switch ev.op {
		case .Mention:
			push_tok(d, TOK_SURF_BASE + u32(ev.surf), CLS_SURF)
			if ev.trail != 0 {push_tok(d, u32(ev.trail), CLS_TRAIL)}
			if ev.cue != 0 {
				push_tok(d, TOK_THE, CLS_THE)
				push_tok(d, u32(ev.cue), CLS_CUE)
			}
		case .Pron:
			push_tok(d, TOK_IT, CLS_IT)
			push_tok(d, TOK_VERB_BASE + u32(rng_below(r, 8)), CLS_VERB)
		case .Clarify:
			push_tok(d, TOK_SURF_BASE + u32(ev.surf), CLS_SURF)
			push_tok(d, TOK_DESIG, CLS_DESIG)
			push_tok(d, TOK_THE, CLS_THE)
			push_tok(d, u32(ev.cue), CLS_CUE)
			if ev.ord != 0 {push_tok(d, TOK_ORD_BASE + u32(ev.ord), CLS_ORD)}
		case .Role:
			v := TOK_VERB_BASE + u32(rng_below(r, 8))
			if ev.by {
				push_tok(d, TOK_SURF_BASE + u32(ev.surf), CLS_SURF)
				push_tok(d, TOK_WAS, CLS_WAS)
				push_tok(d, v, CLS_VERB)
				push_tok(d, TOK_BY, CLS_BY)
				push_tok(d, TOK_SURF_BASE + u32(ev.surf2), CLS_SURF)
			} else {
				push_tok(d, TOK_SURF_BASE + u32(ev.surf), CLS_SURF)
				push_tok(d, v, CLS_VERB)
				push_tok(d, TOK_SURF_BASE + u32(ev.surf2), CLS_SURF)
			}
		case .Noise:
			for _ in 0 ..< 3 {push_tok(d, TOK_FILL_BASE + u32(rng_below(r, 200)), CLS_FILL)}
		}
		ev.ntok = u16(u32(d.ntok) - u32(ev.tok0))
	}
}

// ---- exact oracle machine -----------------------------------------------------------------
// One machine, parameterised by a key function. With TRUE entity keys it is the independent
// exact oracle; with observable lane keys it is the concrete verifier the system may use.

MACH_KEYS :: MAX_ENT + MAX_SLOT // generous upper bound for key space

Mach :: struct {
	known: [MACH_KEYS]u16, // clarified cue token
	votes: [MACH_KEYS][NTYPE]u8, // cue votes keyed by (cue token - TOK_CUE_BASE)
	reg:   i16,
	out:   u64,
}

Keys :: struct {
	k1: [MAX_EV]i16,
	k2: [MAX_EV]i16,
}

mach_believe :: proc "contextless" (m: ^Mach, k: i16) -> u64 {
	if k < 0 {return 0}
	if m.known[k] != 0 {return u64(m.known[k])}
	best := u8(0)
	bi := -1
	for t in 0 ..< NTYPE {
		if m.votes[k][t] > best {
			best = m.votes[k][t]
			bi = t
		}
	}
	if bi < 0 {return 0}
	return u64(TOK_CUE_BASE) + u64(bi)
}

mach_step :: proc "contextless" (m: ^Mach, d: ^Doc, keys: ^Keys, i: int) {
	ev := &d.ev[i]
	switch ev.op {
	case .Mention:
		k := keys.k1[i]
		if ev.cue != 0 && k >= 0 {
			idx := int(u32(ev.cue) - TOK_CUE_BASE)
			if idx >= 0 && idx < NTYPE && m.votes[k][idx] < 255 {m.votes[k][idx] += 1}
		}
		m.reg = k
	case .Clarify:
		k := keys.k1[i]
		if k >= 0 {m.known[k] = ev.cue}
	case .Pron:
		m.out = hash_mix(m.out, hash_mix(u64(i16(m.reg) + 7), mach_believe(m, m.reg)))
	case .Role:
		a, b := keys.k1[i], keys.k2[i]
		m.out = hash_mix(m.out, hash_mix(mach_believe(m, a), hash_mix(mach_believe(m, b), u64(ev.by))))
	case .Noise:
	}
}

mach_run :: proc "contextless" (d: ^Doc, keys: ^Keys, swap_at: int = -1, limit: int = -1) -> u64 {
	m: Mach
	m.reg = -1
	n := int(d.n)
	if limit >= 0 && limit < n {n = limit}
	for i in 0 ..< n {
		j := i
		if swap_at >= 0 {
			if i == swap_at {j = swap_at + 1} else if i == swap_at + 1 {j = swap_at}
		}
		mach_step(&m, d, keys, j)
	}
	// Observable equivalence = the answer log. The final REG register is not observable by any
	// query of a finite document, so it is deliberately excluded (declared in the receipts).
	return m.out
}

// true keys: entity ids. Role/Clarify/Mention use ent; Role uses ent (agent) and ent2 as the
// positional pair so the machine sees clause order.
oracle_keys :: proc "contextless" (d: ^Doc, k: ^Keys) {
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		tr := &d.tr[i]
		k.k1[i] = -1
		k.k2[i] = -1
		switch ev.op {
		case .Mention, .Clarify:
			k.k1[i] = i16(tr.ent)
		case .Role:
			if tr.agent_pos == 0 {
				k.k1[i] = i16(tr.ent)
				k.k2[i] = i16(tr.ent2)
			} else {
				k.k1[i] = i16(tr.ent2)
				k.k2[i] = i16(tr.ent)
			}
		case .Pron, .Noise:
		}
	}
}

// observable keys: lane ids offset past the entity key space
observable_keys :: proc "contextless" (d: ^Doc, k: ^Keys) {
	for i in 0 ..< int(d.n) {
		ev := &d.ev[i]
		k.k1[i] = -1
		k.k2[i] = -1
		switch ev.op {
		case .Mention, .Clarify:
			k.k1[i] = i16(MAX_ENT) + i16(ev.slot)
		case .Role:
			k.k1[i] = i16(MAX_ENT) + i16(ev.slot)
			k.k2[i] = i16(MAX_ENT) + i16(ev.slot2)
		case .Pron, .Noise:
		}
	}
}

// ---- oracle labels ------------------------------------------------------------------------
// Does swapping adjacent events (i, i+1) leave the exact oracle's observable outputs unchanged?
oracle_commutes_adjacent :: proc "contextless" (d: ^Doc, keys: ^Keys, i: int, limit: int = -1) -> bool {
	return mach_run(d, keys, -1, limit) == mach_run(d, keys, i, limit)
}

// Does the clarification at event c bind (truly) to the mention at event m?
oracle_binds :: #force_inline proc "contextless" (d: ^Doc, m, c: int) -> bool {
	return d.tr[m].ent == d.tr[c].ent
}

// Which true surface-position is the agent of role event r (0 first, 1 second)?
oracle_agent_pos :: #force_inline proc "contextless" (d: ^Doc, r: int) -> u8 {
	return d.tr[r].agent_pos
}

// ---- counterfactual frame/role permutation twin (Ettin Gate 1) ---------------------------
// Same token multiset, participants swapped: the agent surface must FLIP.
make_flip_twin :: proc(src: ^Doc, dst: ^Doc) {
	dst^ = src^
	for i in 0 ..< int(dst.n) {
		ev := &dst.ev[i]
		if ev.op != .Role {continue}
		ev.surf, ev.surf2 = ev.surf2, ev.surf
		ev.slot, ev.slot2 = ev.slot2, ev.slot
		tr := &dst.tr[i]
		tr.ent, tr.ent2 = tr.ent2, tr.ent
		// surface tokens swap in place; the clause shape (active/passive) is unchanged
		t0 := int(ev.tok0)
		// find the first and last SURF tokens inside the clause
		first, last := -1, -1
		for t in t0 ..< t0 + int(ev.ntok) {
			if dst.tok[t].classes == u64(1) << CLS_SURF {
				if first < 0 {first = t}
				last = t
			}
		}
		if first >= 0 && last > first {
			dst.tok[first].id, dst.tok[last].id = dst.tok[last].id, dst.tok[first].id
		}
	}
}

// agent surface id for a role event given a predicted position
role_agent_surface :: #force_inline proc "contextless" (ev: ^Ev, pos: u8) -> u8 {
	return ev.surf if pos == 0 else ev.surf2
}
