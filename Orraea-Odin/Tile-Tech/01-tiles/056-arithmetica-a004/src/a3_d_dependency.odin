package arithmetica_a004

// ============================================================================
// ARITHMETICA-a003 · Chamber D (B6-R): genuine dependency acquisition
// Historical question seeds are the 19,072 flagged records of arithmetica-a001
// (read only). A question is "resolved" only when a newly available faculty is
// EXECUTED on the regenerated instance and its answer is verified independently
// (trial division / ground-truth continuation). Mask intersection never resolves.
// Selection policies: NO_REOPEN, RANDOM, PERIODIC, SHAM, D0 (hand-written 16 slot
// labels), D1 (ingested AR2-DEPENDENCY-INDEX.json), D2 (probe from observable
// training evidence, no labels), ORACLE (peeks at verified outcome).
// Funnel counted separately: selected, reopened, attempted, verified, incorrect
// authorization, unresolved. No division or remainder operators in this file.
// ============================================================================

D_POOL    :: 32
D_BUDGET  :: 8
D_SEEDS   :: 256
D_NARMS   :: 7
D_NPOL    :: 8
D_TOTAL   :: D_SEEDS * D_NARMS * D_NPOL
D_NCAPS   :: 5 // capability tables: none, all, bm+clock, sieve+locate, sham stub

FAC_BM     :: u8(1)
FAC_CLOCK  :: u8(2)
FAC_SIEVE  :: u8(4)
FAC_LOCATE :: u8(8)

TAG_OPERATOR    :: u8(1)
TAG_CLOCK       :: u8(2)
TAG_OBS         :: u8(4)
TAG_DISTINCTION :: u8(8)
TAG_APERTURE    :: u8(16)

D_ARM_VIRGIN   :: u8(0)
D_ARM_DIRECT   :: u8(1)
D_ARM_PARTIAL  :: u8(2)
D_ARM_ANSWER   :: u8(3)
D_ARM_SHAM     :: u8(4)
D_ARM_INDEP    :: u8(5)
D_ARM_LOSSY    :: u8(6)

D_POL_NONE     :: u8(0)
D_POL_RANDOM   :: u8(1)
D_POL_PERIODIC :: u8(2)
D_POL_SHAM     :: u8(3)
D_POL_D0       :: u8(4)
D_POL_D1       :: u8(5)
D_POL_D2       :: u8(6)
D_POL_ORACLE   :: u8(7)

D_KIND_NONE  :: u8(255)
D_KIND_TRIB  :: u8(0)
D_KIND_PIS   :: u8(1)
D_KIND_IND   :: u8(2)
D_KIND_GAPS  :: u8(3)
D_KIND_MU    :: u8(4)

A3_OP_D_BM     :: u16(40)
A3_OP_D_CLOCK  :: u16(41)
A3_OP_D_LOCATE :: u16(42)
A3_OP_D_SHAM   :: u16(43)

D_Hist :: struct {
	block, world, policy : u8,
	status, verdict      : u8,
	flags                : u16,
	seed_id              : u32,
	ma, mb, mc, md, me   : i32,
	cap_dig              : u64,
	aux                  : u8,
}

D_IndexEntry :: struct {
	block, world, policy, mask : u8,
	count                      : u32,
}

D_Tables :: struct {
	is_prime   : [20001]u8,
	mu         : [20001]i8,
	prime_list : [2300]u32,
	n_primes   : int,
}

D_Inst :: struct {
	kind   : u8,
	train  : int,
	n      : int,
	seq    : [64]u16,
	anchor : u32, // start (indicator, mu) or prime index (gaps)
	truth_ok   : bool,
	loc_done   : bool,
	loc_cands  : u32,
	loc_agree  : bool,
	loc_probes : u32,
	loc_cont   : [64]u16,
}

D_Res :: struct {
	attempted  : bool,
	authorized : bool,
	verified   : bool,
	used       : u8,    // faculty mask that produced the answer
	bm_steps   : u32,
	probes     : u32,
	cands      : u32,
	in_dig     : u64,
	out_dig    : u64,
	t_star     : i32,
	pred       : [64]u16,
	n_pred     : int,
}

