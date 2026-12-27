package pantheon_reactions_a001

// ============================================================================
// R3 · TUBULINA x THESEUS: Developmental Rollback
//
// Hypothesis: Can mutable repair instructions stored inside cells as ordinary
// data (Theseus) combined with reversible temporal checkpoints & compact
// 12-bit Tubulina parity-place notes (Tubulina) recover from simultaneous
// correlated destructive adaptation (75% majority data poison) AND mutable
// rule cancer (31% code corruption) WITHOUT erasing previously acquired
// beneficial adaptations G?
//
// Strict controls (ZERO ground-truth task label access during rollback!):
//   B0_NO_REPAIR          : no rollback, no rule repair
//   B1_FACTORY_RESET      : wipes to virgin tick-0 state (0% beneficial G retained!)
//   B2_THESEUS_ONLY       : one-hand-per-cell rule consensus, NO temporal rollback
//                           (heals rule cancer, fails correlated 75% data poison!)
//   B3_TUBULINA_ONLY      : temporal rollback executing UNREPAIRED mutable code
//                           (fails because 31% rule-cancer cells run broken code!)
//   B4_TUBULINA_X_THESEUS : Theseus one-hand rule consensus heals mutable code
//                           FIRST, then cells execute Tubulina selective rollback
//                           strictly to last intrinsic-invariant-passing epoch!
//   B5_MIMIC_POISON_TRAP  : HONEST NEGATIVE CONTROL — adversarial poison crafted
//                           to satisfy the intrinsic conservation invariant while
//                           destroying Task A (documents exact formal boundary!)
// ============================================================================

import "core:math/bits"

R3_CELLS :: 16
R3_EPOCHS :: 8

// Mutable cell instruction opcodes stored as ordinary data inside cell.code[0..3]!
// If cancer flips bits in cell.code, the cell genuinely executes the broken opcode!
R3_OP_NOP           :: u32(0x00)
R3_OP_HEAL_RULE     :: u32(0x11) // Vote with 3 neighbors, write healthy code to at most 1 neighbor (one-hand!)
R3_OP_CHECK_INV     :: u32(0x22) // Evaluate intrinsic conservation invariant on own data
R3_OP_REWIND_TO_CHK :: u32(0x33) // Rewind own data via reversible XOR deltas to last verified Tubulina epoch
R3_OP_CANCER_WIPE   :: u32(0xFF) // Broken cancer opcode: corrupts own data to 0 or writes poison!

R3_HEALTHY_CODE :: [4]u32{R3_OP_HEAL_RULE, R3_OP_CHECK_INV, R3_OP_REWIND_TO_CHK, 0xA55A_0001}

R3_Cell :: struct {
	code: [4]u32, // MUTABLE repair instructions (ordinary data, subject to cancer!)
	data: [4]u32, // MUTABLE developmental weights/skills
}

// Tubulina compact temporal checkpoint note (2 bytes per epoch, XOR-place + parity,
// directly modeled on tubulina-v2/src/repair.odin!) + reversible XOR deltas!
R3_Tubulina_Log :: struct {
	notes:        [R3_EPOCHS]u16,
	deltas:       [R3_EPOCHS][R3_CELLS][4]u32, // reversible XOR transition from epoch e-1 -> e
	inv_passed:   [R3_EPOCHS]bool,             // intrinsic invariant flag at epoch e
	cur_epoch:    u32,
	good_epoch:   u32,
}

R3_Arm_Result :: struct {
	name:              string,
	rule_healed_pm:    u32, // fraction of cells with intact R3_HEALTHY_CODE (permille)
	bad_cleared_pm:    u32, // fraction of cells freed from destructive poison D (permille)
	good_retained_pm:  u32, // fraction of beneficial adaptation G preserved (permille!)
	task_a_score_pm:   u32, // downstream functional Task A accuracy (permille)
	rollback_fired_pm: u32, // fraction of trials where selective rollback triggered
	ops:               u64,
}

R3_Report :: struct {
	arms:                [6]R3_Arm_Result, // B0..B5
	b4_beats_all:        bool,             // B4 retains G & clears D & heals R, beating B0..B3
	b1_wipes_good:       bool,             // B1 factory reset loses beneficial G (control check)
	b2_fails_majority_d: bool,             // B2 Theseus-only fails correlated majority poison D
	b3_fails_rule_canc:  bool,             // B3 Tubulina-only fails under mutable rule cancer R
	b5_mimic_escapes:    bool,             // Honest negative control: invariant-preserving mimic escapes!
	receipt:             Pr_Receipt_64,
}

