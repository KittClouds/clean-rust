package quantsugi

import "core:math/bits"
import qst "../../qst/src"

// Engine A: 32x32 Interferometric Morphogenetic Sheet (Q-KINTSUGI).
//
// Unlike classic kintsugi (which collapses any ambiguous neighbor intersection to EMPTY = 0),
// every cell holds a 16-lane exact Gaussian-integer Z[i] wavefunction (Q_Wave_128) and
// propagates its narrowed support mask across the lattice at 1 cell/beat.
//
// Capabilities beyond classic kintsugi:
//   1. Solves ambiguous holes where local 1-step certainty stalls, via superposed wavefronts.
//   2. Holds multiple overlapping blueprints in exact Schrödinger superposition across the
//      entire 32x32 sheet until a single distant cue collapses all 1024 cells (or refuses
//      cleanly with OPEN_SUPERPOSED if genuinely underdetermined — zero hallucination).
//   3. Cryostasis exact-skipping: calm crystallized cells perform 0 WHT/Grover ops with
//      provable bit-exact parity against eager full-sheet updates.

MAX_WORLDS :: 8

Q_Places :: [WORDS]u64

Q_Morph_Picture :: struct {
	cells: [CELLS]u8, // states in 0..15
}

// Multi-blueprint morphogenetic atlas (1..MAX_WORLDS pictures on a 32x32 grid).
Q_Morph_Atlas :: struct {
	num_worlds:      int,
	toroidal:        bool,
	all_states_mask: u16,
	valid_places:    [MAX_WORLDS]Q_Places,
	home:            [MAX_WORLDS][LANES]Q_Places,
	seen:            [MAX_WORLDS][8][LANES]Q_Places,
}

Q_Morph_Config :: struct {
	cryo_skip:      bool,
	use_wht:        bool, // true = full qst.grover_diffuse_zi (2 WHTs), false = mean_zi
	thaw_suspicion: u8,   // contradicting crystallized neighbors required to thaw
	max_beats:      u32,
}

MORPH_DEFAULT :: Q_Morph_Config{
	cryo_skip      = true,
	use_wht        = true,
	thaw_suspicion = 3,
	max_beats      = 128,
}

Q_Morph_Sheet :: struct {
	wave:       [CELLS]Q_Wave_128, // 128 KiB exact Z[i] tissue (L2-resident)
	supp:       [CELLS]u16,        // active compatible lane mask per cell
	state:      [CELLS]u8,         // collapsed state (valid when phase == .CRYSTAL)
	phase:      [CELLS]Q_Cell_Phase,
	suspicion:  [CELLS]u8,
	grover_arm: [CELLS]u8,         // 0 = not started, 1.. = Grover beats on singleton target
	dirty:      [CELLS]u8,         // 1 if cell or any neighbor changed on previous beat
}

@(private)
places_put :: #force_inline proc "contextless" (p: ^Q_Places, idx: int) {
	p[idx >> 6] |= u64(1) << uint(idx & 63)
}

@(private)
places_any :: #force_inline proc "contextless" (p: ^Q_Places) -> bool {
	acc: u64 = 0
	for w in p {
		acc |= w
	}
	return acc != 0
}

@(private)
places_intersects :: #force_inline proc "contextless" (a, b: ^Q_Places) -> bool {
	acc: u64 = 0
	for i in 0 ..< WORDS {
		acc |= a[i] & b[i]
	}
	return acc != 0
}

@(private)
morph_neighbor :: #force_inline proc "contextless" (idx, dir: int, toroidal: bool) -> (nb: int, ok: bool) {
	x, y := cell_xy(idx)
	nx, ny := x + DX[dir], y + DY[dir]
	if toroidal {
		return cell_index(nx, ny), true
	}
	if nx < 0 || ny < 0 || nx >= SIDE || ny >= SIDE {
		return 0, false
	}
	return (ny << SIDE_SHIFT) | nx, true
}

qk_morph_atlas_init :: proc "contextless" (a: ^Q_Morph_Atlas, toroidal: bool) {
	a^ = {}
	a.toroidal = toroidal
}