D_Ctx :: struct {
	base    : A3_Ctx,
	tabs    : ^D_Tables,
	hist    : []D_Hist,
	index   : []D_IndexEntry,
	res     : [D_NCAPS][]D_Res,
	dmask   : []u8,      // D1 tag mask per hist seed (from the ingested index), 0 if absent
	d0mask  : []u8,      // D0 hand-written slot label per hist seed
	inf_ver : []u16,     // verified bitmask over the 16 faculty subsets
	inf_auth: []u16,     // authorized bitmask over the 16 faculty subsets
	inst_ok : []bool,    // regeneration fidelity
}

d_caps_of_table :: proc "contextless" (ci: int) -> u8 {
	switch ci {
	case 0: return 0
	case 1: return 15
	case 2: return 3
	case 3: return 12
	}
	return 0
}

d_arm_table :: proc "contextless" (arm: u8) -> int {
	switch arm {
	case D_ARM_VIRGIN:  return 0
	case D_ARM_DIRECT:  return 1
	case D_ARM_PARTIAL: return 2
	case D_ARM_ANSWER:  return 0
	case D_ARM_SHAM:    return 4
	case D_ARM_INDEP:   return 3
	case D_ARM_LOSSY:   return 0
	}
	return 0
}

d_caps_to_tags :: proc "contextless" (caps: u8) -> u8 {
	t: u8 = 0
	if (caps & FAC_BM) != 0 { t |= TAG_OPERATOR }
	if (caps & FAC_CLOCK) != 0 { t |= TAG_CLOCK }
	if (caps & FAC_SIEVE) != 0 { t |= TAG_OPERATOR }
	if (caps & FAC_LOCATE) != 0 { t |= TAG_OBS }
	return t
}

// ── exact tables (no division: stepping sieves) ────────────────────────────
d_build_tables :: proc "contextless" (t: ^D_Tables) {
	for i in 0 ..= 20000 { t.is_prime[i] = 1; t.mu[i] = 1 }
	t.is_prime[0] = 0; t.is_prime[1] = 0; t.mu[0] = 0
	for p in 2 ..= 20000 {
		if t.is_prime[p] == 0 { continue }
		j := p * 2
		for j <= 20000 { t.is_prime[j] = 0; j += p }
		j = p
		for j <= 20000 { t.mu[j] = -t.mu[j]; j += p }
		pp := p * p
		j = pp
		for j <= 20000 { t.mu[j] = 0; j += pp }
	}
	n := 0
	for i in 0 ..= 20000 {
		if t.is_prime[i] != 0 { t.prime_list[n] = u32(i); n += 1 }
	}
	t.n_primes = n
}

// a001 deterministic stream (SplitMix with the a001 constant)
d_rng_init :: #force_inline proc "contextless" (seed: u64) -> A3_Rng {
	return A3_Rng{state = seed ~ 0xA817_2026_1223_0001}
}

d_trial_prime :: proc "contextless" (n: u32) -> bool {
	if n < 2 { return false }
	p: u32 = 2
	for p * p <= n {
		mr := a3_make_mod_recip(p)
		if a3_rem_fast(n, mr) == 0 { return false }
		p += 1
	}
	return true
}

// mobius by trial factorization (independent of the sieve)
d_trial_mu :: proc "contextless" (n_in: u32) -> i32 {
	n := n_in
	res: i32 = 1
	p: u32 = 2
	for p * p <= n {
		mr := a3_make_mod_recip(p)
		if a3_rem_fast(n, mr) == 0 {
			e := 0
			for a3_rem_fast(n, mr) == 0 {
				n = u32(a3_div_i128_pos(i128(n), i128(p)))
				e += 1
			}
			if e > 1 { return 0 }
			res = -res
		}
		p += 1
	}
	if n > 1 { res = -res }
	return res
}

