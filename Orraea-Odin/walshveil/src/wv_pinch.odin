package walshveil

// One schedule being carried out. It can stop after any probe and go on later: acc, next, energy and the epoch slot
// are its whole memory.
Wv_Stream :: struct {
	part:   ^Wv_Partition,
	sched:  ^Wv_Label_Schedule,
	op:     ^Wv_Operator,
	x:      []i64,
	acc:    []i64, // zero-channel numerators
	sx, y:  []i64, // scratch
	keep:   []i64, // optional: all sign-corrected responses, probe-major
	slot:   Wv_Epoch_Slot,
	neg:    Block_Set,
	next:   u32,
	stop:   u32, // probes in this schedule
	calls:  u32,
	budget: u32, // most operator calls allowed
	energy: u128, // sum of squared responses
	first:  u64, // digest of response 0
	work:   u64,
	status: Wv_Status, // UNSET while running
	bare:   bool, // average the output as it is, without the output block signs
}

domain_holds :: proc "contextless" (d: Wv_Domain, p: ^Wv_Partition, x: []i64) -> bool {
	switch d {
	case .SIGNED:
		return true
	case .BIPOLAR:
		for v in x { if v != 1 && v != -1 { return false } }
		return true
	case .BLOCK_BALANCED:
		for i in 0 ..< p.k {
			sum := i128(0)
			for v in x[p.start[i]:p.start[i + 1]] { sum += i128(v) }
			if sum != 0 { return false }
		}
		return true
	}
	return false
}

// Checks shape, domain, range and purity before any call is paid for.
admit :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, x: []i64) -> Wv_Status {
	c := &op.contract
	if st := partition_check(p, int(c.dim)); st != .CERTIFIED_EXACT { return st }
	if len(x) != int(c.dim) || op.eval == nil || op.epoch == nil { return .REFUSED_OPERATOR_CONTRACT }
	if .STATELESS not_in c.caps && (.RESETTABLE not_in c.caps || op.reset == nil) { return .REFUSED_OPERATOR_CONTRACT }
	if .GAIN_READABLE in c.caps && op.gain == nil { return .REFUSED_OPERATOR_CONTRACT }
	if uint(c.in_bits) > MAX_BITS || uint(c.out_bits) > MAX_BITS || bits_of_all(x) > uint(c.in_bits) { return .REFUSED_OVERFLOW }
	if !domain_holds(c.domain, p, x) { return .REFUSED_OPERATOR_CONTRACT }
	return .CERTIFIED_EXACT
}

slot_digest :: proc "contextless" (s: ^Wv_Epoch_Slot) -> u64 {
	h := absorb(absorb(absorb(2, s.op_epoch), s.input_digest), s.sched_digest)
	return absorb(absorb(absorb(h, s.contract_digest), s.payload_digest), u64(s.probe) | u64(s.arithmetic) << 32)
}

// keep may be nil. budget 0 means as many calls as the schedule needs.
stream_begin :: proc "contextless" (st: ^Wv_Stream, op: ^Wv_Operator, p: ^Wv_Partition, s: ^Wv_Label_Schedule, x, acc, sx, y, keep: []i64, budget: u32) -> Wv_Status {
	st^ = {part = p, sched = s, op = op, x = x, acc = acc, sx = sx, y = y, keep = keep, stop = 1 << s.m, budget = budget}
	st.status = admit(op, p, x)
	if st.status != .CERTIFIED_EXACT { return st.status }
	d := len(x)
	st.status = .UNSET
	switch {
	case s.k != p.k:
		st.status = .REFUSED_OPERATOR_CONTRACT
	case len(acc) != d || len(sx) != d || len(y) != d || (keep != nil && len(keep) != d << s.m):
		st.status = .REFUSED_CAPACITY
	case uint(op.contract.out_bits) + s.m > MAX_BITS:
		st.status = .REFUSED_OVERFLOW
	case budget != 0 && budget < st.stop:
		st.status = .REFUSED_BUDGET
	}
	if st.status != .UNSET { return st.status }
	for &a in acc { a = 0 }
	st.slot = {op_epoch = op.epoch(op.ctx), input_digest = digest_i64(0, x), sched_digest = s.digest, contract_digest = contract_digest(op.contract), arithmetic = ARITH_I64}
	return .UNSET
}

// Asks one question and checks that the operator was the same before and after.
call_checked :: proc "contextless" (op: ^Wv_Operator, epoch: u64, x, y: []i64) -> Wv_Status {
	if .STATELESS not_in op.contract.caps { op.reset(op.ctx) }
	if op.epoch(op.ctx) != epoch { return .REFUSED_EPOCH_MISMATCH }
	if !op.eval(op.ctx, x, y) { return .REFUSED_OPERATOR_CONTRACT }
	if .STATELESS in op.contract.caps && op.epoch(op.ctx) != epoch { return .REFUSED_EPOCH_MISMATCH }
	if bits_of_all(y) > uint(op.contract.out_bits) { return .REFUSED_OVERFLOW }
	return .CERTIFIED_EXACT
}

