package meiosis_a001

// ============================================================================
// PANTHEON · MEIOSIS-A001 · Functional Speciation Through Mathematical Reproduction
//
// Strictly separates TWO typed sub-algebras (never conflated!):
//   1. .FIELD     : Pointwise coupling laws (a,b) in [0..15]^2 -> i32
//                   Conservative C = sum G_i + E with atomic (org, rep) rollback.
//                   Live donors: cap-frozen (080), walshveil (067), yggdrasil (061), credit (021).
//   2. .TRANSFORM : Executable reversible bijections on pal.Planes (256-bit state)
//                   and [2]pal.Planes (512-bit direct product), with exact inverses.
//                   Live donor: palindromia (060).
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero world IDs, zero target formulas, zero test labels in any learner.
// Zero edits to any frozen or donor package.
// ============================================================================

import "base:runtime"
import "core:math/bits"
import cap "../../cap-frozen/src"
import ygg "../../yggdrasil/src"
import crd "../../credit/src"

MS_N           :: 16
MS_MAX_ORG     :: 6
MS_MAX_NODES   :: 8
MS_MAX_FGENES  :: 24
MS_MAX_TGENES  :: 32
MS_SEEDS       :: 12
MS_MAGIC       :: u32(0x4D53_0001) // "MS\x00\x01"

// Strict algebra tag: pointwise coupling laws vs executable state transforms!
Ms_Subalgebra :: enum u8 {
	FIELD     = 0,
	TRANSFORM = 1,
}

// Gen-0 inherited MORPHOGEN pointwise primitives ONLY (zero predefined 5th species!).
Ms_Prim :: enum u8 {
	RANK1       = 0, // cap-frozen: s * u(a) * v(b), 10 B
	XOR_DYADIC  = 1, // walshveil: f(a ^ b), 16 B
	CIRCULANT   = 2, // Z/16Z cyclic: g((a - b) & 15), 16 B
	ULTRA_2ADIC = 3, // yggdrasil: h(min(ctz(a^b), 4)), 5 B (compressed sub-algebra of XOR!)
}

// Typed .FIELD reproductive grammar (binary reactions over earlier .FIELD genes!)
Ms_Field_Op :: enum u8 {
	PRIMITIVE   = 0,
	GATE_SGN    = 1, // P1(a,b) * sgn(P2(a,b))              [inherited MORPHOGEN-EVO]
	PROMOTE     = 2, // P1(a,b) * 1[mask(P2(a,b)) == 1]     [inherited MORPHOGEN-EVO]
	HADAMARD    = 3, // P1(a,b) * P2(a,b) integer product   [NEW]
	ADD         = 4, // P1(a,b) + P2(a,b)                   [NEW - redundancy control]
	SUB         = 5, // P1(a,b) - P2(a,b)                   [NEW - redundancy control]
	TENSOR_KRON = 6, // P1_4(a>>2,b>>2) * P2_4(a&3,b&3)     [NEW - 4x4 (x) 4x4 -> 16x16!]
	ADD_COMM    = 7, // P1(a,b)*P2(b,a) - P2(a,b)*P1(b,a)   [NEW - antisymmetric commutator]
	MAT_COMM    = 8, // s * (X_k * C_d - C_d * X_k)         [NEW - noncommutative matrix commutator!]
}

// Functional speciation flags tracked separately from syntactic genealogy!
MS_SPEC_SYNTACTIC_NOVEL :: u8(1 << 0)
MS_SPEC_FUNC_EQUIV_DUP  :: u8(1 << 1) // collides with existing gene's canonical behavior hash
MS_SPEC_MASK_EQUIV_DUP  :: u8(1 << 2) // same sign/mask function (e.g. 2ADIC coarsening vs XOR!)
MS_SPEC_STERILE_COLLAPSE:: u8(1 << 3) // identically zero / trivial / identity
MS_SPEC_REP_NOVEL       :: u8(1 << 4) // strictly beats every shallower gen / single parent in MDL