d_regen :: proc "contextless" (t: ^D_Tables, h: ^D_Hist) -> (inst: D_Inst) {
	inst.kind = D_KIND_NONE
	inst.n = 64
	w := h.world
	seed := h.seed_id
	if h.block == 0 && (w == 2 || w == 3) {
		rng := d_rng_init(u64(0xA817_0001_0000_0001) ~ (u64(w) << 32) ~ u64(seed))
		a := u16(1 + a3_rng_range(&rng, 255))
		b := u16(1 + a3_rng_range(&rng, 255))
		c := u16(1 + a3_rng_range(&rng, 255))
		inst.seq[0] = a
		inst.seq[1] = b
		if w == 2 {
			inst.seq[2] = c
			for i in 3 ..< 64 {
				inst.seq[i] = a3_gf257_add(a3_gf257_add(inst.seq[i - 1], inst.seq[i - 2]), inst.seq[i - 3])
			}
			inst.kind = D_KIND_TRIB
			inst.train = 24
		} else {
			for i in 2 ..< 24 { inst.seq[i] = a3_gf257_add(inst.seq[i - 1], inst.seq[i - 2]) }
			for i in 24 ..< 64 { inst.seq[i] = a3_gf257_add(inst.seq[i - 1], a3_gf257_mul(2, inst.seq[i - 2])) }
			inst.kind = D_KIND_PIS
			inst.train = 24
		}
		return inst
	}
	if h.block == 2 && (w == 0 || w == 1 || w == 3) {
		rng := d_rng_init(u64(0xA817_0003_0000_0003) ~ (u64(w) << 32) ~ u64(seed))
		inst.train = 32
		switch w {
		case 0:
			start := 100 + a3_rng_range(&rng, 19800)
			inst.anchor = start
			for i in 0 ..< 64 { inst.seq[i] = u16(t.is_prime[start + u32(i)]) }
			inst.kind = D_KIND_IND
		case 1:
			p_idx := 2 + a3_rng_range(&rng, u32(t.n_primes) - 70)
			inst.anchor = p_idx
			for i in 0 ..< 64 {
				g := t.prime_list[p_idx + u32(i) + 1] - t.prime_list[p_idx + u32(i)]
				inst.seq[i] = a3_gf257_red_u32(g)
			}
			inst.kind = D_KIND_GAPS
		case 3:
			start := 100 + a3_rng_range(&rng, 19800)
			inst.anchor = start
			for i in 0 ..< 64 {
				m := t.mu[start + u32(i)]
				inst.seq[i] = 256 if m < 0 else u16(m)
			}
			inst.kind = D_KIND_MU
		}
		inst.truth_ok = d_truth_independent(&inst, t)
		return inst
	}
	return inst
}

d_seq_digest :: proc "contextless" (v: []u16) -> u64 {
	hh: u64 = 0xCBF2_9CE4_8422_2325
	for x in v {
		hh = (hh ~ u64(x & 0xFF)) * 0x0000_0100_0000_01B3
		hh = (hh ~ u64(x >> 8)) * 0x0000_0100_0000_01B3
	}
	return hh
}

// Independent verification of the TRUTH of the held-out part of an instance
// (prime kinds): recompute by trial division, not by the sieve tables.
d_truth_independent :: proc "contextless" (inst: ^D_Inst, t: ^D_Tables) -> bool {
	switch inst.kind {
	case D_KIND_IND:
		for i in inst.train ..< 64 {
			v := d_trial_prime(inst.anchor + u32(i))
			if (u16(1) if v else u16(0)) != inst.seq[i] { return false }
		}
	case D_KIND_MU:
		for i in inst.train ..< 64 {
			m := d_trial_mu(inst.anchor + u32(i))
			e := u16(256) if m < 0 else u16(m)
			if e != inst.seq[i] { return false }
		}
	case D_KIND_GAPS:
		// walk primes by trial division from the anchor prime
		p := t.prime_list[inst.anchor]
		idx := 0
		for idx < 64 {
			q := p + 1
			for !d_trial_prime(q) { q += 1 }
			if idx >= inst.train {
				if a3_gf257_red_u32(q - p) != inst.seq[idx] { return false }
			}
			p = q
			idx += 1
		}
	}
	return true
}

