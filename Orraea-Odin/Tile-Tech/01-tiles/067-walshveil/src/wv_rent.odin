package walshveil

// ---- choosing the cheapest legal route ----

Wv_Request :: struct {
	contract:        Wv_Operator_Contract,
	blocks:          int,
	colors:          int, // of a certified interference graph; 0 when there is none
	channels:        int, // 1 for the block projection alone
	spectrum_log:    uint, // the full spectrum has 2^spectrum_log channels
	shield:          int, // largest effective support that must cancel; 0 when not needed
	coded_items:     bool, // the job is unpacking coded frames, with no operator at all
	matrix_known:    bool,
	want_audit:      bool, // check the graph independently
	memory_bytes:    u64,
	max_calls:       u64,
	epoch_stable:    bool,
	reprobe:         bool, // streamed routes ask probe 0 again at the end: one more call
}

Wv_Rent_State :: struct {
	accumulate_ps: u64, // per number: modulate, accumulate, energy and range check for one probe
	butterfly_ps:  u64, // per number and transform stage
	select_ps:     u64, // per number, probe and requested channel
	mask_ps:       u64, // per matrix entry
	mask_row_ps:   u64, // per matrix row
	decisions:     u64,
	fallbacks:     u64,
	calls_spent:   u64,
}

// Measured on this machine by the tournament; see OPTIMIZATION-LEDGER.json.
RENT_DEFAULT :: Wv_Rent_State{accumulate_ps = 1600, butterfly_ps = 120, select_ps = 100, mask_ps = 210, mask_row_ps = 3000}

Wv_Choice :: struct {
	route:  Wv_Route,
	why:    Wv_Status, // for REFUSE: the last reason a route was dropped
	calls:  u64,
	cost:   u64, // picoseconds, estimated
	memory: u64, // bytes of working state
	log_probes: uint,
}

// Prices one route. status is CERTIFIED_EXACT when the route is legal here.
route_price :: proc "contextless" (r: ^Wv_Rent_State, q: ^Wv_Request, route: Wv_Route) -> (c: Wv_Choice, status: Wv_Status) {
	caps := q.contract.caps
	d := u64(q.contract.dim)
	k := u64(q.blocks)
	gain_only := .LINEAR not_in caps && .SIGN_INVARIANT_GAIN in caps
	separable := .LINEAR in caps || gain_only
	callable := q.epoch_stable && (.STATELESS in caps || .RESETTABLE in caps)
	c = {route = route, memory = d * 24}
	if route != .HOLO_DEMUX && route != .DIRECT_MASK && !callable { return c, .REFUSED_EPOCH_MISMATCH }
	if q.coded_items != (route == .HOLO_DEMUX) { return c, .REFUSED_UNSUPPORTED }
	block_only := q.channels == 1 && q.shield == 0
	m := next_log(q.blocks)
	switch route {
	case .REFUSE:
		return c, .REFUSED_UNSUPPORTED
	case .DIRECT_MASK:
		if !q.matrix_known || .LINEAR not_in caps || !block_only { return c, .REFUSED_UNSUPPORTED }
		c.cost = d * (max(d >> next_log(q.blocks), 1) * r.mask_ps + r.mask_row_ps)
		c.memory = d * d * 4
	case .DIRECT_ISOLATE:
		if .LINEAR not_in caps || .ZEROED_BLOCKS_OK not_in caps || q.contract.domain == .BIPOLAR || !block_only { return c, .REFUSED_OPERATOR_CONTRACT }
		c.calls = k
	case .GAIN_CORRECTED_ISOLATE:
		if !gain_only || .GAIN_READABLE not_in caps || .ZEROED_BLOCKS_OK not_in caps || q.contract.domain == .BIPOLAR || !block_only { return c, .REFUSED_OPERATOR_CONTRACT }
		c.calls = k
		c.cost = d * r.accumulate_ps * 8 // long division on every row
	case .PAIRED_SIGN:
		if !separable || !block_only { return c, .REFUSED_OPERATOR_CONTRACT }
		c.calls = k + 1
	case .STREAM_PINCH:
		if !separable || !block_only { return c, .REFUSED_OPERATOR_CONTRACT }
		c.log_probes = m
	case .SELECTIVE_SPECTRAL:
		if !separable || q.channels < 2 || q.shield != 0 { return c, .REFUSED_UNSUPPORTED }
		c.log_probes = q.spectrum_log
		c.cost = d * u64(q.channels) << q.spectrum_log * r.select_ps
		c.memory += d * u64(q.channels) * 8
	case .FULL_FWHT:
		if !separable || q.channels < 2 || q.shield != 0 { return c, .REFUSED_UNSUPPORTED }
		c.log_probes = q.spectrum_log
		c.cost = d << q.spectrum_log * u64(q.spectrum_log) * r.butterfly_ps
		c.memory += d << q.spectrum_log * 8
	case .CHROMATIC, .AUDITED_CHROMATIC:
		if !separable || !block_only || q.colors < 1 { return c, .REFUSED_GRAPH_MISMATCH }
		if q.want_audit != (route == .AUDITED_CHROMATIC) { return c, .REFUSED_UNSUPPORTED }
		c.log_probes = next_log(q.colors)
		if route == .AUDITED_CHROMATIC {
			c.calls = u64(m) << c.log_probes
			c.memory += d * u64(m) * 8
		}
	case .CODING_SHIELD:
		if q.shield < 1 { return c, .REFUSED_UNSUPPORTED }
		_, log, ok := shield_family(q.blocks, q.shield)
		if !ok { return c, .REFUSED_CAPACITY }
		c.log_probes = log
	case .HOLO_DEMUX:
		full := d << m * u64(m) * r.butterfly_ps
		some := d << m * u64(q.channels) * r.select_ps
		c.cost = min(full, some)
		c.memory = d << m * 8
		return c, .CERTIFIED_EXACT if c.memory <= q.memory_bytes else .REFUSED_CAPACITY
	}
	#partial switch route {
	case .STREAM_PINCH, .SELECTIVE_SPECTRAL, .FULL_FWHT, .CHROMATIC, .AUDITED_CHROMATIC, .CODING_SHIELD:
		c.calls += u64(1) << c.log_probes + u64(q.reprobe)
		if uint(q.contract.out_bits) + c.log_probes > MAX_BITS { return c, .REFUSED_OVERFLOW }
	}
	c.cost += c.calls * (q.contract.call_cost_ps + d * r.accumulate_ps)
	if c.calls > q.max_calls { return c, .REFUSED_BUDGET }
	if c.memory > q.memory_bytes { return c, .REFUSED_CAPACITY }
	return c, .CERTIFIED_EXACT
}

