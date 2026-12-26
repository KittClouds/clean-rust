package symbiogenesis_p3b

// ============================================================================
// PANTHEON · SYMBIOGENESIS-P3B (Phase III-B: Rewinding Cell State)
// LIVE read-only coupling of:
//   - palindromia/src   (128 B reversible 16x16 Margolus automaton + retrodict)
//   - kintsugi-fano/src (8,192 B PG(2,2) distributed Fano XOR self-healing)
//   - qst-v3/src        (176 B PARITY_EITHER K=16 tracker & 64 B receipts)
//   - credit/src        (crd_clamp)
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import pal "../../palindromia/src"
import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"
import crd "../../credit/src"

P3B_MAGIC :: u32(0x5350_3342) // "SP3B"
P3B_SEEDS :: 16

P3B_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	exp_id:      u8,
	rule_id:     u8,
	param_u8:    u8,
	reserved:    u8,
	trials:      u32,
	exact_ok:    u32,
	caught_pal:  u32,
	caught_q3:   u32,
	caught_both: u32,
	extra_u32:   u32,
	err_sum:     u64,
	origin_root: u64,
	aux_u64:     u64,
}
#assert(size_of(P3B_Receipt_64) == 64 && align_of(P3B_Receipt_64) == 64)

P3B_Avalanche_Row :: struct {
	rule:            pal.Rule_Mode,
	horizon:         u32,
	trials:          u32,
	exact_rewind:    u32,
	journal_ok:      u32,
	flip1_caught:    u32, // caught by !(origin & ~VAULT_4X4 == 0 && popcount == 8)
	flip1_mass_bad:  u32,
	flip1_vault_bad: u32,
	flip1_dist_sum:  u64, // total Hamming bits wrong at tick=0 after 1 bit flip at tick=T!
	origin_root:     u64,
}

P3B_Hybrid_Row :: struct {
	rule:             pal.Rule_Mode,
	horizon:          u32,
	mode_id:          u8, // 0=ERASE_SCATTER, 1=SCRIBBLE_SCATTER, 2=HOLE_SQUARE, 3=FOREIGN_SWAP
	param:            int, // rate_of_16 for scatter, side for hole/foreign
	trials:           u32,
	// Baseline: Fano alone on the 32 B embedded Planes at tick=T
	fano_whole:       u32,
	fano_planes_ok:   u32,
	fano_open_cells:  u32, // trials with residual gone bits > 0 in the 32 B Planes
	fano_wrong_bits:  u64, // wrong (non-gone) bits in healed 32 B Planes at tick=T
	fano_open_bits:   u64, // still-erased (gone) bits in healed 32 B Planes at tick=T
	// Blind rewind after Fano heal (fills gone bits with 0, then reverse_planes)
	blind_origin_ok:  u32,
	blind_err_bits:   u64, // total Hamming bits wrong at tick=0 (shows avalanche amplification!)
	blind_pal_caught: u32, // bad blind rewinds caught by VAULT_4X4 + mass==8!
	// Direct pal_retrodict WITHOUT Fano (uses raw damaged 32 B Planes!)
	pal_only_ok:      u32,
	pal_only_refused: u32,
	// HYBRID: Fano heal -> pass surviving `gone` bitmask to pal_retrodict (ZERO ORACLE!)
	hybrid_ok:        u32,
	hybrid_unique:    u32, // fiber_count == 1
	hybrid_ambig:     u32, // fiber_count > 1 (not refused for > MAX_ERASED)
	hybrid_refused:   u32, // erased > MAX_ERASED or corrupted (0 survivors)
	hybrid_cost_sum:  u64,
	// False-heal / corruption detection comparison on ALL non-exact trials
	non_exact_trials: u32,
	pal_caught_ne:    u32, // rewind violates VAULT_4X4 || mass != 8 (0 extra bytes!)
	q3_caught_ne:     u32, // QST-V3 (176 B) caught mismatch (sig or answer shift)
	pal_false_alm:    u32,
	q3_false_alm:     u32,
	origin_root:      u64,
}

P3B_Stream_Row :: struct {
	arm_id:          u8, // 0=NO_HEAL, 1=FANO_ONLY, 2=FANO_PLUS_Q3, 3=FANO_PAL_HYBRID_Q3
	trials:          u32,
	ticks_tot:       u64,
	origin_ok_ticks: u64,
	shocks_tot:      u64,
	shocks_exact_t0: u64, // exact tick=0 origin recovered immediately after shock!
	false_heals:     u64,
	pal_caught_fh:   u64,
	q3_caught_fh:    u64,
	total_bytes:     u32,
	origin_root:     u64,
}

p3b_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

p3b_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

p3b_pop8 :: #force_inline proc "contextless" (x: u8) -> u32 {
	v := u32(x)
	v -= (v >> 1) & 0x55
	v = (v & 0x33) + ((v >> 2) & 0x33)
	return (v + (v >> 4)) & 0x0F
}

