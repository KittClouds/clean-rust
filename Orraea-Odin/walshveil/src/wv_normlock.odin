package walshveil

// Block projection of F(x) = g(x) A x from k + 1 calls that all have the input's own norm: one full call, and one per
// block with only that block negated. (F(x) - F(x with block j negated)) / 2 is g(x) A_jj x_j on the rows of block j.
paired_sign :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, x, out, sx, y: []i64) -> (calls: u32, status: Wv_Status) {
	if s := admit(op, p, x); s != .CERTIFIED_EXACT { return 0, s }
	c := op.contract
	if c.caps & {.LINEAR, .SIGN_INVARIANT_GAIN} == {} { return 0, .REFUSED_OPERATOR_CONTRACT }
	if uint(c.out_bits) + 1 > MAX_BITS { return 0, .REFUSED_OVERFLOW }
	epoch := op.epoch(op.ctx)
	copy(sx, x)
	calls = 1
	if s := call_checked(op, epoch, sx, out); s != .CERTIFIED_EXACT { return calls, s }
	for i in 0 ..< p.k {
		lo, hi := int(p.start[i]), int(p.start[i + 1])
		for r in lo ..< hi { sx[r] = -x[r] }
		calls += 1
		if s := call_checked(op, epoch, sx, y); s != .CERTIFIED_EXACT { return calls, s }
		for r in lo ..< hi {
			twice := out[r] - y[r]
			if twice & 1 != 0 { return calls, .REFUSED_OPERATOR_CONTRACT } // no operator of this form does that
			out[r] = twice >> 1
			sx[r] = x[r]
		}
	}
	return calls, .CERTIFIED_EXACT
}

// Checks the promise behind SIGN_INVARIANT_GAIN on every probe the schedule will use. Costs gain readings, not
// calls. Passing is evidence for this input only.
gain_audit :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, s: ^Wv_Label_Schedule, x, sx: []i64) -> Wv_Status {
	if st := admit(op, p, x); st != .CERTIFIED_EXACT { return st }
	if .GAIN_READABLE not_in op.contract.caps { return .UNRESOLVED_AUDIT }
	want := op.gain(op.ctx, x)
	norm := energy(x)
	neg: Block_Set
	for z in u32(1) ..< 1 << s.m {
		negated_step(s, &neg, z)
		modulate(p, neg, x, sx)
		if energy(sx) != norm || op.gain(op.ctx, sx) != want { return .REFUSED_OPERATOR_CONTRACT }
	}
	return .CERTIFIED_CONDITIONAL
}