// The cheapest legal route that is not in tried. A caller whose route fails adds it to tried and asks again; the
// number of routes bounds the retries.
rent_choose :: proc "contextless" (r: ^Wv_Rent_State, q: ^Wv_Request, tried: bit_set[Wv_Route]) -> (best: Wv_Choice) {
	best.why = .REFUSED_UNSUPPORTED
	best.cost = max(u64)
	r.decisions += 1
	r.fallbacks += u64(tried != {})
	if q.blocks < 1 || q.blocks > MAX_BLOCKS || q.contract.dim < 1 || q.contract.dim > MAX_DIM || q.channels < 1 || q.spectrum_log > MAX_LOG || q.contract.call_cost_ps >> 48 != 0 {
		best = {why = .REFUSED_CAPACITY}
		return
	}
	for route in Wv_Route {
		if route in tried || route == .REFUSE { continue }
		c, status := route_price(r, q, route)
		if status == .CERTIFIED_EXACT && c.cost < best.cost {
			best = c
			best.why = .CERTIFIED_EXACT
		} else if best.route == .REFUSE && (status == .REFUSED_BUDGET || status == .REFUSED_CAPACITY || status == .REFUSED_EPOCH_MISMATCH) {
			best.why = status
		}
	}
	if best.route == .REFUSE { best.cost = 0 }
	return
}

// ---- carrying the choice out ----

Wv_Workspace :: struct {
	out, sx, y, shadow: []i64, // dim each
	rows:               []i64, // dim * log2(blocks), for the audit
	audit:              Wv_Audit_State,
	stream:             Wv_Stream,
	full:               Wv_Label_Schedule,
}