// Heritable .FIELD species gene (genealogy + zero fitted parameters!).
Ms_Field_Gene :: struct {
	subalg:    Ms_Subalgebra, // always .FIELD
	op:        Ms_Field_Op,
	gen:       u8, // 0 = primitive, 1..4 = reproductive ancestry depth
	prim:      u8, // valid when op == .PRIMITIVE
	p1:        u8, // carrier / left parent gene index in rep
	p2:        u8, // modulator / right parent gene index in rep
	pack_b:    u8, // exact packed parameter bytes + gene header
	flags:     u8, // MS_SPEC_*
	active:    bool,
	sheltered: bool,
	_pad:      [2]u8,
	func_hash: u64, // canonical behavior hash of latest admitted instance (256 cells, audit only)
	mask_hash: u64, // canonical support/sign pattern hash (detects 2ADIC vs XOR equivalence!)
}

Ms_Field_Rep :: struct {
	genes: [MS_MAX_FGENES]Ms_Field_Gene,
	count: u8,
}

// Compact post-order AST node inside an instantiated .FIELD organ (supports depth 0..4, zero recursion!).
Ms_Field_Node :: struct {
	op:    Ms_Field_Op,
	prim:  Ms_Prim,
	lhs:   u8,
	rhs:   u8,
	scale: i8,
	k_idx: u8, // MAT_COMM X_k
	d_idx: u8, // MAT_COMM C_d
	_pad:  u8,
	fac:   cap.Cap_Factor,
	lut:   [16]i8, // used for primitive LUT, HADAMARD multiplier, TENSOR 4x4 LUT, ADD_COMM odd LUT
	mod_m: u16,    // 16-bit mask for GATE_SGN / PROMOTE
	mod_u: u16,    // RANK1 modulator u_bits
	mod_v: u16,    // RANK1 modulator v_bits
}

Ms_Field_Organ :: struct {
	gene_idx:  u8,
	gen:       u8,
	top_op:    Ms_Field_Op,
	n_nodes:   u8,
	active:    bool,
	sheltered: bool,
	pack_b:    u8,
	spec_nz:   u8, // live walshveil FWHT non-zero mode count when XOR participates
	nodes:     [MS_MAX_NODES]Ms_Field_Node,
	born_seq:  u16,
	last_hit:  u16,
}

// Persistent .FIELD organism (conservative C = sum_i G_i + E on Omega).
Ms_Organism :: struct {
	organs:               [MS_MAX_ORG]Ms_Field_Organ,
	e:                    cap.Cap_Sparse_E,
	omega:                cap.Cap_Omega,
	next_seq:             u16,
	tick:                 u16,
	births:               u32,
	reversals:            u32,
	wakes:                u32,
	gen1_births:          u32,
	gen2_births:          u32,
	gen3_births:          u32,
	gen4_births:          u32,
	cand_evals:           u64,
	fit_calls:            u64,
	mod_em_calls:         u64,
	mdl_calls:            u64,
	prim_cell_ops:        u64,
	conserve_checks:      u32,
	conserve_drifts:      u32,
	rollback_count:       u32,
	rep_rollbacks:        u32,
	tx_refusals_rep_full: u32,
	sterile_rejects:      u32,
	equiv_dups:           u32,
	xor_spec_nz:          u32,
	max_gen_born:         u8,
	_pad:                 [3]u8,
}

// 8 Paired Control Arms (Section 6).
Ms_Arm :: enum u8 {
	C0_STATIC_4           = 0,
	C1_MORPH_EVO          = 1,
	C2_EXPANDED_NO_INHERIT= 2,
	C3_RANDOM_REPRO       = 3,
	C4_RESIDUAL_DIRECTED  = 4,
	C5_INHERIT_FROZEN     = 5,
	C6_INHERIT_CONT       = 6,
	C7_FLAT_SYMBOLIC      = 7,
}