stream_step :: proc "contextless" (st: ^Wv_Stream) -> Wv_Status {
	if st.status != .UNSET || st.next >= st.stop { return st.status }
	if st.next != 0 { negated_step(st.sched, &st.neg, st.next) }
	d := len(st.x)
	modulate(st.part, st.neg, st.x, st.sx)
	st.calls += 1
	if s := call_checked(st.op, st.slot.op_epoch, st.sx, st.y); s != .CERTIFIED_EXACT {
		st.status = s
		return s
	}
	if st.next == 0 { st.first = digest_i64(0, st.y) }
	st.energy += energy(st.y)
	st.work += u64(d) * 3
	out_neg := st.neg if !st.bare else {}
	if st.keep != nil {
		row := st.keep[int(st.next) * d:][:d]
		modulate(st.part, out_neg, st.y, row)
		for v, j in row { st.acc[j] += v }
	} else {
		accumulate(st.part, out_neg, st.y, st.acc)
	}
	st.next += 1
	return .UNSET
}

// Resumes the block signs after st.next was restored from storage.
stream_rejoin :: proc "contextless" (st: ^Wv_Stream) {
	st.neg = negated_blocks(st.sched, st.next - 1) if st.next != 0 else {}
}

stream_run :: proc "contextless" (st: ^Wv_Stream, probes: u32) -> Wv_Status {
	for _ in 0 ..< probes {
		if st.status != .UNSET || st.next >= st.stop { break }
		stream_step(st)
	}
	return st.status
}

// Asks probe 0 again. Catches an operator that changed without changing its epoch, at the price of one call.
stream_reprobe :: proc "contextless" (st: ^Wv_Stream) -> Wv_Status {
	if st.status != .UNSET || st.next == 0 { return st.status }
	if st.budget != 0 && st.calls >= st.budget {
		st.status = .REFUSED_BUDGET
		return st.status
	}
	modulate(st.part, {}, st.x, st.sx)
	st.calls += 1
	s := call_checked(st.op, st.slot.op_epoch, st.sx, st.y)
	if s == .CERTIFIED_EXACT && digest_i64(0, st.y) != st.first { s = .REFUSED_EPOCH_MISMATCH }
	if s != .CERTIFIED_EXACT { st.status = s }
	return st.status
}

energy :: proc "contextless" (y: []i64) -> (e: u128) {
	// Up to 2,048 squares of 26-bit numbers fit in 63 bits. The detour over i32 lets the multiplication run in lanes.
	if bits_of_all(y) <= 26 && len(y) <= MAX_DIM {
		sum := i64(0)
		for v in y { sum += i64(i32(v)) * i64(i32(v)) }
		return u128(sum)
	}
	for v in y { e += u128(i128(v) * i128(v)) }
	return
}

// Turns numerators over 2^shift into whole numbers when all of them divide, otherwise into the smallest common
// power-of-two denominator. No remainder bit is ever dropped.
normalize :: proc "contextless" (t: []i64, shift: uint) -> (left: uint) {
	low := i64(0)
	for v in t { low |= v }
	drop := uint(0)
	for drop < shift && low >> drop & 1 == 0 { drop += 1 }
	for &v in t { v >>= drop }
	return shift - drop
}

// Closes a finished schedule: normalizes acc in place and says what the result means.
stream_finish :: proc "contextless" (st: ^Wv_Stream, accept_dyadic: bool, thread: ^Wv_Thread) -> (r: Wv_Receipt_64) {
	r = {sched_digest = st.slot.sched_digest, op_epoch = st.slot.op_epoch, work = st.work, calls = st.calls, faculty = .PINCH, route = .STREAM_PINCH, log_probes = u8(st.sched.m)}
	r.blocks, r.dim = u16(st.part.k), u16(len(st.x))
	r.status = st.status
	if st.status == .UNSET {
		r.status = .UNRESOLVED_AUDIT if st.next < st.stop else finish_status(st, accept_dyadic, &r)
		if st.next >= st.stop { st.status = r.status }
	}
	r.payload_digest = digest_i64(0, st.acc)
	receipt_seal(thread, &r)
	return
}