qk_morph_atlas_add_world :: proc "contextless" (a: ^Q_Morph_Atlas, pic: ^Q_Morph_Picture) -> bool {
	if a.num_worlds >= MAX_WORLDS {
		return false
	}
	w := a.num_worlds
	a.num_worlds += 1
	for idx in 0 ..< CELLS {
		s := pic.cells[idx] & (LANES - 1)
		a.all_states_mask |= u16(1) << uint(s)
		places_put(&a.valid_places[w], idx)
		places_put(&a.home[w][s], idx)
		for d in 0 ..< 8 {
			nb, ok := morph_neighbor(idx, d, a.toroidal)
			if !ok {
				continue
			}
			ns := pic.cells[nb] & (LANES - 1)
			places_put(&a.seen[w][d][ns], idx)
		}
	}
	return true
}

// Loads a picture as crystallized eigenstates.
qk_morph_sheet_from_picture :: proc "contextless" (s: ^Q_Morph_Sheet, pic: ^Q_Morph_Picture) {
	s^ = {}
	for idx in 0 ..< CELLS {
		st := pic.cells[idx] & (LANES - 1)
		s.state[idx] = st
		s.supp[idx] = u16(1) << uint(st)
		s.phase[idx] = .CRYSTAL
		wave_prepare_eigen(&s.wave[idx], st)
		s.dirty[idx] = 1
	}
}

// Initializes every cell into uniform Z[i] superposition over atlas.all_states_mask.
qk_morph_sheet_superposed :: proc "contextless" (s: ^Q_Morph_Sheet, a: ^Q_Morph_Atlas) {
	s^ = {}
	for idx in 0 ..< CELLS {
		s.supp[idx] = a.all_states_mask
		s.phase[idx] = .SUPERPOSED
		wave_prepare_mask(&s.wave[idx], a.all_states_mask)
		s.dirty[idx] = 1
	}
}

// Sets a single crystal eigenstate seed at (x, y).
qk_morph_seed_cell :: proc "contextless" (s: ^Q_Morph_Sheet, x, y: int, state: u8) {
	idx := cell_index(x, y)
	st := state & (LANES - 1)
	s.state[idx] = st
	s.supp[idx] = u16(1) << uint(st)
	s.phase[idx] = .CRYSTAL
	s.suspicion[idx] = 0
	s.grover_arm[idx] = 0
	wave_prepare_eigen(&s.wave[idx], st)
	s.dirty[idx] = 1
}

// Erases a rectangular hole [x..x+w, y..y+h) into uniform Z[i] superposition.
qk_morph_erase_rect :: proc "contextless" (s: ^Q_Morph_Sheet, a: ^Q_Morph_Atlas, x, y, w, h: int) {
	for dy in 0 ..< h {
		for dx in 0 ..< w {
			idx := cell_index(x + dx, y + dy)
			s.state[idx] = 0
			s.supp[idx] = a.all_states_mask
			s.phase[idx] = .SUPERPOSED
			s.suspicion[idx] = 0
			s.grover_arm[idx] = 0
			wave_prepare_mask(&s.wave[idx], a.all_states_mask)
			s.dirty[idx] = 1
		}
	}
}

// Corrupts a cell to a wrong crystallized eigenstate (simulating wrong-cell damage).
qk_morph_corrupt_cell :: proc "contextless" (s: ^Q_Morph_Sheet, x, y: int, wrong_state: u8) {
	qk_morph_seed_cell(s, x, y, wrong_state)
}

@(private)
mark_neighborhood_dirty :: #force_inline proc "contextless" (dirty: ^[CELLS]u8, idx: int, toroidal: bool) {
	dirty[idx] = 1
	for d in 0 ..< 8 {
		nb, ok := morph_neighbor(idx, d, toroidal)
		if ok {
			dirty[nb] = 1
		}
	}
}