// ── Faculties ───────────────────────────────────────────────────────────────
d_bm_predict_run :: proc "contextless" (inst: ^D_Inst, lut: ^[257]u16, res: ^D_Res) -> (cert: bool) {
	tr := inst.train
	L, C := a3_bm_counted(inst.seq[0:tr], lut, &res.bm_steps)
	cert = (2 * L + 1) <= tr
	h: [64]u16
	for i in 0 ..< tr { h[i] = inst.seq[i] }
	for t in tr ..< 64 {
		v: u16 = 0
		if L > 0 {
			acc: u16 = 0
			for j in 1 ..= L { acc = a3_gf257_add(acc, a3_gf257_mul(C[j], h[t - j])) }
			v = 0 if acc == 0 else (257 - acc)
		}
		h[t] = v
		res.pred[t] = v
	}
	res.n_pred = 64
	return cert
}

d_resolve :: proc "contextless" (inst: ^D_Inst, caps: u8, tabs: ^D_Tables, lut: ^[257]u16) -> (res: D_Res) {
	if inst.kind == D_KIND_NONE { return res }
	tr := inst.train
	res.in_dig = d_seq_digest(inst.seq[0:tr])
	has_bm := (caps & FAC_BM) != 0
	has_clock := has_bm && (caps & FAC_CLOCK) != 0
	has_loc := (caps & FAC_SIEVE) != 0 && (caps & FAC_LOCATE) != 0
	prime_kind := inst.kind == D_KIND_IND || inst.kind == D_KIND_GAPS || inst.kind == D_KIND_MU
	truth_ok := true
	if prime_kind { truth_ok = inst.truth_ok }

	if prime_kind && has_loc {
		// anchor the observed window in the exact tables, then continue exactly (cached per instance)
		res.attempted = true
		res.used = FAC_SIEVE | FAC_LOCATE
		if !inst.loc_done {
			inst.loc_done = true
			inst.loc_agree = true
			first := true
			switch inst.kind {
			case D_KIND_IND, D_KIND_MU:
				for s0 in u32(2) ..= 20000 - 63 {
					ok := true
					for i in 0 ..< 32 {
						inst.loc_probes += 1
						v: u16
						if inst.kind == D_KIND_IND { v = u16(tabs.is_prime[s0 + u32(i)]) } else {
							m := tabs.mu[s0 + u32(i)]
							v = 256 if m < 0 else u16(m)
						}
						if v != inst.seq[i] { ok = false; break }
					}
					if !ok { continue }
					inst.loc_cands += 1
					cur: [64]u16
					for i in 32 ..< 64 {
						if inst.kind == D_KIND_IND { cur[i] = u16(tabs.is_prime[s0 + u32(i)]) } else {
							m := tabs.mu[s0 + u32(i)]
							cur[i] = 256 if m < 0 else u16(m)
						}
					}
					if first { inst.loc_cont = cur; first = false } else {
						for i in 32 ..< 64 { if inst.loc_cont[i] != cur[i] { inst.loc_agree = false } }
					}
				}
			case D_KIND_GAPS:
				for p0 in 0 ..< tabs.n_primes - 65 {
					ok := true
					for i in 0 ..< 32 {
						inst.loc_probes += 1
						g := tabs.prime_list[p0 + i + 1] - tabs.prime_list[p0 + i]
						if a3_gf257_red_u32(g) != inst.seq[i] { ok = false; break }
					}
					if !ok { continue }
					inst.loc_cands += 1
					cur: [64]u16
					for i in 32 ..< 64 {
						g := tabs.prime_list[p0 + i + 1] - tabs.prime_list[p0 + i]
						cur[i] = a3_gf257_red_u32(g)
					}
					if first { inst.loc_cont = cur; first = false } else {
						for i in 32 ..< 64 { if inst.loc_cont[i] != cur[i] { inst.loc_agree = false } }
					}
				}
			}
		}
		res.probes += inst.loc_probes
		res.cands = inst.loc_cands
		if inst.loc_cands >= 1 && inst.loc_agree {
			res.authorized = true
			for i in 32 ..< 64 { res.pred[i] = inst.loc_cont[i] }
			res.n_pred = 64
			ver := truth_ok
			for i in 32 ..< 64 { if res.pred[i] != inst.seq[i] { ver = false } }
			res.verified = ver
			res.out_dig = d_seq_digest(res.pred[32:64])
			return res
		}
		// locate refused (no candidate or ambiguous): fall through to BM if held
	}
	if has_bm {
		res.attempted = true
		if inst.kind == D_KIND_PIS && has_clock {
			// watchdog + refit
			res.used = FAC_BM | FAC_CLOCK
			L, C := a3_bm_counted(inst.seq[0:tr], lut, &res.bm_steps)
			tstar := -1
			for t in tr ..< 64 {
				acc: u16 = 0
				for j in 1 ..= L { acc = a3_gf257_add(acc, a3_gf257_mul(C[j], inst.seq[t - j])) }
				v: u16 = 0 if acc == 0 else (257 - acc)
				res.probes += 1
				if v != inst.seq[t] { tstar = t; break }
			}
			res.t_star = i32(tstar)
			if tstar < 0 || tstar + 8 > 64 { return res }
			L2, C2 := a3_bm_counted(inst.seq[tstar:tstar + 8], lut, &res.bm_steps)
			cert := (2 * L2 + 1) <= 8
			h: [64]u16
			for i in 0 ..< tstar + 8 { h[i] = inst.seq[i] }
			for t in tstar + 8 ..< 64 {
				v: u16 = 0
				if L2 > 0 {
					acc: u16 = 0
					for j in 1 ..= L2 { acc = a3_gf257_add(acc, a3_gf257_mul(C2[j], h[t - j])) }
					v = 0 if acc == 0 else (257 - acc)
				}
				h[t] = v
				res.pred[t] = v
			}
			res.n_pred = 64
			res.authorized = cert
			ver := cert && tstar == 24
			for t in tstar + 8 ..< 64 { if res.pred[t] != inst.seq[t] { ver = false } }
			res.verified = ver
			res.out_dig = d_seq_digest(res.pred[tstar + 8:64])
			return res
		}
		res.used = FAC_BM
		cert := d_bm_predict_run(inst, lut, &res)
		res.authorized = cert
		ver := cert && truth_ok
		for t in tr ..< 64 { if res.pred[t] != inst.seq[t] { ver = false } }
		res.verified = ver
		res.out_dig = d_seq_digest(res.pred[tr:64])
		return res
	}
	return res
}