Ms_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	hab_id:      u8,
	arm_id:      u8,
	rep_count:   u8,
	max_gen:     u8,
	trials:      u32,
	un_ne_ok:    u32,
	un_ne_tot:   u32,
	drifts:      u32,
	un_ne_ae:    u64,
	cell_ops:    u64,
	origin_root: u64,
}
#assert(size_of(Ms_Receipt_64) == 64 && align_of(Ms_Receipt_64) == 64)

// Live yggdrasil wrapper keeping callers contextless (zero edits to yggdrasil!).
ms_ygg_depth :: #force_inline proc "contextless" (a, b: int) -> int {
	context = runtime.default_context()
	return ygg.depth_bin(u64(a), u64(b), 4)
}

ms_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

ms_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

ms_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

ms_split_half :: #force_inline proc "contextless" (a, b: int) -> int {
	h := u64((a << 4) | b) + 0x9E37_79B9_7F4A_7C15
	h = (h ~ (h >> 30)) * 0xBF58_476D_1CE4_E5B9
	h = (h ~ (h >> 27)) * 0x94D0_49BB_1331_11EB
	return int((h ~ (h >> 31)) & 1)
}

// Pure subtraction rounded integer division (zero `/` or `%` inside src/*.odin!).
// Guards against huge quotients by binary shift-subtract long division!
ms_div_round_i64 :: proc "contextless" (num, den: i64) -> i64 {
	if den <= 0 { return 0 }
	neg := num < 0
	un := u64(-num) if neg else u64(num)
	ud := u64(den)
	un += ud >> 1
	q: u64 = 0
	if un >= ud {
		sh := uint(bits.leading_zeros(ud) - bits.leading_zeros(un))
		d := ud << sh
		for {
			if un >= d {
				un -= d
				q |= u64(1) << sh
			}
			if sh == 0 { break }
			sh -= 1
			d >>= 1
		}
	}
	return -i64(q) if neg else i64(q)
}

ms_prim_bytes :: #force_inline proc "contextless" (p: Ms_Prim) -> u8 {
	switch p {
	case .RANK1:       return 10
	case .XOR_DYADIC:  return 16
	case .CIRCULANT:   return 16
	case .ULTRA_2ADIC: return 5
	}
	return 0
}

ms_mod_bytes :: #force_inline proc "contextless" (p: Ms_Prim) -> u8 {
	switch p {
	case .RANK1:       return 4
	case .XOR_DYADIC:  return 2
	case .CIRCULANT:   return 2
	case .ULTRA_2ADIC: return 1
	}
	return 0
}

ms_rep_init_gen0 :: proc "contextless" (rep: ^Ms_Field_Rep) {
	rep^ = {}
	for p in Ms_Prim {
		i := u8(p)
		rep.genes[i] = Ms_Field_Gene{
			subalg = .FIELD,
			op     = .PRIMITIVE,
			gen    = 0,
			prim   = i,
			pack_b = ms_prim_bytes(p),
			active = true,
		}
	}
	rep.count = 4
}

ms_rep_register :: proc "contextless" (rep: ^Ms_Field_Rep, g: Ms_Field_Gene) -> (idx: u8, added: bool) {
	if g.subalg != .FIELD { return 0xFF, false }
	for i in u8(0)..<rep.count {
		ex := rep.genes[i]
		if ex.active && ex.op == g.op && ex.p1 == g.p1 && ex.p2 == g.p2 && ex.prim == g.prim {
			return i, false
		}
	}
	if int(rep.count) >= MS_MAX_FGENES { return 0xFF, false }
	idx = rep.count
	ng := g
	ng.active = true
	ng.flags |= MS_SPEC_SYNTACTIC_NOVEL
	rep.genes[idx] = ng
	rep.count += 1
	return idx, true
}

