package morphogen_evo_a002

// ============================================================================
// MORPHOGEN-EVO-A002 · Transactional Two-Parent Reproduction & Op Accounting
// Zero world IDs, zero predefined 5th species, zero floats, zero div/mod.
// ============================================================================

import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import crd "../../credit/src"

me_fit_prim_on_mask :: proc "contextless" (
	prim: Me_Prim,
	res: ^[ME_N][ME_N]i16,
	omg: ^cap.Cap_Omega,
	wmask: ^[ME_N][ME_N]i8,
	fit_split: int,
	out: ^Me_Organ,
	fit_calls: ^u64,
	cell_ops: ^u64,
) -> bool {
	if fit_calls != nil { fit_calls^ += 1 }
	out.prim = prim
	out.spec_nz = 0
	out.fac = {}
	out.lut = {}

	switch prim {
	case .RANK1:
		best_l2: i64 = 0
		found := false
		for seed_row in 0..<ME_N {
			vb_init: u16 = 0
			has_any := false
			for b in 0..<ME_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, seed_row, b) || wmask[seed_row][b] == 0 { continue }
				if fit_split >= 0 && me_split_half(seed_row, b) != fit_split { continue }
				ev := i32(res[seed_row][b]) * i32(wmask[seed_row][b])
				if ev != 0 { has_any = true }
				if ev >= 0 { vb_init |= u16(1) << uint(b) }
			}
			if !has_any { continue }
			ub: u16 = 0
			vb := vb_init
			for _ in 0..<5 {
				nub: u16 = 0
				for a in 0..<ME_N {
					dot: i64 = 0
					for b in 0..<ME_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
						ev := i32(res[a][b]) * i32(wmask[a][b])
						w := i64(crd.crd_clamp(ev, -6, 6))
						dot += w * (1 if (vb & (u16(1) << uint(b))) != 0 else -1)
					}
					if dot >= 0 { nub |= u16(1) << uint(a) }
				}
				ub = nub
				nvb: u16 = 0
				for b in 0..<ME_N {
					dot: i64 = 0
					for a in 0..<ME_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
						ev := i32(res[a][b]) * i32(wmask[a][b])
						w := i64(crd.crd_clamp(ev, -6, 6))
						dot += w * (1 if (ub & (u16(1) << uint(a))) != 0 else -1)
					}
					if dot >= 0 { nvb |= u16(1) << uint(b) }
				}
				vb = nvb
			}
			for sc in i16(1)..=5 {
				f := cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = sc}
				drop: i64 = 0
				for a in 0..<ME_N {
					for b in 0..<ME_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
						ev := i64(res[a][b]) * i64(wmask[a][b])
						if ev > 7 || ev < -7 { continue }
						fv := i64(cap.cap_factor_eval(&f, a, b))
						drop += ev * ev - (ev - fv) * (ev - fv)
					}
				}
				if drop > best_l2 {
					best_l2 = drop
					out.fac = f
					found = true
				}
			}
		}
		return found

	case .XOR_DYADIC:
		vals: [16][64]i16
		cnts: [16]int
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
				if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
				bi := (a ~ b) & 15
				if cnts[bi] < 64 {
					vals[bi][cnts[bi]] = i16(i32(res[a][b]) * i32(wmask[a][b]))
					cnts[bi] += 1
				}
			}
		}
		nz := 0
		spec: [16]i64
		for bi in 0..<16 {
			if cnts[bi] >= 2 {
				out.lut[bi] = me_trimmed_mean_i8(vals[bi][:cnts[bi]], cell_ops)
				if out.lut[bi] != 0 { nz += 1 }
			}
			spec[bi] = i64(out.lut[bi])
		}
		wv.fwht_column(spec[:]) // 4 butterfly stages * 16 bins = 64 ops
		if cell_ops != nil { cell_ops^ += 64 }
		snz: u8 = 0
		for v in spec { if v != 0 { snz += 1 } }
		out.spec_nz = snz
		return nz > 0

	case .CIRCULANT:
		vals: [16][64]i16
		cnts: [16]int
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
				if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
				bi := (a - b) & 15
				if cnts[bi] < 64 {
					vals[bi][cnts[bi]] = i16(i32(res[a][b]) * i32(wmask[a][b]))
					cnts[bi] += 1
				}
			}
		}
		nz := 0
		for bi in 0..<16 {
			if cnts[bi] >= 2 {
				out.lut[bi] = me_trimmed_mean_i8(vals[bi][:cnts[bi]], cell_ops)
				if out.lut[bi] != 0 { nz += 1 }
			}
		}
		return nz > 0

	case .ULTRA_2ADIC:
		vals: [5][64]i16
		cnts: [5]int
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
				if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
				d := me_ygg_depth(a, b)
				if cnts[d] < 64 {
					vals[d][cnts[d]] = i16(i32(res[a][b]) * i32(wmask[a][b]))
					cnts[d] += 1
				}
			}
		}
		nz := 0
		for d in 0..<5 {
			if cnts[d] >= 2 {
				out.lut[d] = me_trimmed_mean_i8(vals[d][:cnts[d]], cell_ops)
				if out.lut[d] != 0 { nz += 1 }
			}
		}
		return nz > 0
	}
	return false
}

