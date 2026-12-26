package quantsugi

import qst "../../qst/src"

// Canonical 32x32 x 16-lane Quantum-State Kintsugi (Q-KINTSUGI) constants.
// Classical deterministic exact integer arithmetic over Z[i] (Gaussian integers)
// and GF(16) (x^4 + x + 1). Zero floats, zero division or modulo in core src/.

SIDE       :: 32
SIDE_SHIFT :: 5
SIDE_MASK  :: 31
CELLS      :: SIDE * SIDE // 1024
LANES      :: qst.N       // 16
WORDS      :: CELLS >> 6  // 16 u64 words = 1024 bits

SAFE_AMP_CEIL   :: qst.SAFE_AMP_CEIL   // 1 << 24 (fits losslessly in i32)
GROVER_AMP_CEIL :: qst.GROVER_AMP_CEIL // 1 << 19

// Exact 2-cache-line (128 B) stored Z[i] wavefunction per cell.
// Widened losslessly to qst.Lanes ([16]i64) in registers for live qst SIMD kernels.
Q_Wave_128 :: struct #align (64) {
	re: [LANES]i32,
	im: [LANES]i32,
}

#assert(size_of(Q_Wave_128) == 128 && align_of(Q_Wave_128) == 64)

Q_Cell_Phase :: enum u8 {
	SUPERPOSED,
	CRYSTAL,
	REFUSED_OVERFLOW,
	REFUSED_ZERO_NORM,
}

Q_Morph_End :: enum u8 {
	WHOLE_CRYSTAL,
	OPEN_SUPERPOSED,
	RESTLESS,
	REFUSED,
}

Q_Fano_End :: enum u8 {
	WHOLE,
	OPEN_SUPERPOSED,
	REFUSED_OVERFLOW,
}

Q_Metrics :: struct {
	beats:          u32,
	wht_ops:        u64,
	grover_ops:     u64,
	cryo_skips:     u64,
	phase_kicks:    u64,
	thaw_events:    u32,
	collapse_count: u32,
	refusals:       u32,
}

@(rodata)
DX := [8]int{0, 1, 1, 1, 0, -1, -1, -1}

@(rodata)
DY := [8]int{-1, -1, 0, 1, 1, 1, 0, -1}

cell_index :: #force_inline proc "contextless" (x, y: int) -> int {
	return ((y & SIDE_MASK) << SIDE_SHIFT) | (x & SIDE_MASK)
}

cell_xy :: #force_inline proc "contextless" (idx: int) -> (x, y: int) {
	return idx & SIDE_MASK, (idx >> SIDE_SHIFT) & SIDE_MASK
}

wave_to_lanes :: #force_inline proc "contextless" (w: ^Q_Wave_128) -> (re, im: qst.Lanes) {
	for i in 0 ..< LANES {
		re[i] = i64(w.re[i])
		im[i] = i64(w.im[i])
	}
	return
}

// Fail-closed narrow back to 128 B storage. Refuses if any lane exceeds SAFE_AMP_CEIL.
lanes_to_wave :: #force_inline proc "contextless" (re, im: ^qst.Lanes, w: ^Q_Wave_128) -> bool {
	if qst.max_abs_amp_zi(re, im) > SAFE_AMP_CEIL {
		return false
	}
	for i in 0 ..< LANES {
		w.re[i] = i32(re[i])
		w.im[i] = i32(im[i])
	}
	return true
}

wave_prepare_mask :: #force_inline proc "contextless" (w: ^Q_Wave_128, mask: u16) {
	w^ = {}
	for i in 0 ..< uint(LANES) {
		if (mask >> i) & 1 != 0 {
			w.re[i] = 1
		}
	}
}

wave_prepare_uniform :: #force_inline proc "contextless" (w: ^Q_Wave_128) {
	for i in 0 ..< LANES {
		w.re[i] = 1
		w.im[i] = 0
	}
}

wave_prepare_eigen :: #force_inline proc "contextless" (w: ^Q_Wave_128, sym: u8) {
	w^ = {}
	w.re[sym & (LANES - 1)] = 1
}

wave_support_mask :: #force_inline proc "contextless" (w: ^Q_Wave_128) -> (mask: u16) {
	for i in 0 ..< uint(LANES) {
		if w.re[i] != 0 || w.im[i] != 0 {
			mask |= u16(1) << i
		}
	}
	return
}

// Live qst Born-margin dominance check: peak / total >= 3/4 (exact integer multiply).
wave_dominant :: #force_inline proc "contextless" (re, im: ^qst.Lanes) -> (total, peak: i64, best: u8, dominant: bool) {
	total, peak, best = qst.norm_and_peak_zi(re, im)
	dominant = total > 0 && (peak << 2) >= total * 3
	return
}

// Amplifies a single target lane via live qst Grover diffusion from uniform Z[i].
// Uses 2 Grover iterations (peak = 3721 / 4096 = 90.8% >= 75%) and seals onto chain if non-nil.
wave_grover_amplify_target :: proc "contextless" (
	w: ^Q_Wave_128,
	target_sym: u8,
	use_wht: bool,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain,
) -> (best: u8, dominant: bool, ok: bool) {
	re, im := wave_to_lanes(w)
	top := qst.max_abs_amp_zi(&re, &im)
	if top == 0 || top > GROVER_AMP_CEIL {
		if metrics != nil {
			metrics.refusals += 1
		}
		return 0, false, false
	}
	mask := u16(1) << (target_sym & (LANES - 1))
	qst.phase_kick_zi(&re, &im, mask, 2)
	if use_wht {
		qst.grover_diffuse_zi(&re, &im)
		if metrics != nil {
			metrics.wht_ops += 2
			metrics.grover_ops += 1
			metrics.phase_kicks += 1
		}
	} else {
		qst.grover_diffuse_mean_zi(&re, &im)
		if metrics != nil {
			metrics.grover_ops += 1
			metrics.phase_kicks += 1
		}
	}
	if !lanes_to_wave(&re, &im, w) {
		if metrics != nil {
			metrics.refusals += 1
		}
		return 0, false, false
	}
	total, peak, lane, dom := wave_dominant(&re, &im)
	if chain != nil {
		r := qst.Qst_Receipt_64{
			mode           = .GROVER_CRYO,
			status         = .FROZEN_CRYSTAL if dom else .COHERENT_ACTIVE,
			result_u64     = u64(lane),
			aux_u64        = u64(mask),
			peak_mag_u64   = u64(peak),
			norm_sq_u64    = u64(total),
			emitted_sym_u8 = lane,
			wht_ops_u32    = 2 if use_wht else 0,
		}
		qst.seal(&r, chain)
	}
	return lane, dom, true
}