// Exact basis matrix commutator [X_k, C_d](a, b) = 1[((a^k)-d)&15 == b] - 1[((a-d)&15)^k == b].
ms_mat_comm_basis :: #force_inline proc "contextless" (k, d, a, b: int) -> i32 {
	b1 := ((a ~ (k & 15)) - (d & 15)) & 15
	b2 := ((a - (d & 15)) & 15) ~ (k & 15)
	v: i32 = 0
	if b == b1 { v += 1 }
	if b == b2 { v -= 1 }
	return v
}

// Non-recursive post-order node evaluator (supports arbitrary Gen-0..Gen-4 ASTs!).
ms_node_mod_bit :: #force_inline proc "contextless" (nd: ^Ms_Field_Node, a, b: int) -> u8 {
	switch nd.prim {
	case .RANK1:
		ua := (nd.mod_u >> uint(a)) & 1
		vb := (nd.mod_v >> uint(b)) & 1
		return u8(ua ~ vb ~ 1)
	case .XOR_DYADIC:
		return u8((nd.mod_m >> uint((a ~ b) & 15)) & 1)
	case .CIRCULANT:
		return u8((nd.mod_m >> uint((a - b) & 15)) & 1)
	case .ULTRA_2ADIC:
		return u8((nd.mod_m >> uint(ms_ygg_depth(a, b))) & 1)
	}
	return 1
}

ms_node_lut_idx :: #force_inline proc "contextless" (p: Ms_Prim, a, b: int) -> int {
	switch p {
	case .XOR_DYADIC:  return (a ~ b) & 15
	case .CIRCULANT:   return (a - b) & 15
	case .ULTRA_2ADIC: return ms_ygg_depth(a, b)
	case .RANK1:       return 0
	}
	return 0
}

ms_kron_4_eval :: #force_inline proc "contextless" (p: Ms_Prim, lut: ^[16]i8, fac: ^cap.Cap_Factor, a4, b4: int) -> i32 {
	switch p {
	case .RANK1:
		ua: i32 = 1 if ((fac.u_bits >> uint(a4 & 3)) & 1) != 0 else -1
		vb: i32 = 1 if ((fac.v_bits >> uint(b4 & 3)) & 1) != 0 else -1
		return i32(fac.scale) * ua * vb
	case .XOR_DYADIC:
		return i32(lut[(a4 ~ b4) & 3])
	case .CIRCULANT:
		return i32(lut[(a4 - b4) & 3])
	case .ULTRA_2ADIC:
		d := min(int(bits.count_trailing_zeros(u64((a4 ~ b4) & 3))), 2)
		return i32(lut[d])
	}
	return 0
}