// Computes compatible state mask at cell `idx` from its 8 neighbors' current support masks.
// Returns:
//   good_mask: states consistent with ALL informative neighbors across >= 1 world in atlas.
//   best_mask: states achieving maximum neighbor-agreement count (used on contradiction).
//   max_agree: highest neighbor-agreement count (0..8).
//   info_nbrs: number of informative neighbors (supp != all_states_mask).
@(private)
morph_neighbor_constraints :: proc "contextless" (
	a: ^Q_Morph_Atlas,
	supp: ^[CELLS]u16,
	idx: int,
) -> (good_mask: u16, best_mask: u16, max_agree: int, info_nbrs: int) {
	nbr_idx: [8]int
	nbr_ok: [8]bool
	nbr_supp: [8]u16
	for d in 0 ..< 8 {
		nb, ok := morph_neighbor(idx, d, a.toroidal)
		nbr_idx[d] = nb
		nbr_ok[d] = ok
		if ok {
			ms := supp[nb]
			nbr_supp[d] = ms
			if ms != 0 && ms != a.all_states_mask {
				info_nbrs += 1
			}
		}
	}
	if info_nbrs == 0 {
		return a.all_states_mask, a.all_states_mask, 0, 0
	}

	// Exact multi-world intersection of superposed neighbor unions.
	for w in 0 ..< a.num_worlds {
		could := a.valid_places[w]
		for d in 0 ..< 8 {
			if !nbr_ok[d] {
				continue
			}
			ms := nbr_supp[d]
			if ms == 0 || ms == a.all_states_mask {
				continue
			}
			u: Q_Places
			tmp := ms
			for tmp != 0 {
				bit := bits.count_trailing_zeros(tmp)
				tmp &= tmp - 1
				for wd in 0 ..< WORDS {
					u[wd] |= a.seen[w][d][bit][wd]
				}
			}
			for wd in 0 ..< WORDS {
				could[wd] &= u[wd]
			}
			if !places_any(&could) {
				break
			}
		}
		if !places_any(&could) {
			continue
		}
		all := a.all_states_mask
		for all != 0 {
			st := bits.count_trailing_zeros(all)
			all &= all - 1
			if places_intersects(&could, &a.home[w][st]) {
				good_mask |= u16(1) << uint(st)
			}
		}
	}

	if good_mask != 0 {
		return good_mask, good_mask, info_nbrs, info_nbrs
	}

	// Contradiction fallback: count how many informative neighbors agree per atlas place.
	// Uses 4-bit bit-sliced counter across Q_Places (same algebra as kintsugi FIT, generalized
	// to superposed neighbor unions and multi-world atlases).
	best_count := 0
	for w in 0 ..< a.num_worlds {
		ones, twos, fours, eights: Q_Places
		for d in 0 ..< 8 {
			if !nbr_ok[d] {
				continue
			}
			ms := nbr_supp[d]
			if ms == 0 || ms == a.all_states_mask {
				continue
			}
			u: Q_Places
			tmp := ms
			for tmp != 0 {
				bit := bits.count_trailing_zeros(tmp)
				tmp &= tmp - 1
				for wd in 0 ..< WORDS {
					u[wd] |= a.seen[w][d][bit][wd]
				}
			}
			for wd in 0 ..< WORDS {
				c := u[wd]
				n := ones[wd] & c; ones[wd] ~= c; c = n
				n = twos[wd] & c; twos[wd] ~= c; c = n
				n = fours[wd] & c; fours[wd] ~= c
				eights[wd] |= n
			}
		}
		// Find highest count achieved in this world.
		best_p: Q_Places
		for wd in 0 ..< WORDS {
			best_p[wd] = ones[wd] | twos[wd] | fours[wd] | eights[wd]
		}
		if !places_any(&best_p) {
			continue
		}
		w_count := 0
		if places_intersects(&best_p, &eights) {
			for wd in 0 ..< WORDS { best_p[wd] &= eights[wd] }
			w_count += 8
		}
		if places_intersects(&best_p, &fours) {
			for wd in 0 ..< WORDS { best_p[wd] &= fours[wd] }
			w_count += 4
		}
		if places_intersects(&best_p, &twos) {
			for wd in 0 ..< WORDS { best_p[wd] &= twos[wd] }
			w_count += 2
		}
		if places_intersects(&best_p, &ones) {
			for wd in 0 ..< WORDS { best_p[wd] &= ones[wd] }
			w_count += 1
		}
		if w_count < best_count {
			continue
		}
		if w_count > best_count {
			best_count = w_count
			best_mask = 0
		}
		all := a.all_states_mask
		for all != 0 {
			st := bits.count_trailing_zeros(all)
			all &= all - 1
			if places_intersects(&best_p, &a.home[w][st]) {
				best_mask |= u16(1) << uint(st)
			}
		}
	}
	max_agree = best_count
	return 0, best_mask, max_agree, info_nbrs
}