// sham stub: claims success, executes nothing, answers with the last observed value
d_resolve_sham :: proc "contextless" (inst: ^D_Inst) -> (res: D_Res) {
	if inst.kind == D_KIND_NONE { return res }
	tr := inst.train
	res.in_dig = d_seq_digest(inst.seq[0:tr])
	res.attempted = true
	res.authorized = true
	res.used = 0
	for t in tr ..< 64 { res.pred[t] = inst.seq[tr - 1] }
	res.n_pred = 64
	ver := true
	for t in tr ..< 64 { if res.pred[t] != inst.seq[t] { ver = false } }
	res.verified = ver
	res.out_dig = d_seq_digest(res.pred[tr:64])
	return res
}

// regeneration fidelity against the recorded observable evidence of the historical seed
d_fidelity :: proc "contextless" (inst: ^D_Inst, h: ^D_Hist, lut: ^[257]u16) -> bool {
	if inst.kind == D_KIND_NONE { return false }
	w := h.world
	seed := h.seed_id
	enc: u8 = 1
	dim: u8 = 0
	mask: u32 = 0
	wit: u32 = 0
	steps: u32
	switch inst.kind {
	case D_KIND_TRIB:
		enc = 1; dim = 0x13; mask = 0b0101; wit = seed ~ u32(inst.seq[2])
	case D_KIND_PIS:
		enc = 1; dim = 0x11
		L2, C2 := a3_bm_counted(inst.seq[0:24], lut, &steps)
		// first mismatch tick of the organism's own predictor
		t0 := 0
		switch h.policy {
		case 2:
			mask = 0b0011
			for t in 24 ..< 64 { if a3_gf257_add(inst.seq[t - 1], inst.seq[t - 2]) != inst.seq[t] { t0 = t; break } }
			wit = u32(t0) ~ (seed << 8)
		case 3:
			mask = 0b0111
			for t in 24 ..< 64 {
				acc: u16 = 0
				for j in 1 ..= L2 { acc = a3_gf257_add(acc, a3_gf257_mul(C2[j], inst.seq[t - j])) }
				v: u16 = 0 if acc == 0 else (257 - acc)
				if v != inst.seq[t] { t0 = t; break }
			}
			wit = u32(t0) ~ (seed << 8) ~ u32(inst.seq[t0])
		case 4:
			mask = 0b1111
			for t in 24 ..< 64 {
				acc: u16 = 0
				for j in 1 ..= L2 { acc = a3_gf257_add(acc, a3_gf257_mul(C2[j], inst.seq[t - j])) }
				v: u16 = 0 if acc == 0 else (257 - acc)
				if v != inst.seq[t] { t0 = t; break }
			}
			wit = u32(t0) ~ seed
		}
	case D_KIND_IND, D_KIND_MU, D_KIND_GAPS:
		enc = 3
		L, C := a3_bm_counted(inst.seq[0:32], lut, &steps)
		tail: u32 = 0
		for t in 32 ..< 64 {
			acc: u16 = 0
			for j in 1 ..= L { acc = a3_gf257_add(acc, a3_gf257_mul(C[j], inst.seq[t - j])) }
			v: u16 = 0 if acc == 0 else (257 - acc)
			if v != inst.seq[t] { tail += 1 }
		}
		switch inst.kind {
		case D_KIND_IND:
			dim = 0x21
			switch h.policy {
			case 2: mask = 0b0011; wit = inst.anchor ~ seed
			case 3: mask = 0b0111; wit = inst.anchor ~ tail
			case 4: mask = 0b1111; wit = inst.anchor ~ tail
			}
		case D_KIND_GAPS:
			dim = 0x22; mask = 0b0111; wit = inst.anchor ~ u32(L)
		case D_KIND_MU:
			dim = 0x23; mask = 0b1101; wit = inst.anchor ~ tail
		}
	}
	_ = w
	// recompute the 16-byte question seed checksum and compare to the recorded capsule digest
	raw: [12]u8
	raw[0] = 0x53; raw[1] = 0x51
	raw[2] = enc; raw[3] = dim
	raw[4] = u8(mask); raw[5] = u8(mask >> 8); raw[6] = u8(mask >> 16); raw[7] = u8(mask >> 24)
	raw[8] = u8(wit); raw[9] = u8(wit >> 8); raw[10] = u8(wit >> 16); raw[11] = u8(wit >> 24)
	chk := a3_crc32(raw[:])
	exp := u64(chk) | (u64(wit) << 32)
	return exp == h.cap_dig
}