@(private)
finish_status :: proc "contextless" (st: ^Wv_Stream, accept_dyadic: bool, r: ^Wv_Receipt_64) -> Wv_Status {
	caps := st.op.contract.caps if !st.bare else {} // without output signs it is no block projection
	r.flags = FLAG_COMPLETE
	left := normalize(st.acc, st.sched.m)
	r.shift = u8(left)
	r.flags |= FLAG_INTEGER if left == 0 else FLAG_DYADIC
	if caps & {.LINEAR, .SIGN_INVARIANT_GAIN} == {} {
		// The number is the exact zero character of the response. For a general operator that is no block projection.
		return .PARTIAL_SHIELD if left == 0 || accept_dyadic else .REFUSED_UNSUPPORTED
	}
	if left != 0 { return .REFUSED_OPERATOR_CONTRACT } // an operator of the promised form always divides evenly
	r.flags |= FLAG_ASSUMES_LINEAR if .LINEAR in caps else FLAG_ASSUMES_GAIN
	if !st.sched.injective {
		if st.sched.family != .COLORS { return .UNRESOLVED_ALIAS }
		r.flags |= FLAG_ASSUMES_GRAPH
		return .CERTIFIED_CONDITIONAL
	}
	return .CERTIFIED_EXACT
}

// ---- the plain alternatives ----

// a is row-major, dim x dim. Needs the matrix itself.
direct_mask :: proc "contextless" (a: []i32, p: ^Wv_Partition, x, out: []i64) {
	d := len(x)
	for i in 0 ..< p.k {
		lo, hi := int(p.start[i]), int(p.start[i + 1])
		for r in lo ..< hi {
			sum := i64(0)
			row := a[r * d + lo:][:hi - lo]
			for v, j in x[lo:hi] { sum += i64(row[j]) * v }
			out[r] = sum
		}
	}
}

// One call per block with every other block set to zero. Exact for linear operators that accept such inputs.
direct_isolate :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, x, out, sx, y: []i64) -> (calls: u32, status: Wv_Status) {
	if s := admit(op, p, x); s != .CERTIFIED_EXACT { return 0, s }
	c := op.contract
	if .ZEROED_BLOCKS_OK not_in c.caps || .LINEAR not_in c.caps || c.domain == .BIPOLAR { return 0, .REFUSED_OPERATOR_CONTRACT }
	return isolate_loop(op, p, x, out, sx, y, false)
}

// The same calls for F(x) = g(x) A x, each block rescaled by (full gain) / (isolated gain).
gain_corrected_isolate :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, x, out, sx, y: []i64) -> (calls: u32, status: Wv_Status) {
	if s := admit(op, p, x); s != .CERTIFIED_EXACT { return 0, s }
	if op.contract.caps & {.ZEROED_BLOCKS_OK, .GAIN_READABLE, .SIGN_INVARIANT_GAIN} != {.ZEROED_BLOCKS_OK, .GAIN_READABLE, .SIGN_INVARIANT_GAIN} || op.contract.domain == .BIPOLAR {
		return 0, .REFUSED_OPERATOR_CONTRACT
	}
	return isolate_loop(op, p, x, out, sx, y, true)
}

@(private)
isolate_loop :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, x, out, sx, y: []i64, correct: bool) -> (calls: u32, status: Wv_Status) {
	epoch := op.epoch(op.ctx)
	full := op.gain(op.ctx, x) if correct else 1
	for &v in sx { v = 0 }
	for i in 0 ..< p.k {
		lo, hi := int(p.start[i]), int(p.start[i + 1])
		copy(sx[lo:hi], x[lo:hi])
		calls += 1
		if s := call_checked(op, epoch, sx, y); s != .CERTIFIED_EXACT { return calls, s }
		if correct {
			own := op.gain(op.ctx, sx)
			for r in lo ..< hi {
				v, ok := scale_exact(y[r], full, own)
				if !ok { return calls, .REFUSED_UNSUPPORTED }
				out[r] = v
			}
		} else {
			copy(out[lo:hi], y[lo:hi])
		}
		for &v in sx[lo:hi] { v = 0 }
	}
	return calls, .CERTIFIED_EXACT
}

// v * up / down when that is a whole number that fits; schoolbook long division, so no divide instruction.
scale_exact :: proc "contextless" (v, up, down: i64) -> (q: i64, ok: bool) {
	if down <= 0 || up < 0 { return 0, false }
	n := i128(v) * i128(up)
	mag := u128(abs(n))
	rest, quotient := u128(0), u128(0)
	for b := 127; b >= 0; b -= 1 {
		rest = rest << 1 | (mag >> uint(b)) & 1
		quotient <<= 1
		if rest >= u128(down) {
			rest -= u128(down)
			quotient |= 1
		}
	}
	if rest != 0 || quotient >> MAX_BITS != 0 { return 0, false }
	return -i64(quotient) if n < 0 else i64(quotient), true
}
