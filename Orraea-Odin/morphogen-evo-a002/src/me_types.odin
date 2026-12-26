package morphogen_evo_a002

// ============================================================================
// PANTHEON · MORPHOGEN-EVO-A002 (Developmental Evolution · Hardened TX + Ops)
//   Follow-up to frozen morphogen-evo (a001, untouched!).
//   Repairs two concrete engineering seams from a001 source inspection:
//     1) Cross-state transaction atomicity across BOTH (org, rep):
//        me_commit_gene_and_absorb backs up rep before me_rep_register, refuses
//        silently-corrupted gene_idx == 0xFF when rep is full, and atomically
//        rolls back BOTH org and rep whenever me_absorb_organ fails (overflow,
//        drift, or full ME_MAX_ORG slots).
//     2) Equivalent primitive-operation accounting alongside cand_evals:
//        tracks cand_evals, fit_prim_calls, mod_em_calls, mdl_score_calls,
//        and exact inner prim_cell_ops (including fwht_column + trimmed_mean).
//   Also fixes W8_GEN2 display capture to emit the actual gen>=2 gene whenever
//   gen2_sum > 0.
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to morphogen-evo (a001), morphogen (089), or any donor package.
// ============================================================================

import "base:runtime"
import "core:math/bits"
import cap "../../cap-frozen/src"
import ygg "../../yggdrasil/src"
import crd "../../credit/src"

ME_N          :: 16
ME_MAX_ORG    :: 6
ME_MAX_GENES  :: 12
ME_SEEDS      :: 12
ME_MAGIC      :: u32(0x4D45_0002) // "ME\x00\x02"

Me_Prim :: enum u8 {
	RANK1       = 0,
	XOR_DYADIC  = 1,
	CIRCULANT   = 2,
	ULTRA_2ADIC = 3,
}

Me_Op :: enum u8 {
	PRIMITIVE = 0,
	GATE_SGN  = 1,
	PROMOTE   = 2,
}

Me_Gene :: struct {
	op:     Me_Op,
	gen:    u8,
	prim:   u8,
	p1:     u8,
	p2:     u8,
	pack_b: u8,
	active: bool,
	_pad:   u8,
}

Me_Repertoire :: struct {
	genes: [ME_MAX_GENES]Me_Gene,
	count: u8,
}

Me_Mod :: struct {
	prim:   Me_Prim,
	mask16: u16,
	u_bits: u16,
	v_bits: u16,
}

Me_Organ :: struct {
	gene_idx: u8,
	gen:      u8,
	op:       Me_Op,
	prim:     Me_Prim,
	active:   bool,
	pack_b:   u8,
	spec_nz:  u8,
	_pad:     u8,
	fac:      cap.Cap_Factor,
	lut:      [16]i8,
	n_mods:   u8,
	mod_op:   [2]Me_Op,
	mods:     [2]Me_Mod,
	born_seq: u16,
}

Me_Organism :: struct {
	organs:               [ME_MAX_ORG]Me_Organ,
	e:                    cap.Cap_Sparse_E,
	omega:                cap.Cap_Omega,
	next_seq:             u16,
	births:               u32,
	reversals:            u32,
	gen1_births:          u32,
	gen2_births:          u32,
	cand_evals:           u64, // legacy candidate-fit count (matches a001 `evals`)
	fit_prim_calls:       u64, // actual calls to me_fit_prim_on_mask
	mod_em_calls:         u64, // actual calls to me_update_mod_em
	mdl_score_calls:      u64, // actual calls to me_score_mdl
	prim_cell_ops:        u64, // exact search/admission cell ops (+fwht +trimmed_mean)
	conserve_checks:      u32,
	conserve_drifts:      u32,
	rollback_count:       u32,
	rep_rollbacks:        u32, // cross-state rollbacks reverting rep after absorb failed
	tx_refusals_rep_full: u32, // refused commits avoiding invalid gene_idx == 0xFF
	xor_spec_nz:          u32,
}

Me_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	world_id:    u8,
	arm_id:      u8,
	rep_count:   u8,
	max_gen:     u8,
	trials:      u32,
	un_ne_ok:    u32,
	un_ne_tot:   u32,
	drifts:      u32,
	un_ne_ae:    u64,
	evals_sum:   u64,
	origin_root: u64,
}
#assert(size_of(Me_Receipt_64) == 64 && align_of(Me_Receipt_64) == 64)

me_ygg_depth :: #force_inline proc "contextless" (a, b: int) -> int {
	context = runtime.default_context()
	return ygg.depth_bin(u64(a), u64(b), 4)
}

me_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

me_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

me_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

me_split_half :: #force_inline proc "contextless" (a, b: int) -> int {
	h := u64((a << 4) | b) + 0x9E37_79B9_7F4A_7C15
	h = (h ~ (h >> 30)) * 0xBF58_476D_1CE4_E5B9
	h = (h ~ (h >> 27)) * 0x94D0_49BB_1331_11EB
	return int((h ~ (h >> 31)) & 1)
}