me_unpack_e :: proc "contextless" (org: ^Me_Organism, res: ^[ME_N][ME_N]i16) {
	res^ = {}
	for i in 0..<int(org.e.count) {
		k := int(org.e.idx[i])
		res[k >> 4][k & 15] = org.e.val[i]
	}
}

me_fit_l2_drop :: proc "contextless" (res: ^[ME_N][ME_N]i16, omg: ^cap.Cap_Omega, o: ^Me_Organ, fit_split: int, cell_ops: ^u64) -> i64 {
	tmp := o^
	tmp.active = true
	drop: i64 = 0
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if cell_ops != nil { cell_ops^ += 1 }
			if !cap.cap_omega_has(omg, a, b) { continue }
			if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
			ev := i64(res[a][b])
			if ev > 8 || ev < -8 { continue }
			pv := i64(me_organ_eval(&tmp, a, b))
			drop += ev * ev - (ev - pv) * (ev - pv)
		}
	}
	return drop
}

me_update_mod_em :: proc "contextless" (
	mod: ^Me_Mod,
	mod_op: Me_Op,
	res: ^[ME_N][ME_N]i16,
	omg: ^cap.Cap_Omega,
	base: ^Me_Organ,
	fit_split: int,
	mod_calls: ^u64,
	cell_ops: ^u64,
) {
	if mod_calls != nil { mod_calls^ += 1 }
	switch mod.prim {
	case .XOR_DYADIC, .CIRCULANT, .ULTRA_2ADIC:
		nb := 5 if mod.prim == .ULTRA_2ADIC else 16
		corr: [16]i64
		p2sum: [16]i64
		for a in 0..<ME_N {
			for b in 0..<ME_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, a, b) { continue }
				if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
				ev := i64(res[a][b])
				if ev > 7 || ev < -7 { continue }
				pv := i64(me_organ_eval(base, a, b))
				if pv == 0 { continue }
				idx := (a ~ b) & 15
				if mod.prim == .CIRCULANT   { idx = (a - b) & 15 }
				if mod.prim == .ULTRA_2ADIC { idx = me_ygg_depth(a, b) }
				corr[idx] += ev * pv
				p2sum[idx] += pv * pv
			}
		}
		nm: u16 = 0
		for d in 0..<nb {
			if mod_op == .GATE_SGN {
				if corr[d] >= 0 { nm |= u16(1) << uint(d) }
			} else {
				if (corr[d] << 1) >= p2sum[d] { nm |= u16(1) << uint(d) }
			}
		}
		mod.mask16 = nm

	case .RANK1:
		ub := mod.u_bits
		vb := mod.v_bits
		for _ in 0..<3 {
			nub: u16 = 0
			for a in 0..<ME_N {
				dot: i64 = 0
				for b in 0..<ME_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 7 || ev < -7 { continue }
					pv := i64(me_organ_eval(base, a, b))
					if pv == 0 { continue }
					sv: i64 = 1 if (vb & (u16(1) << uint(b))) != 0 else -1
					dot += ev * pv * sv
				}
				if dot >= 0 { nub |= u16(1) << uint(a) }
			}
			ub = nub
			nvb: u16 = 0
			for b in 0..<ME_N {
				dot: i64 = 0
				for a in 0..<ME_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && me_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 7 || ev < -7 { continue }
					pv := i64(me_organ_eval(base, a, b))
					if pv == 0 { continue }
					su: i64 = 1 if (ub & (u16(1) << uint(a))) != 0 else -1
					dot += ev * pv * su
				}
				if dot >= 0 { nvb |= u16(1) << uint(b) }
			}
			vb = nvb
		}
		mod.u_bits = ub
		mod.v_bits = vb
	}
}

