package epr

// Public operations. Each returns one sealed receipt; a refusal is a receipt too and carries no value.

@(private)
seal_value :: proc "contextless" (ch: ^Chain, organ: Organ, status: Status, result, aux: u64, value: Real, shift: i32, ops: u32) -> Epr_Receipt_64 {
	if refused(status) { return emit(ch, organ, status, 0, 0, 0, 0, shift, ops) }
	return emit(ch, organ, status, result, aux, i128(value[0]), i128(value[1]), shift, ops)
}

@(private)
pack_settings :: #force_inline proc "contextless" (s: [4]int) -> u64 {
	return u64(s[0]) | u64(s[1]) << 8 | u64(s[2]) << 16 | u64(s[3]) << 24
}

// value = S, result = a, aux = settings, one byte each
op_werner :: proc "contextless" (ch: ^Chain, a: int) -> Epr_Receipt_64 {
	r := werner_chsh(a)
	return seal_value(ch, .WERNER, r.status, u64(a), pack_settings(r.settings), r.value, r.shift, 5)
}

// value = M, result = best local value, aux = local strategies that match GHZ on all four settings
op_mermin :: proc "contextless" (ch: ^Chain) -> Epr_Receipt_64 {
	r := mermin_run()
	status := r.status
	if status == .OK { status = .OK_NONLOCAL if r.value > i64(r.local_max) else .OK_NO_VIOLATION }
	return seal_value(ch, .MERMIN, status, u64(r.local_max), u64(r.local_all_four), {r.value, 0}, 0, 68)
}

// value = largest S_AB^2 + S_AC^2, result and aux = A's two directions
op_monogamy :: proc "contextless" (ch: ^Chain, st: ^State) -> Epr_Receipt_64 {
	r := monogamy_run(st)
	return seal_value(ch, .MONOGAMY, r.status, u64(r.a[0]), u64(r.a[1]), r.largest, r.shift, 2)
}

// value = S of one pair of qubits, result = settings, aux = the pair
op_chsh :: proc "contextless" (ch: ^Chain, st: ^State, qa, qb: int) -> Epr_Receipt_64 {
	c := correlation(st, qa, qb)
	r := chsh_largest(&c)
	return seal_value(ch, .POLYTOPES, r.status, pack_settings(r.settings), u64(qa & 255) | u64(qb & 255) << 8, r.value, r.shift, 1)
}

// value = largest CHSH count, result = pairs per setting
op_box :: proc "contextless" (ch: ^Chain, box: ^Box) -> Epr_Receipt_64 {
	r := box_judge(box)
	return seal_value(ch, .POLYTOPES, r.status, u64(r.total), 1, {r.largest, 0}, 0, 4)
}

// value = S as given over 1 << shift, result = pairs, aux = singles
op_loss :: proc "contextless" (ch: ^Chain, value: Real, shift: i32, pairs, singles: i64) -> Epr_Receipt_64 {
	if shift < 0 || shift > 40 { return seal_value(ch, .POLYTOPES, .REFUSED_OVERFLOW, 0, 0, {}, 0, 1) }
	return seal_value(ch, .POLYTOPES, loss_verdict(value, 1 << uint(shift), pairs, singles), u64(pairs), u64(singles), value, shift, 1)
}

// A local model with losses. value = 12*S, result and aux = pairs and singles at the worst setting
op_loss_model :: proc "contextless" (ch: ^Chain, model: []Lossy) -> Epr_Receipt_64 {
	r := loss_run(model)
	pairs, singles := loss_worst(&r)
	return seal_value(ch, .POLYTOPES, loss_judge(&r), u64(pairs), u64(singles), {i64(r.s_12), 0}, 0, 4)
}

// value = S of A and D, result = the Bell result, aux = settings
op_swap :: proc "contextless" (ch: ^Chain, result: int) -> Epr_Receipt_64 {
	st, ad: State
	e := swap_prepare(&st)
	if e == .OK { e = swap_measure_basis(&st) }
	if e == .OK { e = swap_given(&st, result, &ad) }
	if e != .OK { return seal_value(ch, .SWAPPING, e, 0, 0, {}, 0, 0) }
	c := correlation(&ad, 0, 1)
	r := chsh_largest(&c)
	return seal_value(ch, .SWAPPING, r.status, u64(result), pack_settings(r.settings), r.value, r.shift, 10)
}