me_prim_bytes :: #force_inline proc "contextless" (p: Me_Prim) -> u8 {
	switch p {
	case .RANK1:       return 10
	case .XOR_DYADIC:  return 16
	case .CIRCULANT:   return 16
	case .ULTRA_2ADIC: return 5
	}
	return 0
}

me_mod_bytes :: #force_inline proc "contextless" (p: Me_Prim) -> u8 {
	switch p {
	case .RANK1:       return 4
	case .XOR_DYADIC:  return 2
	case .CIRCULANT:   return 2
	case .ULTRA_2ADIC: return 1
	}
	return 0
}

me_rep_init_gen0 :: proc "contextless" (rep: ^Me_Repertoire) {
	rep^ = {}
	for p in Me_Prim {
		i := u8(p)
		rep.genes[i] = Me_Gene{
			op     = .PRIMITIVE,
			gen    = 0,
			prim   = i,
			pack_b = me_prim_bytes(p),
			active = true,
		}
	}
	rep.count = 4
}

me_rep_register :: proc "contextless" (rep: ^Me_Repertoire, g: Me_Gene) -> (idx: u8, added: bool) {
	for i in u8(0)..<rep.count {
		ex := rep.genes[i]
		if ex.active && ex.op == g.op && ex.p1 == g.p1 && ex.p2 == g.p2 && ex.prim == g.prim {
			return i, false
		}
	}
	if int(rep.count) >= ME_MAX_GENES { return 0xFF, false }
	idx = rep.count
	ng := g
	ng.active = true
	rep.genes[idx] = ng
	rep.count += 1
	return idx, true
}

me_mod_bit :: #force_inline proc "contextless" (m: ^Me_Mod, a, b: int) -> u8 {
	switch m.prim {
	case .RANK1:
		ua := (m.u_bits >> uint(a)) & 1
		vb := (m.v_bits >> uint(b)) & 1
		return u8(ua ~ vb ~ 1)
	case .XOR_DYADIC:
		return u8((m.mask16 >> uint((a ~ b) & 15)) & 1)
	case .CIRCULANT:
		return u8((m.mask16 >> uint((a - b) & 15)) & 1)
	case .ULTRA_2ADIC:
		return u8((m.mask16 >> uint(me_ygg_depth(a, b))) & 1)
	}
	return 1
}

me_mod_weight :: #force_inline proc "contextless" (op: Me_Op, m: ^Me_Mod, a, b: int) -> i32 {
	bt := me_mod_bit(m, a, b)
	if op == .GATE_SGN { return 1 if bt != 0 else -1 }
	if op == .PROMOTE  { return 1 if bt != 0 else 0 }
	return 1
}

me_base_eval :: #force_inline proc "contextless" (o: ^Me_Organ, a, b: int) -> i32 {
	switch o.prim {
	case .RANK1:       return cap.cap_factor_eval(&o.fac, a, b)
	case .XOR_DYADIC:  return i32(o.lut[(a ~ b) & 15])
	case .CIRCULANT:   return i32(o.lut[(a - b) & 15])
	case .ULTRA_2ADIC: return i32(o.lut[me_ygg_depth(a, b)])
	}
	return 0
}

me_organ_eval :: #force_inline proc "contextless" (o: ^Me_Organ, a, b: int) -> i32 {
	if !o.active { return 0 }
	v := me_base_eval(o, a, b)
	if v == 0 { return 0 }
	for mi in 0..<int(o.n_mods) {
		v *= me_mod_weight(o.mod_op[mi], &o.mods[mi], a, b)
		if v == 0 { return 0 }
	}
	return v
}

me_pred :: proc "contextless" (org: ^Me_Organism, a, b: int) -> i32 {
	s := i32(cap.cap_e_get(&org.e, a, b))
	for i in 0..<ME_MAX_ORG {
		if org.organs[i].active { s += me_organ_eval(&org.organs[i], a, b) }
	}
	return s
}

me_snapshot_omega :: proc "contextless" (org: ^Me_Organism, out: ^[ME_N][ME_N]i32) {
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			out[a][b] = me_pred(org, a, b) if cap.cap_omega_has(&org.omega, a, b) else 0
		}
	}
}

me_packed_bytes :: proc "contextless" (org: ^Me_Organism) -> u64 {
	b: u64 = 32 + u64(org.e.count) * 3
	for i in 0..<ME_MAX_ORG {
		if org.organs[i].active { b += u64(org.organs[i].pack_b) }
	}
	return b
}

me_observe :: proc "contextless" (org: ^Me_Organism, a, b: int, target: i32) {
	cap.cap_omega_set(&org.omega, a, b)
	err := target - me_pred(org, a, b)
	if err != 0 {
		_ = cap.cap_e_add_checked(&org.e, a, b, crd.crd_clamp(err, -256, 256))
	}
}