me_fill_wmask :: proc "contextless" (wmask: ^[ME_N][ME_N]i8, n_mods: int, mod_op: ^[2]Me_Op, mods: ^[2]Me_Mod, cell_ops: ^u64) {
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if cell_ops != nil { cell_ops^ += 1 }
			w: i32 = 1
			for mi in 0..<n_mods {
				w *= me_mod_weight(mod_op[mi], &mods[mi], a, b)
				if w == 0 { break }
			}
			wmask[a][b] = i8(w)
		}
	}
}

me_fit_gene :: proc "contextless" (
	org: ^Me_Organism,
	rep: ^Me_Repertoire,
	gene_idx: u8,
	fit_split: int,
) -> (best: Me_Organ, ok: bool) {
	g := rep.genes[gene_idx]
	if !g.active || org.e.count == 0 { return }
	res: [ME_N][ME_N]i16
	me_unpack_e(org, &res)

	if g.op == .PRIMITIVE {
		org.cand_evals += 1
		wm: [ME_N][ME_N]i8
		for a in 0..<ME_N { for b in 0..<ME_N { wm[a][b] = 1 } }
		ok = me_fit_prim_on_mask(Me_Prim(g.prim), &res, &org.omega, &wm, fit_split, &best, &org.fit_prim_calls, &org.prim_cell_ops)
		best.gene_idx = gene_idx
		best.gen = 0
		best.op = .PRIMITIVE
		best.pack_b = g.pack_b
		best.n_mods = 0
		return
	}

	base_prim: Me_Prim
	ops: [2]Me_Op
	mod_prims: [2]Me_Prim
	n_mods := 0

	if g.gen == 1 {
		base_prim = Me_Prim(rep.genes[g.p1].prim)
		ops[0] = g.op
		mod_prims[0] = Me_Prim(rep.genes[g.p2].prim)
		n_mods = 1
	} else {
		pg := rep.genes[g.p1]
		if pg.op == .PRIMITIVE { return }
		base_prim = Me_Prim(rep.genes[pg.p1].prim)
		ops[0] = pg.op
		mod_prims[0] = Me_Prim(rep.genes[pg.p2].prim)
		ops[1] = g.op
		mod_prims[1] = Me_Prim(rep.genes[g.p2].prim)
		n_mods = 2
	}

	best_l2: i64 = 0
	wm: [ME_N][ME_N]i8

	if n_mods == 1 && mod_prims[0] == .ULTRA_2ADIC {
		limit: u16 = 16 if ops[0] == .GATE_SGN else 31
		start: u16 = 1
		for mval in start..<limit {
			org.cand_evals += 1
			mods: [2]Me_Mod
			mods[0] = Me_Mod{prim = .ULTRA_2ADIC, mask16 = mval}
			me_fill_wmask(&wm, 1, &ops, &mods, &org.prim_cell_ops)
			cand: Me_Organ
			if !me_fit_prim_on_mask(base_prim, &res, &org.omega, &wm, fit_split, &cand, &org.fit_prim_calls, &org.prim_cell_ops) { continue }
			cand.n_mods = 1
			cand.mod_op = ops
			cand.mods = mods
			d := me_fit_l2_drop(&res, &org.omega, &cand, fit_split, &org.prim_cell_ops)
			if d > best_l2 {
				best_l2 = d
				best = cand
				ok = true
			}
		}
	} else {
		seeds := [6]u16{0xFFFF, 0xAAAA, 0xCCCC, 0xF0F0, 0x00FF, 0x55AA}
		for sidx in 0..<6 {
			org.cand_evals += 1
			mods: [2]Me_Mod
			for mi in 0..<n_mods {
				mods[mi].prim = mod_prims[mi]
				sm := u64(0x9E37_79B9) * u64(sidx + 1) + u64(mi + 1) * 0xBF58_476D
				if sidx == 0 {
					mods[mi].mask16 = 0xFFFF
					mods[mi].u_bits = 0xAAAA
					mods[mi].v_bits = 0xCCCC
				} else if sidx < 4 && mi == 0 {
					mods[mi].mask16 = seeds[sidx]
					mods[mi].u_bits = u16(me_sm64(&sm) & 0xFFFF)
					mods[mi].v_bits = u16(me_sm64(&sm) & 0xFFFF)
				} else {
					mods[mi].mask16 = u16(me_sm64(&sm) & 0xFFFF)
					mods[mi].u_bits = u16(me_sm64(&sm) & 0xFFFF)
					mods[mi].v_bits = u16(me_sm64(&sm) & 0xFFFF)
				}
				if mod_prims[mi] == .ULTRA_2ADIC {
					mods[mi].mask16 &= 0x1F
					if mods[mi].mask16 == 0 { mods[mi].mask16 = 0x1E }
				}
			}

			cand: Me_Organ
			valid := false
			for _ in 0..<6 {
				me_fill_wmask(&wm, n_mods, &ops, &mods, &org.prim_cell_ops)
				if !me_fit_prim_on_mask(base_prim, &res, &org.omega, &wm, fit_split, &cand, &org.fit_prim_calls, &org.prim_cell_ops) {
					valid = false
					break
				}
				valid = true
				for mi in 0..<n_mods {
					tmp := cand
					tmp.active = true
					tmp.n_mods = 0
					for mj in 0..<n_mods {
						if mj == mi { continue }
						tmp.mod_op[tmp.n_mods] = ops[mj]
						tmp.mods[tmp.n_mods] = mods[mj]
						tmp.n_mods += 1
					}
					me_update_mod_em(&mods[mi], ops[mi], &res, &org.omega, &tmp, fit_split, &org.mod_em_calls, &org.prim_cell_ops)
				}
			}
			if !valid { continue }
			me_fill_wmask(&wm, n_mods, &ops, &mods, &org.prim_cell_ops)
			if !me_fit_prim_on_mask(base_prim, &res, &org.omega, &wm, fit_split, &cand, &org.fit_prim_calls, &org.prim_cell_ops) { continue }
			cand.n_mods = u8(n_mods)
			cand.mod_op = ops
			cand.mods = mods
			d := me_fit_l2_drop(&res, &org.omega, &cand, fit_split, &org.prim_cell_ops)
			if d > best_l2 {
				best_l2 = d
				best = cand
				ok = true
			}
		}
	}

	if ok {
		best.gene_idx = gene_idx
		best.gen = g.gen
		best.op = g.op
		best.pack_b = g.pack_b
	}
	return
}