// Check palindromia's physical origin invariant (ZERO extra bytes, ZERO oracle!):
// A valid canonical origin at tick 0 lies strictly inside VAULT_4X4 with mass == 8.
p3b_is_valid_origin :: #force_inline proc "contextless" (p: pal.Planes) -> bool {
	return (p & ~pal.VAULT_4X4 == {}) && (pal.popcount(p) == pal.ORIGIN_MASS)
}

// Deterministically map the 32 bytes of Palindromia Planes into 32 distinct sheet cells
// (spread by stride 32 across the 1,024-cell torus: byte b sits in cell b*32, channel 0!).
// Spreading breaks local collinear clustering while keeping layout strictly fixed (0 metadata).
p3b_pack_planes :: proc "contextless" (pic: ^kf.Picture, p: pal.Planes) {
	for bi in 0..<32 {
		word := p[bi >> 3]
		by := u8((word >> uint((bi & 7) << 3)) & 0xFF)
		pic[bi << 5][0] = by
	}
}

// Extract Planes AND the exact `erased` bitmask strictly from the healed sheet's `gone` flags!
// ZERO oracle access: if a byte's channel-0 `gone` bit is set, all 8 bits of that byte are marked erased.
p3b_unpack_planes :: proc "contextless" (s: ^kf.Sheet) -> (p: pal.Planes, erased: pal.Planes) {
	for bi in 0..<32 {
		c := s[bi << 5]
		wi := bi >> 3
		sh := uint((bi & 7) << 3)
		if (c.gone & 1) != 0 {
			erased[wi] |= u64(0xFF) << sh
		} else {
			p[wi] |= u64(c.v[0]) << sh
		}
	}
	return
}

// Fill the non-Planes background picture deterministically and embed a 16-bit QST-V3 Walsh key
// into channels 1 & 2 across the 16 banks (so embedding the Planes in channel 0 of cells b*32
// never conflicts with the QST-V3 parity witness!).
p3b_fill_and_key :: proc "contextless" (pic: ^kf.Picture, p: pal.Planes, key_id: u16, seed: u64) {
	rng := seed
	for i in 0..<kf.CELLS {
		z := p3b_sm64(&rng)
		pic[i][0] = u8(z & 0xFF)
		pic[i][1] = u8((z >> 8) & 0xFF)
		pic[i][2] = u8((z >> 16) & 0xFF)
	}
	p3b_pack_planes(pic, p)
	// Enforce exact 16-bit Walsh codeword on channel 0^1^2 bank parities by flipping LSB of channel 1
	// (never touching channel 0 of cells b*32 where Palindromia Planes live!).
	code := q3.walsh_code(key_id & 15, 16, 1)[0]
	banks: [16]u8
	for i in 0..<kf.CELLS {
		banks[i & 15] ~= pic[i][0] ~ pic[i][1] ~ pic[i][2]
	}
	for bi in 0..<16 {
		want_odd := ((code >> uint(bi)) & 1) != 0
		cur_odd := (p3b_pop8(banks[bi]) & 1) != 0
		if want_odd != cur_odd {
			pic[bi][1] ~= 1
		}
	}
}

// Live 16-bit witness computed strictly from the sheet's current cells (no oracle).
p3b_sheet_sig16 :: proc "contextless" (s: ^kf.Sheet) -> u64 {
	banks: [16]u8
	for i in 0..<kf.CELLS {
		c := s[i]
		v := (c.v[0] ~ c.v[1] ~ c.v[2]) if (c.gone & 7) == 0 else (c.v[0] ~ 0xFF)
		banks[i & 15] ~= v
	}
	mask: u64 = 0
	for bi in 0..<16 {
		if (p3b_pop8(banks[bi]) & 1) != 0 {
			mask |= u64(1) << uint(bi)
		}
	}
	return mask
}

// Scattered random cell erasure/corruption across the 1,024-cell sheet (rate in 1/16ths).
p3b_hurt_scattered :: proc "contextless" (s: ^kf.Sheet, rate_of_16: int, scribble: bool, rng: ^u64) -> int {
	thr := crd.crd_clamp(i32(rate_of_16), 0, 16)
	hit := 0
	for i in 0..<kf.CELLS {
		if i32(p3b_sm64(rng) & 15) < thr {
			hit += 1
			if scribble {
				z := p3b_sm64(rng)
				c: kf.Cell
				for j in 0..<kf.MEMBERS { c.v[j] = u8(z >> uint(8 * j)) }
				s[i] = c
			} else {
				s[i] = kf.LOST
			}
		}
	}
	return hit
}

// Count wrong (non-erased) bits and erased bits of `got` vs `truth` (out of 256 bits).
p3b_plane_errors :: proc "contextless" (got, erased, truth: pal.Planes) -> (wrong_bits, open_bits: u64) {
	known_mask := ~erased
	diff := (got ~ truth) & known_mask
	return u64(pal.popcount(diff)), u64(pal.popcount(erased))
}