// Block projection by the cheapest legal route, falling back while routes fail. matrix may be nil; colored is the
// schedule of a certified colouring or nil. The result is in w.out. A refusal zeroes it.
//
// An audit that finds an undeclared edge drops the coloured route and pays for the injective one. An audit that could
// not test every shared label ends with UNRESOLVED_AUDIT and its coverage: that is the caller's decision.
project_blocks :: proc "contextless" (r: ^Wv_Rent_State, request: ^Wv_Request, op: ^Wv_Operator, p: ^Wv_Partition, matrix_rows: []i32, colored: ^Wv_Label_Schedule, x: []i64, w: ^Wv_Workspace, thread: ^Wv_Thread) -> (rec: Wv_Receipt_64) {
	q := request^
	q.contract = op.contract
	q.blocks = p.k
	q.matrix_known = len(matrix_rows) != 0 && len(matrix_rows) == len(x) * len(x)
	q.colors = 1 << colored.m if colored != nil else 0
	tried: bit_set[Wv_Route]
	spent := u32(0)
	last := Wv_Status.UNSET
	admitted := admit(op, p, x)
	if q.channels != 1 || q.shield != 0 || q.coded_items { admitted = .REFUSED_UNSUPPORTED }
	for admitted == .CERTIFIED_EXACT {
		c := rent_choose(r, &q, tried)
		if c.route == .REFUSE {
			// the reason a route really failed says more than the reason nothing was left
			last = c.why if last == .UNSET || c.why == .REFUSED_BUDGET else last
			break
		}
		tried += {c.route}
		rec = {}
		calls: u32
		status := Wv_Status.CERTIFIED_EXACT
		scratch := thread^
		#partial switch c.route {
		case .DIRECT_MASK:
			direct_mask(matrix_rows, p, x, w.out)
			rec.faculty, rec.flags = .PINCH, FLAG_COMPLETE | FLAG_INTEGER
		case .DIRECT_ISOLATE:
			calls, status = direct_isolate(op, p, x, w.out, w.sx, w.y)
			rec.faculty, rec.flags = .PINCH, FLAG_COMPLETE | FLAG_INTEGER | FLAG_ASSUMES_LINEAR
		case .GAIN_CORRECTED_ISOLATE:
			calls, status = gain_corrected_isolate(op, p, x, w.out, w.sx, w.y)
			rec.faculty, rec.flags = .NORMLOCK, FLAG_COMPLETE | FLAG_INTEGER | FLAG_ASSUMES_GAIN
		case .PAIRED_SIGN:
			calls, status = paired_sign(op, p, x, w.out, w.sx, w.y)
			rec.faculty, rec.flags = .NORMLOCK, FLAG_COMPLETE | FLAG_INTEGER | (FLAG_ASSUMES_LINEAR if .LINEAR in op.contract.caps else FLAG_ASSUMES_GAIN)
		case .STREAM_PINCH, .CHROMATIC, .AUDITED_CHROMATIC:
			s := colored
			if c.route == .STREAM_PINCH {
				labels_make(&w.full, .STANDARD, p.k)
				s = &w.full
			}
			st := &w.stream
			stream_begin(st, op, p, s, x, w.out, w.sx, w.y, nil, 0)
			stream_run(st, max(u32))
			if q.reprobe { stream_reprobe(st) }
			audited := Wv_Status.UNSET
			if c.route == .AUDITED_CHROMATIC && st.status == .UNSET {
				audited = audit_shared_labels(op, p, s, x, w.out, w.shadow, w.sx, w.y, w.rows, st.slot.op_epoch, max(u32), &w.audit)
				calls = w.audit.calls
			}
			rec = stream_finish(st, false, &scratch)
			calls += rec.calls
			status = rec.status
			if status == .CERTIFIED_CONDITIONAL && audited != .UNSET {
				status = audited
				rec.flags |= FLAG_AUDITED
				rec.coverage = audit_coverage(&w.audit)
			}
			if q.reprobe { rec.flags |= FLAG_REPROBED }
			if c.route != .STREAM_PINCH { rec.faculty = .CHROMATIC }
		}
		spent += calls
		r.calls_spent += u64(calls)
		#partial switch status {
		case .CERTIFIED_EXACT, .CERTIFIED_CONDITIONAL, .UNRESOLVED_AUDIT:
			rec.route, rec.status, rec.calls = c.route, status, spent
			rec.blocks, rec.dim, rec.op_epoch = u16(p.k), u16(len(x)), op.epoch(op.ctx)
			rec.payload_digest = digest_i64(0, w.out)
			receipt_seal(thread, &rec)
			return
		case .REFUSED_EPOCH_MISMATCH:
			admitted = status // the operator is moving; another route would mix versions just the same
		}
		last = status
		q.max_calls -= min(q.max_calls, u64(calls))
	}
	for &v in w.out { v = 0 }
	rec = {faculty = .RENT, route = .REFUSE, status = last if last != .UNSET else admitted, calls = spent, blocks = u16(p.k), dim = u16(min(len(x), MAX_DIM))}
	receipt_seal(thread, &rec)
	return
}
