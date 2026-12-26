package paladin

// PALADIN-LATTICE · Matched-Volume Zero-Div Integer Lattice Stabilizers (Z^8, D_4, E_8)
// Unimodular E_8(16) has identical cell volume (16^8) to Z^8(16) -> 0.0% rate overhead,
// exact kissing number 240 (norm^2=512), +3.01 dB L2 packing gain.
// Dual-mode contract: use E8_L2 for isotropic L2 Gaussian / spikes; use Z8_LINF for L_inf box rounding.

decode_z8_pow2 :: proc "contextless" (x: [8]i32, log2_step: u32) -> (out: [8]i32, disp_sq: u64) {
	half := i32(1) << (log2_step - 1)
	mask := (i32(1) << log2_step) - 1
	for i in 0..<8 {
		syn := ((x[i] + half) & mask) - half
		out[i] = x[i] - syn
		d := i64(syn)
		disp_sq += u64(d * d)
	}
	return out, disp_sq
}

decode_d4_pow2 :: proc "contextless" (x: [4]i32, log2_step: u32) -> (out: [4]i32) {
	step := i32(1) << log2_step
	half := step >> 1
	mask := step - 1
	q: [4]i32
	r: [4]i32
	par: i32 = 0
	for i in 0..<4 {
		syn := ((x[i] + half) & mask) - half
		qi := (x[i] - syn) >> log2_step
		q[i] = qi
		r[i] = syn
		par ~= (qi & 1)
	}
	if par != 0 {
		bj := 0
		babs: i32 = -1
		for i in 0..<4 {
			av := r[i] >= 0 ? r[i] : -r[i]
			if av > babs {
				babs = av
				bj = i
			}
		}
		q[bj] += r[bj] >= 0 ? 1 : -1
	}
	for i in 0..<4 {
		out[i] = q[i] << log2_step
	}
	return out
}

decode_d8_pow2 :: proc "contextless" (x: [8]i32, log2_step: u32) -> (out: [8]i32) {
	step := i32(1) << log2_step
	half := step >> 1
	mask := step - 1
	q: [8]i32
	r: [8]i32
	par: i32 = 0
	for i in 0..<8 {
		syn := ((x[i] + half) & mask) - half
		qi := (x[i] - syn) >> log2_step
		q[i] = qi
		r[i] = syn
		par ~= (qi & 1)
	}
	if par != 0 {
		bj := 0
		babs: i32 = -1
		for i in 0..<8 {
			av := r[i] >= 0 ? r[i] : -r[i]
			if av > babs {
				babs = av
				bj = i
			}
		}
		q[bj] += r[bj] >= 0 ? 1 : -1
	}
	for i in 0..<8 {
		out[i] = q[i] << log2_step
	}
	return out
}

// Exact Conway-Sloane O(8) unimodular E_8 decoder at scale S = 2^(log2_half + 1).
// For log2_half == 3: H = 8, S = 16 -> exact cell volume 16^8 == Z^8(16)!
decode_e8_scaled :: proc "contextless" (x: [8]i32, log2_half: u32) -> (out: [8]i32, disp_sq: u64) {
	H := i32(1) << log2_half
	y0 := decode_d8_pow2(x, log2_half + 1)
	x_sh: [8]i32
	for i in 0..<8 {
		x_sh[i] = x[i] - H
	}
	y1_sh := decode_d8_pow2(x_sh, log2_half + 1)
	y1: [8]i32
	d0: u64 = 0
	d1: u64 = 0
	for i in 0..<8 {
		y1[i] = y1_sh[i] + H
		e0 := i64(x[i] - y0[i])
		e1 := i64(x[i] - y1[i])
		d0 += u64(e0 * e0)
		d1 += u64(e1 * e1)
	}
	if d0 <= d1 {
		return y0, d0
	}
	return y1, d1
}

LATTICE_MAX_LOG2_HALF :: 24
LATTICE_MAX_COORD :: i32(1) << 29

// Snaps x to the lattice when the nearest point is certain, and otherwise returns x unchanged as rejected.
// Certain means strictly inside the packing radius: per coordinate below half a step for Z^8, and
// squared distance below step^2 / 2 for E_8 and for each D_4 block (128 at step 16). At or past it another
// lattice point can be just as close. error_witness_u64 always holds the squared distance to the nearest point.
// A certain snap is still wrong if the noise itself was larger than the radius. No decoder can see that.
lattice_stabilize_8d :: proc "contextless" (
	x: [8]i32,
	mode: Lattice_Mode,
	log2_half: u32,
) -> (snapped: [8]i32, rcpt: Paladin_Receipt_64) {
	rcpt = receipt_init(.LATTICE, .CERTIFIED_CLEAN, 3)
	rcpt.lattice_mode = mode
	rcpt.probe_cost = 8
	in_range := log2_half <= LATTICE_MAX_LOG2_HALF
	for v in x {
		in_range &&= v >= -LATTICE_MAX_COORD && v <= LATTICE_MAX_COORD
	}
	if !in_range {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		return x, rcpt
	}
	radius_sq := u64(1) << (2 * log2_half + 1)
	certain := true
	disp: u64 = 0
	switch mode {
	case .Z8_LINF:
		snapped, disp = decode_z8_pow2(x, log2_half + 1)
		for i in 0..<8 {
			certain &&= x[i] - snapped[i] != -(i32(1) << log2_half)
		}
	case .E8_L2:
		snapped, disp = decode_e8_scaled(x, log2_half)
		certain = disp < radius_sq
	case .D4_PAIR:
		lo := decode_d4_pow2([4]i32{x[0], x[1], x[2], x[3]}, log2_half + 1)
		hi := decode_d4_pow2([4]i32{x[4], x[5], x[6], x[7]}, log2_half + 1)
		snapped = [8]i32{lo[0], lo[1], lo[2], lo[3], hi[0], hi[1], hi[2], hi[3]}
		part: [2]u64
		for i in 0..<8 {
			e := i64(x[i] - snapped[i])
			part[i >> 2] += u64(e * e)
		}
		disp = part[0] + part[1]
		certain = part[0] < radius_sq && part[1] < radius_sq
	}
	rcpt.error_witness_u64 = disp
	if !certain {
		rcpt.status = .REJECTED_OUT_OF_RADIUS
		return x, rcpt
	}
	if disp != 0 {
		rcpt.status = .REPAIRED_WITHIN_RADIUS
	}
	return snapped, rcpt
}