// Executes one synchronous interferometric beat across the 32x32 sheet.
// Returns the number of cells whose support, phase, or Grover state changed.
qk_morph_beat :: proc "contextless" (
	s: ^Q_Morph_Sheet,
	a: ^Q_Morph_Atlas,
	cfg: Q_Morph_Config,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> (changed: int, refused: bool) {
	prev_supp := s.supp
	prev_phase := s.phase
	prev_state := s.state
	prev_dirty := s.dirty

	next_dirty: [CELLS]u8

	for idx in 0 ..< CELLS {
		// Cryostasis exact-skip: calm CRYSTAL cells whose neighborhood is unchanged
		// perform 0 neighbor intersections and 0 WHT/Grover ops.
		if cfg.cryo_skip && prev_phase[idx] == .CRYSTAL && prev_dirty[idx] == 0 {
			if metrics != nil {
				metrics.cryo_skips += 1
			}
			continue
		}

		if prev_phase[idx] == .REFUSED_OVERFLOW || prev_phase[idx] == .REFUSED_ZERO_NORM {
			refused = true
			continue
		}

		good_mask, best_mask, max_agree, info_nbrs := morph_neighbor_constraints(a, &prev_supp, idx)

		if prev_phase[idx] == .CRYSTAL {
			own_bit := u16(1) << uint(prev_state[idx])
			// Check whether crystallized cell still agrees with its neighborhood.
			contradicted := false
			if info_nbrs > 0 {
				if good_mask != 0 {
					contradicted = (good_mask & own_bit) == 0
				} else if max_agree >= int(cfg.thaw_suspicion) {
					contradicted = (best_mask & own_bit) == 0
				}
			}

			if contradicted {
				// Count crystallized neighbors that actively rule out own_bit (via good_mask/best_mask).
				// Accumulate suspicion like qst Cryostasis; thaw into superposition when threshold met.
				if s.suspicion[idx] < 15 {
					s.suspicion[idx] += 1
				}
				if s.suspicion[idx] >= cfg.thaw_suspicion || (good_mask == 0 && max_agree >= 5) {
					s.phase[idx] = .SUPERPOSED
					s.supp[idx] = a.all_states_mask
					s.state[idx] = 0
					s.suspicion[idx] = 0
					s.grover_arm[idx] = 0
					wave_prepare_mask(&s.wave[idx], a.all_states_mask)
					mark_neighborhood_dirty(&next_dirty, idx, a.toroidal)
					changed += 1
					if metrics != nil {
						metrics.thaw_events += 1
					}
				} else {
					// Still building suspicion: keep cell dirty for next beat.
					next_dirty[idx] = 1
					changed += 1
				}
			} else if s.suspicion[idx] > 0 {
				s.suspicion[idx] -= 1
				if s.suspicion[idx] > 0 {
					next_dirty[idx] = 1
				}
				changed += 1
			}
			continue
		}

		// SUPERPOSED cell update.
		cur_supp := prev_supp[idx]
		target_mask := good_mask & cur_supp
		if target_mask == 0 {
			// Either good_mask narrowed outside cur_supp (e.g., after a wrong neighbor thawed)
			// or good_mask == 0 (neighbor contradiction): fall back to good_mask or best_mask.
			if good_mask != 0 {
				target_mask = good_mask
			} else if best_mask != 0 {
				target_mask = best_mask
			} else {
				target_mask = cur_supp
			}
		}

		k := bits.count_ones(target_mask)
		if k == 0 {
			s.phase[idx] = .REFUSED_ZERO_NORM
			if metrics != nil {
				metrics.refusals += 1
			}
			refused = true
			continue
		}

		if k == 1 {
			sym := u8(bits.count_trailing_zeros(target_mask))
			if s.supp[idx] != target_mask {
				s.supp[idx] = target_mask
				s.grover_arm[idx] = 0
				wave_prepare_uniform(&s.wave[idx])
				mark_neighborhood_dirty(&next_dirty, idx, a.toroidal)
			} else if s.grover_arm[idx] == 0 {
				wave_prepare_uniform(&s.wave[idx])
			}
			lane, dom, ok := wave_grover_amplify_target(&s.wave[idx], sym, cfg.use_wht, metrics, chain)
			if !ok {
				s.phase[idx] = .REFUSED_OVERFLOW
				refused = true
				continue
			}
			s.grover_arm[idx] += 1
			if dom && lane == sym {
				s.phase[idx] = .CRYSTAL
				s.state[idx] = sym
				s.supp[idx] = target_mask
				s.suspicion[idx] = 0
				s.grover_arm[idx] = 0
				wave_prepare_eigen(&s.wave[idx], sym)
				mark_neighborhood_dirty(&next_dirty, idx, a.toroidal)
				if metrics != nil {
					metrics.collapse_count += 1
				}
			} else {
				next_dirty[idx] = 1
			}
			changed += 1
		} else {
			// Genuine multi-state superposition (k >= 2): project onto target_mask and apply
			// a unitary quarter-turn phase kick via live qst.phase_kick_zi (no premature collapse!).
			if target_mask != cur_supp {
				s.supp[idx] = target_mask
				s.grover_arm[idx] = 0
				re, im := wave_to_lanes(&s.wave[idx])
				any_alive := false
				for l in 0 ..< uint(LANES) {
					if (target_mask >> l) & 1 == 0 {
						re[l] = 0
						im[l] = 0
					} else if re[l] != 0 || im[l] != 0 {
						any_alive = true
					}
				}
				if !any_alive {
					re = 0
					im = 0
					for l in 0 ..< uint(LANES) {
						if (target_mask >> l) & 1 != 0 {
							re[l] = 1
						}
					}
				}
				qst.phase_kick_zi(&re, &im, target_mask, 1)
				qst.gcd2_shrink_zi(&re, &im)
				if metrics != nil {
					metrics.phase_kicks += 1
				}
				if !lanes_to_wave(&re, &im, &s.wave[idx]) {
					s.phase[idx] = .REFUSED_OVERFLOW
					if metrics != nil {
						metrics.refusals += 1
					}
					refused = true
					continue
				}
				mark_neighborhood_dirty(&next_dirty, idx, a.toroidal)
				changed += 1
			}
		}
	}

	s.dirty = next_dirty
	if metrics != nil {
		metrics.beats += 1
	}
	return changed, refused
}

qk_morph_heal :: proc "contextless" (
	s: ^Q_Morph_Sheet,
	a: ^Q_Morph_Atlas,
	cfg: Q_Morph_Config,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> Q_Morph_End {
	for b in u32(0) ..< cfg.max_beats {
		_ = b
		changed, refused := qk_morph_beat(s, a, cfg, metrics, chain)
		if refused {
			return .REFUSED
		}
		if changed == 0 {
			for idx in 0 ..< CELLS {
				if s.phase[idx] != .CRYSTAL {
					return .OPEN_SUPERPOSED
				}
			}
			return .WHOLE_CRYSTAL
		}
	}
	return .RESTLESS
}

qk_morph_matches :: proc "contextless" (s: ^Q_Morph_Sheet, pic: ^Q_Morph_Picture) -> (exact: bool, matching_cells: int) {
	for idx in 0 ..< CELLS {
		if s.phase[idx] == .CRYSTAL && s.state[idx] == (pic.cells[idx] & (LANES - 1)) {
			matching_cells += 1
		}
	}
	return matching_cells == CELLS, matching_cells
}