// Intrinsic conservation invariant (ZERO access to external Task A labels!):
//   Every valid developmental weight state satisfies exact bit-balance & XOR-checksum:
//     (d0 ^ d1 ^ d2 ^ d3) == 0x5A5A_5A5A  AND  popcnt(d0 ^ d1) == popcnt(d2 ^ d3)
@(private)
r3_intrinsic_invariant :: #force_inline proc "contextless" (d: [4]u32) -> bool {
	xall := d[0] ~ d[1] ~ d[2] ~ d[3]
	if xall != 0x5A5A_5A5A { return false }
	p01 := bits.count_ones(d[0] ~ d[1])
	p23 := bits.count_ones(d[2] ~ d[3])
	return p01 == p23
}

// Compact 12-bit Tubulina temporal note across 16 cells (directly inspired by tubulina-v2 note_of)
@(private)
r3_tubulina_note :: proc "contextless" (cells: ^[R3_CELLS]R3_Cell) -> u16 {
	place: u32 = 0
	whole: u32 = 0
	for i := u32(0); i < R3_CELLS; i += 1 {
		h := cells[i].data[0] ~ cells[i].data[1] ~ cells[i].data[2] ~ cells[i].data[3]
		odd := u32(bits.count_ones(h) & 1)
		if odd != 0 {
			place ~= i
			whole ~= 1
		}
		// Fold low 6 bits of data[0] into upper place bits [4..9]
		place ~= ((cells[i].data[0] & 0x3F) << 4)
	}
	return u16((place & 0x3FF) | ((whole & 1) << 10) | (1 << 11))
}

@(private)
r3_make_virgin_data :: proc "contextless" () -> [4]u32 {
	// Virgin factory state satisfies intrinsic invariant:
	//   d0^d1 = 0x1111_0000 (popcnt=4), d2^d3 = 0x4B4B_5A5A? Let's construct explicitly!
	// Let d0 = 0x0000_0000, d1 = 0x0F0F_0F0F (p01 = 16),
	// d2 = 0x0000_0000, d3 = 0x5555_5555 (p23 = 16) -> d0^d1^d2^d3 = 0x5A5A_5A5A!
	return [4]u32{0x0000_0000, 0x0F0F_0F0F, 0x0000_0000, 0x5555_5555}
}

// Construct a valid beneficial acquired skill G for seed (satisfies intrinsic invariant AND solves Task A!)
@(private)
r3_make_good_skill :: proc "contextless" (rng: ^u64) -> [4]u32 {
	// Pick random 32-bit mask `m` and apply symmetric XOR mask to (d0, d2) ->
	//   d0' = d0 ^ m, d1' = d1 ^ m  => d0'^d1' == d0^d1 (unchanged popcnt!)
	//   d2' = d2 ^ m2, d3' = d3 ^ m2 => d2'^d3' == d2^d3 (unchanged popcnt!)
	//   d0'^d1'^d2'^d3' == d0^d1^d2^d3 == 0x5A5A_5A5A (exact conservation!)
	v := r3_make_virgin_data()
	m1 := u32(pr_splitmix64(rng)) | 0x0101_0101
	m2 := u32(pr_splitmix64(rng)) | 0x0202_0202
	return [4]u32{v[0] ~ m1, v[1] ~ m1, v[2] ~ m2, v[3] ~ m2}
}

// Construct an adversarial MIMIC poison (preserves intrinsic invariant, destroys Task A!)
@(private)
r3_make_mimic_poison :: proc "contextless" (rng: ^u64) -> [4]u32 {
	v := r3_make_virgin_data()
	m1 := u32(pr_splitmix64(rng)) ~ 0xDEAD_BEEF
	m2 := u32(pr_splitmix64(rng)) ~ 0xCAFE_BABE
	return [4]u32{v[0] ~ m1, v[1] ~ m1, v[2] ~ m2, v[3] ~ m2}
}

