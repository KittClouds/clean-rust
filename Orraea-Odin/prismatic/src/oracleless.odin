package prismatic

// O08 ORACLELESS. An affine instrument reads parity(a & x) xor b. Its n+1 unknown bits (a, b) are themselves a
// hidden state, and a reading of a known input x is the parity probe x | 1<<n on it. So calibration is ordinary
// observation, and fault tolerance, partial answers, windows and contradiction certificates all carry over.

Calibration :: struct {
	mask:    u64, // a
	known:   u64, // which bits of a are settled
	offset:  u8,
	outcome: Outcome, // RESOLVED: all of a and b; AMBIGUOUS: some; INCONSISTENT: not affine within k faults
	pad:     [6]u8,
}

cal_init :: proc "contextless" (o: ^Observer, n: int) -> Outcome { return observer_init(o, n + 1) if n <= 63 else .CAPACITY_EXCEEDED }

cal_feed :: proc "contextless" (o: ^Observer, x: u64, reading: u8, epoch: u32, domain: u8) -> Admit {
	a, _ := observe(o, {mask = x | bit(int(o.n) - 1), parity = reading, epoch = epoch, domain = domain})
	return a
}

cal_solve :: proc "contextless" (o: ^Observer, k: int, s: ^Fault_Scratch, budget: int) -> (c: Calibration) {
	n := int(o.n) - 1
	for i in 0..=n {
		v: Verdict
		if k == 0 { d := target_query(o, bit(i)); v = {outcome = d.outcome, value = d.value} } else { v = decide_with_faults(o, bit(i), k, s, budget) }
		if v.outcome == .AMBIGUOUS { c.outcome = .AMBIGUOUS; continue }
		if v.outcome != .RESOLVED { return {outcome = v.outcome} }
		c.known |= bit(i)
		if i < n { c.mask |= u64(v.value) << uint(i) } else { c.offset = v.value }
	}
	return
}

// Another description with the same readings: every hidden state moved by g and the offset corrected.
gauge_shift :: proc "contextless" (a: u64, b: u8, g: u64) -> u8 { return b ~ u8(par(a & g)) }

// Inputs known only relative to each other (x = hidden + d). a comes out; the offset is that of the hidden origin
// and stays open until one input is known absolutely.
cal_anchor :: proc "contextless" (c: Calibration, anchored: bool, origin: u64) -> (b: u8, outcome: Outcome) {
	if c.outcome != .RESOLVED { return 0, c.outcome }
	if !anchored { return 0, .AMBIGUOUS if c.mask != 0 else .RESOLVED }
	return gauge_shift(c.mask, c.offset, origin), .RESOLVED
}