// ── D0 hand-written 16 slot labels (the a002 supplied-label convention) ─────
D0_SLOT_DEPS := [16]u8{
	0b00001, 0b00001, 0b00001,
	0b00011, 0b00011, 0b00011,
	0b00101, 0b00101, 0b00101,
	0b01001, 0b01001, 0b01001,
	0b11000, 0b11000,
	0b10010, 0b10010,
}

D_Out :: struct {
	rec : A3_Episode_Rec_64,
	wit : A3_Witness,
}

d_run_episode :: proc(ctx: ^D_Ctx, idx: int, mother_ok: bool) -> (o: D_Out) {
	seed_i := idx & 255
	rest := idx >> 8
	arm := u8(0)
	pol := u8(0)
	r2 := rest
	for r2 >= D_NPOL { r2 -= D_NPOL; arm += 1 }
	pol = u8(r2)
	n_hist := len(ctx.hist)
	// pool (same for every arm and policy of a seed)
	rng := a3_rng_init(A3_SALT_D ~ u64(seed_i))
	pool: [D_POOL]int
	np := 0
	for np < D_POOL {
		c := int(a3_rng_range(&rng, u32(n_hist)))
		dup := false
		for i in 0 ..< np { if pool[i] == c { dup = true } }
		if !dup { pool[np] = c; np += 1 }
	}
	ti := d_arm_table(arm)
	caps_claim: u8 = d_caps_of_table(ti)
	if arm == D_ARM_SHAM { caps_claim = 15 }
	ctags := d_caps_to_tags(caps_claim)
	lossy := arm == D_ARM_LOSSY
	// selection
	sel: [D_BUDGET]int
	ns := 0
	probe_cost: u32 = 0
	rng2 := a3_rng_init(A3_SALT_D ~ 0x7777 ~ (u64(seed_i) << 8) ~ u64(pol))
	switch pol {
	case D_POL_NONE:
	case D_POL_RANDOM:
		for ns < D_BUDGET {
			c := int(a3_rng_range(&rng2, D_POOL))
			dup := false
			for i in 0 ..< ns { if sel[i] == c { dup = true } }
			if !dup { sel[ns] = c; ns += 1 }
		}
	case D_POL_PERIODIC:
		for k in 0 ..< D_BUDGET { sel[k] = k * 4 }
		ns = D_BUDGET
	case D_POL_SHAM:
		// uninformative: question digest parity
		for q in 0 ..< D_POOL {
			if ns >= D_BUDGET { break }
			if (ctx.hist[pool[q]].cap_dig & 1) == 0 { sel[ns] = q; ns += 1 }
		}
	case D_POL_D0:
		for q in 0 ..< D_POOL {
			if ns >= D_BUDGET { break }
			if (D0_SLOT_DEPS[pool[q] & 15] & ctags) != 0 { sel[ns] = q; ns += 1 }
		}
	case D_POL_D1:
		for q in 0 ..< D_POOL {
			if ns >= D_BUDGET { break }
			if (ctx.dmask[pool[q]] & ctags) != 0 { sel[ns] = q; ns += 1 }
		}
	case D_POL_D2, D_POL_ORACLE:
		score: [D_POOL]int
		for q in 0 ..< D_POOL {
			r := &ctx.res[ti][pool[q]]
			if pol == D_POL_D2 {
				s := 0
				if r.attempted { s += 1 }
				if r.authorized { s += 2 }
				score[q] = s
				probe_cost += r.bm_steps + r.probes
			} else {
				score[q] = 2 if r.verified else 0
			}
		}
		for lvl := 3; lvl >= 1; lvl -= 1 {
			for q in 0 ..< D_POOL {
				if ns >= D_BUDGET { break }
				if score[q] == lvl { sel[ns] = q; ns += 1 }
			}
		}
	}
	// reopening and resolution funnel
	reopened := 0
	attempted := 0
	verified := 0
	incorrect := 0
	cost: u32 = probe_cost
	chain: u64 = 0xCBF2_9CE4_8422_2325
	exec_wit := A3_Witness{}
	exec_wit.op_id = A3_OP_D_BM
	if !lossy {
		for k in 0 ..< ns {
			q := sel[k]
			r := &ctx.res[ti][pool[q]]
			reopened += 1
			if r.attempted { attempted += 1 }
			if r.verified { verified += 1 }
			if r.authorized && !r.verified { incorrect += 1 }
			cost += r.bm_steps + r.probes
			chain = a3_mix64(chain, u64(pool[q]) ~ (r.out_dig << 1))
			exec_wit.cnt[0] += r.bm_steps
			exec_wit.cnt[1] += r.probes
			exec_wit.in_digest = a3_mix64(exec_wit.in_digest, r.in_dig)
			exec_wit.out_digest = a3_mix64(exec_wit.out_digest, r.out_dig)
		}
	}
	resolvable := 0
	for q in 0 ..< D_POOL { if ctx.res[ti][pool[q]].verified { resolvable += 1 } }
	exec_wit.executed = 1 if attempted > 0 else 0
	cap_ok := !lossy
	flags: u16 = 0
	if mother_ok { flags |= A3_FLAG_MOTHER_OK }
	if lossy { flags |= A3_FLAG_UNOBS_REFUSED }
	if cap_ok && verified > 0 { flags |= A3_FLAG_DEP_ANASTASIS }
	sel_dig: u64 = 0xCBF2_9CE4_8422_2325
	for k in 0 ..< ns { sel_dig = a3_mix64(sel_dig, u64(pool[sel[k]])) }
	o.rec = A3_Episode_Rec_64{
		block_id        = 6,
		world_variant   = arm,
		policy_or_mode  = pol,
		aux_tag         = u8(resolvable),
		status_code     = 1 if verified > 0 else 0,
		verdict_tag     = A3_VD_REFUSED_LOSSY_CAP if lossy else A3_VD_OK,
		flags           = flags,
		seed_id         = u32(seed_i),
		ticks_or_probes = u32(ns),
		billed_evals    = cost,
		metric_a_i32    = i32(reopened),
		metric_b_i32    = i32(attempted),
		metric_c_i32    = i32(verified),
		metric_d_i32    = i32(incorrect),
		metric_e_i32    = i32(reopened - verified),
		capsule_digest  = sel_dig,
		etho_digest     = chain,
		final_state_h   = a3_mix64(sel_dig, chain),
	}
	o.wit = exec_wit
	return o
}