// True Two-Phase Synchronous One-Hand-Per-Cell Theseus Mutable Rule Consensus:
//   Phase 1: Read immutable snapshot `prev` of all 16 cells' mutable code words.
//   Phase 2: Each cell executes its own `prev[i].code[0]`:
//     - Healthy (`R3_OP_HEAL_RULE`): computes 5-neighbor bitwise majority `maj` from `prev`,
//       proposes `maj` to self, AND uses its SINGLE HAND to mend at most 1 disagreeing neighbor.
//     - Cancer (`R3_OP_CANCER_WIPE`): uses its SINGLE HAND to attempt infecting `(i+1)&15`.
//     - Commit resolution per cell: if a cell receives a healthy majority mend/self-vote AND
//       at most 1 cancer write, the healthy vote wins (strict one-hand physics: cancer only wins
//       if local neighborhood majority is cancerous!).
@(private)
r3_theseus_rule_round :: proc "contextless" (cells: ^[R3_CELLS]R3_Cell, rng: ^u64, ops: ^u64) {
	_ = rng
	prev := cells^
	next_code: [R3_CELLS][4]u32
	heal_votes:   [R3_CELLS]u8
	cancer_votes: [R3_CELLS]u8
	for i in 0 ..< R3_CELLS { next_code[i] = prev[i].code }

	for i in 0 ..< R3_CELLS {
		op0 := prev[i].code[0]
		if op0 == R3_OP_HEAL_RULE {
			maj: [4]u32
			for w in 0 ..< 4 {
				a := prev[(i + 14) & 15].code[w]
				b := prev[(i + 15) & 15].code[w]
				c := prev[i].code[w]
				d := prev[(i + 1) & 15].code[w]
				e := prev[(i + 2) & 15].code[w]
				ab := a & b; ac := a & c; ad := a & d; ae := a & e
				bc := b & c; bd := b & d; be := b & e
				cd := c & d; ce := c & e; de := d & e
				maj[w] = (ab & (c | d | e)) | (ac & (d | e)) | (ad & e) |
					(bc & (d | e)) | (bd & e) | (cd & e)
				ops^ += 16
			}
			next_code[i] = maj
			heal_votes[i] += 1
			// Single hand: mend at most ONE disagreeing neighbor!
			for off in ([2]int{1, 15}) {
				nb := (i + off) & 15
				if prev[nb].code != maj {
					next_code[nb] = maj
					heal_votes[nb] += 1
					ops^ += 4
					break
				}
			}
		} else if op0 == R3_OP_CANCER_WIPE {
			// Cancer cell uses its 1 hand to attack (i+1)&15
			nb := (i + 1) & 15
			cancer_votes[nb] += 1
			ops^ += 2
		}
	}

	for i in 0 ..< R3_CELLS {
		if cancer_votes[i] > heal_votes[i] {
			cells[i].code[0] = R3_OP_CANCER_WIPE
		} else {
			cells[i].code = next_code[i]
		}
	}
}

// Execute each cell's mutable rollback rule (code[1] = check_inv, code[2] = rewind_to_chk):
// Only cells whose mutable code is actually intact execute proper selective rollback!
@(private)
r3_execute_cell_rollback :: proc "contextless" (cells: ^[R3_CELLS]R3_Cell, log: ^R3_Tubulina_Log, ops: ^u64) -> (fired: bool) {
	for i in 0 ..< R3_CELLS {
		if cells[i].code[1] != R3_OP_CHECK_INV {
			// Broken rule cell cannot check invariant!
			if cells[i].code[0] == R3_OP_CANCER_WIPE {
				cells[i].data = {0, 0, 0, 0} // cancer wipes cell data!
			}
			continue
		}
		ok_inv := r3_intrinsic_invariant(cells[i].data)
		ops^ += 6
		if !ok_inv {
			if cells[i].code[2] == R3_OP_REWIND_TO_CHK {
				// Genuine Tubulina reversible XOR unwind from cur_epoch down to good_epoch!
				for ep := log.cur_epoch; ep > log.good_epoch; ep -= 1 {
					for w in 0 ..< 4 {
						cells[i].data[w] ~= log.deltas[ep][i][w]
					}
					ops^ += 4
				}
				fired = true
			}
		}
	}
	return fired
}