ms_organ_eval :: proc "contextless" (o: ^Ms_Field_Organ, a, b: int) -> i32 {
	if !o.active || o.n_nodes == 0 { return 0 }
	vals: [MS_MAX_NODES]i32
	n := int(o.n_nodes)
	if n > MS_MAX_NODES { n = MS_MAX_NODES }
	for i in 0..<n {
		nd := &o.nodes[i]
		switch nd.op {
		case .PRIMITIVE:
			switch nd.prim {
			case .RANK1:       vals[i] = cap.cap_factor_eval(&nd.fac, a, b)
			case .XOR_DYADIC:  vals[i] = i32(nd.lut[(a ~ b) & 15])
			case .CIRCULANT:   vals[i] = i32(nd.lut[(a - b) & 15])
			case .ULTRA_2ADIC: vals[i] = i32(nd.lut[ms_ygg_depth(a, b)])
			}
		case .GATE_SGN:
			lv := vals[nd.lhs]
			bt := ms_node_mod_bit(nd, a, b)
			vals[i] = lv if bt != 0 else -lv
		case .PROMOTE:
			bt := ms_node_mod_bit(nd, a, b)
			vals[i] = vals[nd.lhs] if bt != 0 else 0
		case .HADAMARD:
			lv := vals[nd.lhs]
			if lv == 0 {
				vals[i] = 0
			} else if nd.prim == .RANK1 {
				vals[i] = lv * cap.cap_factor_eval(&nd.fac, a, b)
			} else {
				vals[i] = lv * i32(nd.lut[ms_node_lut_idx(nd.prim, a, b)])
			}
		case .ADD:
			vals[i] = vals[nd.lhs] + vals[nd.rhs]
		case .SUB:
			vals[i] = vals[nd.lhs] - vals[nd.rhs]
		case .TENSOR_KRON:
			// lhs encodes high 2-bit 4x4 kernel (prim + fac/lut), rhs encodes low 2-bit 4x4 kernel!
			ln := &o.nodes[nd.lhs]
			rn := &o.nodes[nd.rhs]
			lv := ms_kron_4_eval(ln.prim, &ln.lut, &ln.fac, a >> 2, b >> 2)
			rv := ms_kron_4_eval(rn.prim, &rn.lut, &rn.fac, a & 3, b & 3)
			vals[i] = lv * rv
		case .ADD_COMM:
			// Antisymmetric pointwise commutator: X(a^b) * (g((b-a)&15) - g((a-b)&15)) -> stored as X_lut * odd_C_lut
			ln := &o.nodes[nd.lhs]
			rn := &o.nodes[nd.rhs]
			xv := i32(ln.lut[(a ~ b) & 15])
			cv := i32(rn.lut[(a - b) & 15])
			vals[i] = xv * cv
		case .MAT_COMM:
			vals[i] = i32(nd.scale) * ms_mat_comm_basis(int(nd.k_idx), int(nd.d_idx), a, b)
		}
	}
	return vals[n - 1]
}

ms_pred :: proc "contextless" (org: ^Ms_Organism, a, b: int) -> i32 {
	s := i32(cap.cap_e_get(&org.e, a, b))
	for i in 0..<MS_MAX_ORG {
		if org.organs[i].active && !org.organs[i].sheltered {
			s += ms_organ_eval(&org.organs[i], a, b)
		}
	}
	return s
}

ms_snapshot_omega :: proc "contextless" (org: ^Ms_Organism, out: ^[MS_N][MS_N]i32) {
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			out[a][b] = ms_pred(org, a, b) if cap.cap_omega_has(&org.omega, a, b) else 0
		}
	}
}

ms_packed_bytes :: proc "contextless" (org: ^Ms_Organism) -> u64 {
	b: u64 = 32 + u64(org.e.count) * 3
	for i in 0..<MS_MAX_ORG {
		if org.organs[i].active && !org.organs[i].sheltered {
			b += u64(org.organs[i].pack_b)
		}
	}
	return b
}

ms_observe :: proc "contextless" (org: ^Ms_Organism, a, b: int, target: i32) {
	org.tick += 1
	cap.cap_omega_set(&org.omega, a, b)
	err := target - ms_pred(org, a, b)
	if err != 0 {
		_ = cap.cap_e_add_checked(&org.e, a, b, crd.crd_clamp(err, -256, 256))
	}
}

// Canonical behavioral fingerprints (sign-normalized raw values & support mask).
ms_canon_hashes :: proc "contextless" (cand: ^Ms_Field_Organ) -> (func_hash: u64, mask_hash: u64, all_zero: bool) {
	tmp := cand^
	tmp.active = true
	tmp.sheltered = false
	first_sign: i32 = 0
	fh: u64 = 0xCBF2_9CE4_8422_2325
	mh: u64 = 0xCBF2_9CE4_8422_2325
	all_zero = true
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			v := ms_organ_eval(&tmp, a, b)
			if v != 0 {
				all_zero = false
				if first_sign == 0 { first_sign = 1 if v > 0 else -1 }
			}
			nv := v * first_sign if first_sign != 0 else v
			fh = (fh ~ u64(u32(nv))) * 0x1000_0000_1B3
			mv: u64 = 1 if v > 0 else (2 if v < 0 else 0)
			if first_sign < 0 {
				if mv == 1 { mv = 2 } else if mv == 2 { mv = 1 }
			}
			mh = (mh ~ mv) * 0x1000_0000_1B3
		}
	}
	return fh, mh, all_zero
}