me_offspring_bytes :: proc "contextless" (rep: ^Me_Repertoire, p1, p2: u8) -> u8 {
	return rep.genes[p1].pack_b + me_mod_bytes(Me_Prim(rep.genes[p2].prim)) + 2
}

// ATOMIC cross-state commit across BOTH `org` and `rep`!
// Guarantees:
//   - If `best_is_new && promote_to_rep` and `rep` is full (`gid == 0xFF`),
//     refuses cleanly without mutating `org` or `rep` (never writes gene_idx == 0xFF).
//   - If `me_absorb_organ` fails (full slot, i16 overflow, or conservation drift),
//     rolls back BOTH `org` (inside me_absorb_organ) AND `rep` (`rep^ = backup_rep`),
//     increments `org.rep_rollbacks` when a newly registered gene was reverted,
//     and returns (false, false).
me_commit_gene_and_absorb :: proc "contextless" (
	org: ^Me_Organism,
	rep: ^Me_Repertoire,
	cand: ^Me_Organ,
	gene: Me_Gene,
	is_new: bool,
	promote_to_rep: bool,
) -> (born: bool, new_species_born: bool) {
	backup_rep := rep^
	c := cand^
	added := false
	if is_new && promote_to_rep {
		gid, was_added := me_rep_register(rep, gene)
		if gid == 0xFF {
			rep^ = backup_rep
			org.tx_refusals_rep_full += 1
			return false, false
		}
		c.gene_idx = gid
		added = was_added
	}
	born = me_absorb_organ(org, &c)
	if !born {
		if is_new && promote_to_rep && added {
			rep^ = backup_rep
			org.rep_rollbacks += 1
		}
		return false, false
	}
	return true, added
}