me_absorb_organ :: proc "contextless" (org: ^Me_Organism, cand: ^Me_Organ) -> bool {
	slot := -1
	for i in 0..<ME_MAX_ORG {
		if !org.organs[i].active { slot = i; break }
	}
	if slot < 0 { return false }

	snap: [ME_N][ME_N]i32
	me_snapshot_omega(org, &snap)
	backup_e := org.e
	backup_org := org.organs[slot]
	backup_seq := org.next_seq

	o := cand^
	o.active = true
	o.born_seq = org.next_seq
	org.next_seq += 1
	org.organs[slot] = o

	ok := true
	for a in 0..<ME_N {
		if !ok { break }
		for b in 0..<ME_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := me_organ_eval(&org.organs[slot], a, b)
			if d != 0 && !cap.cap_e_add_checked(&org.e, a, b, -d) {
				ok = false
				break
			}
		}
	}
	if ok {
		drifts: u32 = 0
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cap.cap_omega_has(&org.omega, a, b) && me_pred(org, a, b) != snap[a][b] {
					drifts += 1
				}
			}
		}
		org.conserve_checks += 1
		org.conserve_drifts += drifts
		if drifts != 0 { ok = false }
	}
	if !ok {
		org.e = backup_e
		org.organs[slot] = backup_org
		org.next_seq = backup_seq
		org.rollback_count += 1
		return false
	}
	org.births += 1
	if o.gen == 1 { org.gen1_births += 1 }
	if o.gen >= 2 { org.gen2_births += 1 }
	org.xor_spec_nz += u32(o.spec_nz)
	return true
}

me_reverse_organ :: proc "contextless" (org: ^Me_Organism, slot: int) -> bool {
	if slot < 0 || slot >= ME_MAX_ORG || !org.organs[slot].active { return false }
	snap: [ME_N][ME_N]i32
	me_snapshot_omega(org, &snap)
	backup_e := org.e
	backup_org := org.organs[slot]

	ok := true
	for a in 0..<ME_N {
		if !ok { break }
		for b in 0..<ME_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := me_organ_eval(&backup_org, a, b)
			if d != 0 && !cap.cap_e_add_checked(&org.e, a, b, d) {
				ok = false
				break
			}
		}
	}
	if ok {
		org.organs[slot] = {}
		drifts: u32 = 0
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cap.cap_omega_has(&org.omega, a, b) && me_pred(org, a, b) != snap[a][b] {
					drifts += 1
				}
			}
		}
		org.conserve_checks += 1
		org.conserve_drifts += drifts
		if drifts != 0 { ok = false }
	}
	if !ok {
		org.e = backup_e
		org.organs[slot] = backup_org
		org.rollback_count += 1
		return false
	}
	org.reversals += 1
	return true
}

me_code_bits :: #force_inline proc "contextless" (v: i64) -> i64 {
	if v == 0 { return 1 }
	av := u64(-v) if v < 0 else u64(v)
	return 6 + (i64(63 - bits.count_leading_zeros(av)) << 1)
}

me_div_round_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if den <= 0 { return 0 }
	neg := num < 0
	an := (-num if neg else num) + (den >> 1)
	q: i64 = 0
	for an >= den { an -= den; q += 1 }
	return -q if neg else q
}

me_trimmed_mean_i8 :: proc "contextless" (vals: []i16, ops: ^u64) -> i8 {
	n := min(len(vals), 64)
	if n == 0 { return 0 }
	tmp: [64]i16
	for i in 0..<n { tmp[i] = vals[i] }
	for i := 1; i < n; i += 1 {
		key := tmp[i]
		j := i - 1
		for j >= 0 && tmp[j] > key {
			tmp[j + 1] = tmp[j]
			j -= 1
			if ops != nil { ops^ += 1 }
		}
		tmp[j + 1] = key
		if ops != nil { ops^ += 1 }
	}
	trim := n >> 3
	if trim == 0 && n >= 5 { trim = 1 }
	lo, hi := trim, n - trim
	if hi <= lo { lo = 0; hi = n }
	sum: i64 = 0
	for i in lo..<hi {
		sum += i64(tmp[i])
		if ops != nil { ops^ += 1 }
	}
	return i8(crd.crd_clamp(i32(me_div_round_i64(sum, i64(hi - lo))), -12, 12))
}

me_score_mdl :: proc "contextless" (org: ^Me_Organism, cand: ^Me_Organ, score_split: int) -> (mdl_gain: i64, l1_drop: i64) {
	org.mdl_score_calls += 1
	bb, ba, lb, la: i64
	tmp := cand^
	tmp.active = true
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			org.prim_cell_ops += 1
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			if score_split >= 0 && me_split_half(a, b) != score_split { continue }
			ev := i64(cap.cap_e_get(&org.e, a, b))
			ev2 := ev - i64(me_organ_eval(&tmp, a, b))
			bb += me_code_bits(ev)
			ba += me_code_bits(ev2)
			lb += me_abs_i64(ev)
			la += me_abs_i64(ev2)
		}
	}
	l1_drop = lb - la
	cost_bits := (i64(cand.pack_b) << 3) if score_split < 0 else (i64(cand.pack_b) << 2)
	mdl_gain = (bb - ba) - cost_bits
	return
}