ms_absorb_organ :: proc "contextless" (org: ^Ms_Organism, cand: ^Ms_Field_Organ) -> bool {
	slot := -1
	for i in 0..<MS_MAX_ORG {
		if !org.organs[i].active { slot = i; break }
	}
	if slot < 0 { return false }

	snap: [MS_N][MS_N]i32
	ms_snapshot_omega(org, &snap)
	backup_e := org.e
	backup_org := org.organs[slot]
	backup_seq := org.next_seq

	o := cand^
	o.active = true
	o.sheltered = false
	o.born_seq = org.next_seq
	o.last_hit = org.tick
	org.next_seq += 1
	org.organs[slot] = o

	ok := true
	for a in 0..<MS_N {
		if !ok { break }
		for b in 0..<MS_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := ms_organ_eval(&org.organs[slot], a, b)
			if d != 0 && !cap.cap_e_add_checked(&org.e, a, b, -d) {
				ok = false
				break
			}
		}
	}
	if ok {
		drifts: u32 = 0
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if cap.cap_omega_has(&org.omega, a, b) && ms_pred(org, a, b) != snap[a][b] {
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
	else if o.gen == 2 { org.gen2_births += 1 }
	else if o.gen == 3 { org.gen3_births += 1 }
	else if o.gen >= 4 { org.gen4_births += 1 }
	if o.gen > org.max_gen_born { org.max_gen_born = o.gen }
	org.xor_spec_nz += u32(o.spec_nz)
	return true
}

// Losslessly shelter an active organ (moves its prediction back into E on Omega, retains structure for wake!).
ms_shelter_organ :: proc "contextless" (org: ^Ms_Organism, slot: int) -> bool {
	if slot < 0 || slot >= MS_MAX_ORG || !org.organs[slot].active || org.organs[slot].sheltered { return false }
	snap: [MS_N][MS_N]i32
	ms_snapshot_omega(org, &snap)
	backup_e := org.e
	backup_org := org.organs[slot]

	ok := true
	for a in 0..<MS_N {
		if !ok { break }
		for b in 0..<MS_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := ms_organ_eval(&backup_org, a, b)
			if d != 0 && !cap.cap_e_add_checked(&org.e, a, b, d) {
				ok = false
				break
			}
		}
	}
	if ok {
		org.organs[slot].sheltered = true
		drifts: u32 = 0
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if cap.cap_omega_has(&org.omega, a, b) && ms_pred(org, a, b) != snap[a][b] {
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

ms_wake_organ :: proc "contextless" (org: ^Ms_Organism, slot: int) -> bool {
	if slot < 0 || slot >= MS_MAX_ORG || !org.organs[slot].active || !org.organs[slot].sheltered { return false }
	snap: [MS_N][MS_N]i32
	ms_snapshot_omega(org, &snap)
	backup_e := org.e
	backup_org := org.organs[slot]

	ok := true
	for a in 0..<MS_N {
		if !ok { break }
		for b in 0..<MS_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := ms_organ_eval(&backup_org, a, b)
			if d != 0 && !cap.cap_e_add_checked(&org.e, a, b, -d) {
				ok = false
				break
			}
		}
	}
	if ok {
		org.organs[slot].sheltered = false
		org.organs[slot].last_hit = org.tick
		drifts: u32 = 0
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if cap.cap_omega_has(&org.omega, a, b) && ms_pred(org, a, b) != snap[a][b] {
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
	org.wakes += 1
	return true
}

// ATOMIC cross-state transaction across BOTH (org, rep)!
ms_commit_gene_and_absorb :: proc "contextless" (
	org: ^Ms_Organism,
	rep: ^Ms_Field_Rep,
	cand: ^Ms_Field_Organ,
	gene: Ms_Field_Gene,
	is_new: bool,
	promote_to_rep: bool,
) -> (born: bool, new_species_born: bool) {
	backup_rep := rep^
	c := cand^
	added := false
	if is_new && promote_to_rep {
		gid, was_added := ms_rep_register(rep, gene)
		if gid == 0xFF {
			rep^ = backup_rep
			org.tx_refusals_rep_full += 1
			return false, false
		}
		c.gene_idx = gid
		added = was_added
	}
	born = ms_absorb_organ(org, &c)
	if !born {
		if is_new && promote_to_rep && added {
			rep^ = backup_rep
			org.rep_rollbacks += 1
		}
		return false, false
	}
	return true, added
}

ms_code_bits :: #force_inline proc "contextless" (v: i64) -> i64 {
	if v == 0 { return 1 }
	av := u64(-v) if v < 0 else u64(v)
	return 6 + (i64(63 - bits.count_leading_zeros(av)) << 1)
}

ms_trimmed_mean_i8 :: proc "contextless" (vals: []i16, ops: ^u64) -> i8 {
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
	return i8(crd.crd_clamp(i32(ms_div_round_i64(sum, i64(hi - lo))), -12, 12))
}

ms_score_mdl :: proc "contextless" (org: ^Ms_Organism, cand: ^Ms_Field_Organ, score_split: int) -> (mdl_gain: i64, l1_drop: i64) {
	org.mdl_calls += 1
	bb, ba, lb, la: i64
	tmp := cand^
	tmp.active = true
	tmp.sheltered = false
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			org.prim_cell_ops += 1
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			if score_split >= 0 && ms_split_half(a, b) != score_split { continue }
			ev := i64(cap.cap_e_get(&org.e, a, b))
			ev2 := ev - i64(ms_organ_eval(&tmp, a, b))
			bb += ms_code_bits(ev)
			ba += ms_code_bits(ev2)
			lb += ms_abs_i64(ev)
			la += ms_abs_i64(ev2)
		}
	}
	l1_drop = lb - la
	cost_bits := (i64(cand.pack_b) << 3) if score_split < 0 else (i64(cand.pack_b) << 2)
	mdl_gain = (bb - ba) - cost_bits
	return
}

// Re-audit active organs against current Omega: shelter any organ that now hurts residual L1!
ms_audit_and_shelter :: proc "contextless" (org: ^Ms_Organism) {
	for slot in 0..<MS_MAX_ORG {
		if !org.organs[slot].active || org.organs[slot].sheltered { continue }
		o := org.organs[slot]
		l1_with: i64 = 0
		l1_without: i64 = 0
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if !cap.cap_omega_has(&org.omega, a, b) { continue }
				ev := i64(cap.cap_e_get(&org.e, a, b))
				fv := i64(ms_organ_eval(&o, a, b))
				l1_with += ms_abs_i64(ev)
				l1_without += ms_abs_i64(ev + fv)
			}
		}
		if l1_without + 16 < l1_with {
			_ = ms_shelter_organ(org, slot)
		}
	}
}

// Try waking a previously sheltered organ before running expensive reproduction!
ms_try_wake_sheltered :: proc "contextless" (org: ^Ms_Organism) -> bool {
	best_slot := -1
	best_gain: i64 = 0
	for slot in 0..<MS_MAX_ORG {
		if !org.organs[slot].active || !org.organs[slot].sheltered { continue }
		gain, l1_drop := ms_score_mdl(org, &org.organs[slot], 1)
		if gain > best_gain && gain > 32 && l1_drop >= 32 {
			best_gain = gain
			best_slot = slot
		}
	}
	if best_slot < 0 { return false }
	return ms_wake_organ(org, best_slot)
}