me_evolve_step :: proc "contextless" (
	org: ^Me_Organism,
	rep: ^Me_Repertoire,
	max_gen_allowed: u8,
	allow_repro: bool,
	promote_to_rep: bool,
) -> (born: bool, new_species_born: bool) {
	best_gain: i64 = 0
	best_cand: Me_Organ
	best_is_new := false
	best_gene: Me_Gene
	found := false

	for gi in u8(0)..<rep.count {
		if !rep.genes[gi].active || rep.genes[gi].gen > max_gen_allowed { continue }
		cand, ok := me_fit_gene(org, rep, gi, 0)
		if !ok { continue }
		gain, l1_drop := me_score_mdl(org, &cand, 1)
		if gain > best_gain && l1_drop >= 24 {
			best_gain = gain
			best_cand = cand
			best_is_new = false
			found = true
		}
	}

	rem_l1: i64 = 0
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			org.prim_cell_ops += 1
			if !cap.cap_omega_has(&org.omega, a, b) || me_split_half(a, b) != 1 { continue }
			ev := i64(cap.cap_e_get(&org.e, a, b))
			if found {
				tmp := best_cand; tmp.active = true
				ev -= i64(me_organ_eval(&tmp, a, b))
			}
			rem_l1 += me_abs_i64(ev)
		}
	}

	if allow_repro && max_gen_allowed >= 1 && rem_l1 >= 120 {
		base_count := rep.count
		for p1 in u8(0)..<base_count {
			if !rep.genes[p1].active { continue }
			if rep.genes[p1].gen >= max_gen_allowed { continue }
			if rep.genes[p1].gen > 1 { continue }
			for p2 in u8(0)..<4 {
				if rep.genes[p1].gen == 0 && p1 == p2 { continue }
				if rep.genes[p1].gen == 1 && rep.genes[p1].p2 == p2 { continue }
				for op in ([]Me_Op{.GATE_SGN, .PROMOTE}) {
					child_gen := rep.genes[p1].gen + 1
					if child_gen > max_gen_allowed { continue }
					cg := Me_Gene{
						op     = op,
						gen    = child_gen,
						p1     = p1,
						p2     = p2,
						pack_b = me_offspring_bytes(rep, p1, p2),
						active = true,
					}
					if int(rep.count) >= ME_MAX_GENES { continue }
					dup := false
					for gi in u8(0)..<base_count {
						ex := rep.genes[gi]
						if ex.active && ex.op == cg.op && ex.p1 == cg.p1 && ex.p2 == cg.p2 {
							dup = true; break
						}
					}
					if dup { continue }

					tmp_idx := rep.count
					rep.genes[tmp_idx] = cg
					rep.count += 1
					cand, ok := me_fit_gene(org, rep, tmp_idx, 0)
					rep.genes[tmp_idx] = {}
					rep.count -= 1
					if !ok { continue }

					gain, l1_drop := me_score_mdl(org, &cand, 1)
					min_bar := (best_gain + 48) if found else i64(64)
					if gain > min_bar && l1_drop >= 48 {
						best_gain = gain
						best_cand = cand
						best_is_new = true
						best_gene = cg
						found = true
					}
				}
			}
		}
	}

	if !found { return false, false }
	return me_commit_gene_and_absorb(org, rep, &best_cand, best_gene, best_is_new, promote_to_rep)
}
