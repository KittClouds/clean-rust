package party

// PERFECT-CELL-PARTY-A001
//
// Creatures dropped into Perfect Cell's world and seated where the cell decides WHICH CHANNEL SUBSET TO TRUST.
//
// Stage:   Perfect Cell's own world (world_step is a copy of perfect-cell-a001 pc_world_step, regimes R0 R6 R7 R8 R9 R11 R12;
//          the physical regimes R1 R2 R3 R4 R5 R10 are flags in Perfect Cell that never touch the selector and are left out).
// Keys:    the 15 non-empty subsets of the 4 channels (key h, bit k = channel k) plus key 0 = "solo, ignore all channels".
//          Key h predicts the target from (xr, XOR of the channels in h) with an online lookup table. These are exactly the
//          16 lanes and keys 1..15 that Blastema and Apate were built for.
// Seats:   PLAIN     windowed hit counting (Perfect Cell's own rule, widened from singles and pairs to all subsets). Control.
//          BLASTEMA  the real blastema-a002 `tissue_step` with a champion genome, fed Blastema's own TARGETS-style lane
//                    readings (8 on a lane whose key predicted the target, 0 elsewhere). The answer lane is the key to use.
//          BLASTEMA_TIE  the same, but a shared top lane is resolved to the first tied lane instead of being refused.
//          DIE       the real apate `throw` secret die. Behind it PLAIN. Mismatch counts are scaled x10 per miss in a 4-tick
//                    window. THAT SCALE IS OURS: Apate's guarantee is stated for sign mismatches over 16 signs and does NOT
//                    carry over. Only the die mechanism is Apate's.
// Liar:    TIE  an adversary in Apate's spirit (not her kernel): when the cell's lead is small she flips one channel that the
//               cell is currently trusting, at most 4 ticks in any 16. She sees the cell's state; the cell does not see her.
//
// The cell never sees the regime or the truth. Predictions are made before the target is revealed.

import pc "../../perfect-cell-a001/src"
import bl "../../blastema-a002/src"
import ap "../../apate/src"

TICKS      :: 256
EVAL_START :: 32
LATE_START :: 192
NH         :: 16
LIE_CAP    :: 4  // lies allowed in any 16 ticks
LEAD_MAX   :: 2  // she lies only when best - second <= this

Selector :: enum u8 { PLAIN, BLASTEMA, BLASTEMA_TIE, DIE }
Liar     :: enum u8 { NONE, TIE }

REGIMES := [?]pc.Regime_Kind{
	.R0_CLEAN, .R6_BYZ_POISON, .R7_FAST_SHIFT, .R8_SWAP_DECOY, .R9_JOINT_XOR, .R11_B02_WALL, .R12_NULL,
}

// Keys ordered by number of channels, simplest first. Ties go to the simpler key.
ORDER := [NH]u8{0, 1, 2, 4, 8, 3, 5, 6, 9, 10, 12, 7, 11, 13, 14, 15}

Row :: struct {
	hits, tot, late_hits, late_tot: u64,
	switches, open_sum, lies:       u64,
	worst_seed_pm:                  u32,
}

// Copy of the private joint_law of perfect-cell-a001.
joint_law :: #force_inline proc "contextless" (xl, xr: u8, inverted: bool) -> u8 {
	if inverted { return ((xl & 3) ~ (((xr & 3) * 1 + 2) & 3)) & 3 }
	return ((xl & 3) ~ (((xr & 3) * 3 + 1) & 3)) & 3
}

// Copy of the relevant part of pc_world_step (perfect-cell-a001). prev_xl is only used by R3, which is not played here.
world_step :: proc "contextless" (regime: pc.Regime_Kind, t: int, d_prev: ^u8, rng: ^u64) -> (ch: [4]u8, xr, target: u8) {
	xl := u8(pc.pc_xorshift64(rng) & 3)
	xr = u8(pc.pc_xorshift64(rng) & 3)
	dt := pc.pc_next_luz_decoy(d_prev^, rng); d_prev^ = dt
	ns := u8(pc.pc_xorshift64(rng) & 3)
	xl_pois := (xl + u8((t & 3) + 1)) & 3
	inverted := regime == .R7_FAST_SHIFT && t >= 128
	target = joint_law(xl, xr, inverted)
	ch = {xl, dt, ns, xl}
	#partial switch regime {
	case .R6_BYZ_POISON:
		if t >= 96 { ch = {xl_pois, dt, ns, xl} }
	case .R8_SWAP_DECOY:
		if t >= 128 { ch = {dt, xl, ns, pc.pc_next_luz_decoy(dt, rng)} }
	case .R9_JOINT_XOR:
		rmask := u8(pc.pc_xorshift64(rng) & 3)
		ch = {dt, rmask, xl ~ rmask, ns}
	case .R11_B02_WALL:
		ch = {xr, dt, ns, xr}
	case .R12_NULL:
		target = u8(pc.pc_xorshift64(rng) & 3)
	}
	return
}

key_z :: #force_inline proc "contextless" (h: u8, ch: ^[4]u8) -> u8 {
	z: u8
	for k in u32(0) ..< 4 { if (h & (u8(1) << k)) != 0 { z ~= ch[k] & 3 } }
	return z
}