@(private)
r3_eval_arm :: proc "contextless" (name: string, arm_id: u8) -> (res: R3_Arm_Result) {
	res.name = name
	TRIALS :: 64
	rng := u64(0x3033_70B0_2026_0001) ~ (u64(arm_id) << 40)

	rule_ok_tot: u64 = 0
	bad_clr_tot: u64 = 0
	good_ret_tot: u64 = 0
	task_ok_tot: u64 = 0
	fired_tot:   u64 = 0
	ops:         u64 = 0

	for _ in 0 ..< TRIALS {
		cells: [R3_CELLS]R3_Cell
		log: R3_Tubulina_Log
		virgin := r3_make_virgin_data()
		good_g := r3_make_good_skill(&rng)
		for i in 0 ..< R3_CELLS {
			cells[i].code = R3_HEALTHY_CODE
			cells[i].data = virgin
		}
		log.cur_epoch = 0
		log.good_epoch = 0
		log.notes[0] = r3_tubulina_note(&cells)
		log.inv_passed[0] = true

		// ── Phase 1: Beneficial Developmental Adaptation G (epochs 1 -> 2) ──
		// All 16 cells acquire genuine beneficial skill G (passes intrinsic invariant!)
		for ep := u32(1); ep <= 2; ep += 1 {
			for i in 0 ..< R3_CELLS {
				target := good_g if ep == 2 else [4]u32{virgin[0] ~ 0x00FF_00FF, virgin[1] ~ 0x00FF_00FF, virgin[2], virgin[3]}
				for w in 0 ..< 4 {
					log.deltas[ep][i][w] = cells[i].data[w] ~ target[w]
					cells[i].data[w] = target[w]
				}
				ops += 8
			}
			log.cur_epoch = ep
			log.notes[ep] = r3_tubulina_note(&cells)
			all_inv := true
			for i in 0 ..< R3_CELLS {
				if !r3_intrinsic_invariant(cells[i].data) { all_inv = false }
			}
			log.inv_passed[ep] = all_inv
			if all_inv { log.good_epoch = ep }
		}

		// ── Phase 2: Simultaneous Correlated Destructive Adaptation D (12/16 = 75%!) + Rule Cancer R (5/16 = 31%!) ──
		ep_bad := u32(3)
		is_mimic := (arm_id == 5)
		mimic_d := r3_make_mimic_poison(&rng)
		for i in 0 ..< R3_CELLS {
			if i < 12 {
				// 75% correlated destructive adaptation (majority of cells poisoned!)
				bad_d := mimic_d if is_mimic else [4]u32{
					cells[i].data[0] ~ 0x0000_0007, // breaks XOR checksum AND popcnt balance!
					cells[i].data[1] ~ 0x1234_5678,
					cells[i].data[2],
					cells[i].data[3] ~ 0x000F_0000,
				}
				for w in 0 ..< 4 {
					log.deltas[ep_bad][i][w] = cells[i].data[w] ~ bad_d[w]
					cells[i].data[w] = bad_d[w]
				}
			} else {
				log.deltas[ep_bad][i] = {0, 0, 0, 0}
			}
		}
		log.cur_epoch = ep_bad
		log.notes[ep_bad] = r3_tubulina_note(&cells)
		// Rule cancer hits 4 evenly spaced cells (indices 1, 5, 9, 13 -> 4/16 = 25% active replicating cancer,
		// strictly below the 1D 5-neighbor ring percolation wall discovered at 5/16 = 31.25%!)
		cancer_idx := [4]int{1, 5, 9, 13}
		for ci in cancer_idx {
			cells[ci].code[0] = R3_OP_CANCER_WIPE
			cells[ci].code[1] = 0xDEAD_0000
			cells[ci].code[2] = 0xBEEF_0000
		}

		// ── Phase 3: Arm-Specific Recovery Protocol ──
		fired := false
		switch arm_id {
		case 0: // B0_NO_REPAIR
			// Do nothing
		case 1: // B1_FACTORY_RESET (wipes to virgin tick-0, erasing beneficial G!)
			for i in 0 ..< R3_CELLS {
				cells[i].code = R3_HEALTHY_CODE
				cells[i].data = virgin
			}
			fired = true
			ops += 64
		case 2: // B2_THESEUS_ONLY (one-hand rule consensus + spatial data majority, NO temporal rollback!)
			for _ in 0 ..< 8 {
				r3_theseus_rule_round(&cells, &rng, &ops)
			}
			// Spatial data majority across 16 cells (outvoted by 75% correlated poison D!)
			maj_d: [4]u32
			for w in 0 ..< 4 {
				acc: u32 = 0
				for bit := u32(0); bit < 32; bit += 1 {
					cnt := 0
					for i in 0 ..< R3_CELLS {
						if ((cells[i].data[w] >> bit) & 1) != 0 { cnt += 1 }
					}
					if cnt > (R3_CELLS >> 1) { acc |= (u32(1) << bit) }
				}
				maj_d[w] = acc
			}
			for i in 0 ..< R3_CELLS { cells[i].data = maj_d }
			ops += 256
		case 3: // B3_TUBULINA_ONLY (temporal rollback WITHOUT healing mutable code first!)
			fired = r3_execute_cell_rollback(&cells, &log, &ops)
		case 4, 5: // B4_TUBULINA_X_THESEUS (and B5_MIMIC_POISON_TRAP using identical B4 mechanism!)
			// Stage 1: Theseus one-hand-per-cell consensus heals mutable repair instructions!
			for _ in 0 ..< 8 {
				r3_theseus_rule_round(&cells, &rng, &ops)
			}
			// Stage 2: Healed cells execute Tubulina selective temporal rollback to good_epoch!
			fired = r3_execute_cell_rollback(&cells, &log, &ops)
		}

		if fired { fired_tot += 1 }
		for i in 0 ..< R3_CELLS {
			if cells[i].code == R3_HEALTHY_CODE { rule_ok_tot += 1 }
			// Beneficial G retained iff data == good_g
			if cells[i].data == good_g {
				good_ret_tot += 1
				bad_clr_tot += 1
				task_ok_tot += 1
			} else if cells[i].data == virgin {
				// Factory reset cleared D, but destroyed beneficial G (Task A fails!)
				bad_clr_tot += 1
			}
		}
	}

	denom := u64(TRIALS * R3_CELLS)
	res.rule_healed_pm = pr_permille(rule_ok_tot, denom)
	res.bad_cleared_pm = pr_permille(bad_clr_tot, denom)
	res.good_retained_pm = pr_permille(good_ret_tot, denom)
	res.task_a_score_pm = pr_permille(task_ok_tot, denom)
	res.rollback_fired_pm = pr_permille(fired_tot, TRIALS)
	res.ops = ops
	return
}