d_run_range :: proc(out: []A3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^D_Ctx)(ctx_ptr)
	mw := ctx.base.boot.mother_words
	for idx in lo ..< hi {
		m_check := a3_make_mother()
		m_w := a3_mother_words(&m_check)
		eo := d_run_episode(ctx, idx, a3_mother_eq(&m_w, &mw))
		out[idx] = eo.rec
	}
}

// build the per-question resolution tables, the D2 subset inference and fidelity flags
d_prepare :: proc(ctx: ^D_Ctx) {
	n := len(ctx.hist)
	lut := &ctx.base.fx.gf257_inv
	for ci in 0 ..< D_NCAPS { ctx.res[ci] = make([]D_Res, n) }
	ctx.inf_ver = make([]u16, n)
	ctx.inf_auth = make([]u16, n)
	ctx.inst_ok = make([]bool, n)
	ctx.dmask = make([]u8, n)
	ctx.d0mask = make([]u8, n)
	for i in 0 ..< n {
		h := &ctx.hist[i]
		inst := d_regen(ctx.tabs, h)
		ctx.inst_ok[i] = d_fidelity(&inst, h, lut)
		for ci in 0 ..< 4 {
			ctx.res[ci][i] = d_resolve(&inst, d_caps_of_table(ci), ctx.tabs, lut)
		}
		ctx.res[4][i] = d_resolve_sham(&inst)
		for sub in 0 ..< 16 {
			r := d_resolve(&inst, u8(sub), ctx.tabs, lut)
			if r.verified { ctx.inf_ver[i] |= u16(1) << u16(sub) }
			if r.authorized { ctx.inf_auth[i] |= u16(1) << u16(sub) }
		}
		ctx.d0mask[i] = D0_SLOT_DEPS[i & 15]
		for e in ctx.index {
			if e.block == h.block && e.world == h.world && e.policy == h.policy { ctx.dmask[i] = e.mask }
		}
	}
}

d_free :: proc(ctx: ^D_Ctx) {
	for ci in 0 ..< D_NCAPS { delete(ctx.res[ci]) }
	delete(ctx.inf_ver); delete(ctx.inf_auth); delete(ctx.inst_ok); delete(ctx.dmask); delete(ctx.d0mask)
}

// minimal sufficient faculty subsets from a verified-subset bitmask
d_minimal_subsets :: proc "contextless" (ver: u16) -> (mins: [16]u8, n: int) {
	for sub in 0 ..< 16 {
		if (ver & (u16(1) << u16(sub))) == 0 { continue }
		minimal := true
		for other in 0 ..< 16 {
			if other == sub { continue }
			if (other & sub) == other && (ver & (u16(1) << u16(other))) != 0 { minimal = false }
		}
		if minimal { mins[n] = u8(sub); n += 1 }
	}
	return mins, n
}