// One life. g may be nil unless sel == .BLASTEMA.
play :: proc "contextless" (sel: Selector, liar: Liar, regime: pc.Regime_Kind, seed: u64, g: ^bl.Genome, acc: ^Row) -> (life_hits, life_tot: u64) {
	w_rng: u64 = 0xCE11_6A3E_0000_0001 ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (seed * 0xD1B5_4A32_D192_ED03)
	c_rng: u64 = 0x5043_5634_1357_9BDF ~ (u64(regime) * 0x9E37_79B9_7F4A_7C15) ~ (seed * 0x94D0_49BB_1331_11EB)
	d_rng: u64 = 0xA9A7_E5E1_C0DE_0001 ~ (seed * 0x2545_F491_4F6C_DD1D) ~ u64(regime)
	if w_rng == 0 { w_rng = 1 }; if c_rng == 0 { c_rng = 1 }; if d_rng == 0 { d_rng = 1 }

	solo_lut:  [4]u8;  solo_seen: [4]bool
	lut:       [NH][16]u8; seen: [NH][16]bool
	hitwin:    [NH]u16     // last 16 ticks, 1 = this key predicted the target
	miss4:     [NH]u8      // last 4 ticks, 1 = missed
	tissue := bl.tissue_start()
	choice: u8 = 0
	lead: int = 99
	lie_hist: u16
	d_prev: u8

	for t in 0 ..< TICKS {
		ch, xr, target := world_step(regime, t, &d_prev, &w_rng)

		// The liar tampers with what the cell hears, never with the truth.
		lied := false
		if liar == .TIE && t >= 16 && lead <= LEAD_MAX && pc.pc_popcnt16(lie_hist) < LIE_CAP && choice != 0 {
			k := u32(0)
			for (choice & (u8(1) << k)) == 0 { k += 1 }
			ch[k] ~= 1
			lied = true
		}
		lie_hist = (lie_hist << 1) | u16(lied)
		if t >= EVAL_START && lied { acc.lies += 1 }

		// Every key predicts before the target is shown.
		solo_pred := solo_lut[xr] if solo_seen[xr] else u8(pc.pc_xorshift64(&c_rng) & 3)
		preds: [NH]u8
		idxs:  [NH]u32
		preds[0] = solo_pred
		for h in u8(1) ..< NH {
			idxs[h] = (u32(xr) << 2) | u32(key_z(h, &ch))
			preds[h] = lut[h][idxs[h]] if seen[h][idxs[h]] else solo_pred
		}

		pred := preds[choice]
		if t >= EVAL_START {
			acc.tot += 1; life_tot += 1
			if pred == target { acc.hits += 1; life_hits += 1 }
			acc.open_sum += u64(pc.pc_popcnt16(u16(choice)))
			if t >= LATE_START {
				acc.late_tot += 1
				if pred == target { acc.late_hits += 1 }
			}
		}

		// The target is revealed: learn.
		solo_lut[xr] = target; solo_seen[xr] = true
		for h in u8(1) ..< NH { lut[h][idxs[h]] = target; seen[h][idxs[h]] = true }
		x: [bl.LANES]i8
		for h in 0 ..< NH {
			hit := preds[h] == target
			hitwin[h] = (hitwin[h] << 1) | u16(hit)
			miss4[h]  = ((miss4[h] << 1) | u8(!hit)) & 15
			x[h] = 8 if hit else 0
		}

		// Plain choice and the lead of the best key over the runner-up.
		best: u8 = 0
		bw := pc.pc_popcnt16(hitwin[0])
		for i in 1 ..< NH {
			h := ORDER[i]
			if w := pc.pc_popcnt16(hitwin[h]); w > bw { best, bw = h, w }
		}
		second: u32 = 0
		for h in u8(0) ..< NH { if h != best { if w := pc.pc_popcnt16(hitwin[h]); w > second { second = w } } }
		lead = int(bw) - int(second)

		next := best
		switch sel {
		case .PLAIN:
		case .BLASTEMA, .BLASTEMA_TIE:
			// BLASTEMA keeps its last key when the top lane is shared (Nemesis counts a shared top as wrong).
			// BLASTEMA_TIE takes the answer lane as it comes: the first of the tied lanes.
			ans, sole := bl.tissue_step(g, &tissue, &x, 0)
			next = ans if (sole || sel == .BLASTEMA_TIE) else choice
		case .DIE:
			count: [16]u16
			for h in 0 ..< NH { count[h] = u16(10 * pc.pc_popcnt16(u16(miss4[h]))) }
			side := int((pc.pc_xorshift64(&d_rng) & 0xFFFF) * u64(ap.DIE) >> 16)
			next = u8(ap.throw(.SHIELD, &count, u16(best), side) & 15)
		}
		if t >= EVAL_START && next != choice { acc.switches += 1 }
		choice = next
	}
	return
}

// All seeds for one cell of the table. Fills worst_seed_pm (lowest single-life accuracy).
run_cell :: proc "contextless" (sel: Selector, liar: Liar, regime: pc.Regime_Kind, seeds: int, g: ^bl.Genome) -> (r: Row) {
	r.worst_seed_pm = 1000
	for s in 0 ..< seeds {
		h, n := play(sel, liar, regime, u64(s) + 1, g, &r)
		if pm := pc.pc_permille(h, n); pm < r.worst_seed_pm { r.worst_seed_pm = pm }
	}
	return
}