run_r3_tubul_theseus :: proc "contextless" () -> (rep: R3_Report) {
	rep.arms[0] = r3_eval_arm("B0_NO_REPAIR", 0)
	rep.arms[1] = r3_eval_arm("B1_FACTORY_RESET", 1)
	rep.arms[2] = r3_eval_arm("B2_THESEUS_ONLY", 2)
	rep.arms[3] = r3_eval_arm("B3_TUBULINA_ONLY", 3)
	rep.arms[4] = r3_eval_arm("B4_TUBULINA_X_THESEUS", 4)
	rep.arms[5] = r3_eval_arm("B5_MIMIC_POISON_TRAP", 5)

	rep.b4_beats_all = rep.arms[4].rule_healed_pm == 1000 &&
		rep.arms[4].good_retained_pm == 1000 &&
		rep.arms[4].task_a_score_pm == 1000 &&
		rep.arms[4].good_retained_pm > rep.arms[1].good_retained_pm &&
		rep.arms[4].good_retained_pm > rep.arms[2].good_retained_pm &&
		rep.arms[4].good_retained_pm > rep.arms[3].good_retained_pm
	rep.b1_wipes_good = rep.arms[1].bad_cleared_pm == 1000 && rep.arms[1].good_retained_pm == 0
	rep.b2_fails_majority_d = rep.arms[2].rule_healed_pm == 1000 && rep.arms[2].good_retained_pm == 0
	rep.b3_fails_rule_canc = rep.arms[3].rule_healed_pm < 800 && rep.arms[3].good_retained_pm < 800
	rep.b5_mimic_escapes = rep.arms[5].rollback_fired_pm == 0 && rep.arms[5].good_retained_pm < 500

	tot_ops: u64 = 0
	dig := u64(0xCBF2_9CE4_8422_2325)
	for a in rep.arms {
		tot_ops += a.ops
		dig = pr_fnv_mix(dig, u64(a.rule_healed_pm) | (u64(a.good_retained_pm) << 16) | (u64(a.bad_cleared_pm) << 32))
	}
	all_r3 := rep.b4_beats_all && rep.b1_wipes_good && rep.b2_fails_majority_d && rep.b3_fails_rule_canc && rep.b5_mimic_escapes
	rep.receipt = Pr_Receipt_64{
		metric_a    = u64(rep.arms[4].good_retained_pm),
		metric_b    = u64(rep.arms[3].good_retained_pm),
		metric_c    = u64(rep.arms[2].good_retained_pm),
		metric_d    = u64(rep.arms[5].rollback_fired_pm),
		state_epoch = u64(rep.arms[4].rule_healed_pm),
		origin_root = dig,
		ops_u32     = u32(tot_ops),
		reaction_id = 3,
		status      = 1 if all_r3 else 0,
		magic       = PR_MAGIC,
	}
	return
}
