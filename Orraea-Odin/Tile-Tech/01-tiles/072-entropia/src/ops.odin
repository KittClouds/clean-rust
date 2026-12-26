package entropia

// Public operations. Each runs one organ and returns one sealed receipt; a refusal is a receipt too.

@(private)
emit_rho :: proc "contextless" (ch: ^Chain, organ: Organ, ok: Status, result, aux: u64, r: ^Rho, ops: u32) -> Entropia_Receipt_64 {
	if r.status != .OK_EXACT { return emit(ch, organ, r.status, 0, 0, 0, 0, r.sde, ops) }
	return emit(ch, organ, ok, result, aux, r.pur_u, r.pur_v, r.sde, ops)
}

// result = rho_00, aux = rho_11, both the whole-number part.
op_reduced_rho :: proc "contextless" (ch: ^Chain, st: ^State) -> Entropia_Receipt_64 {
	r := reduced_rho_qubit0(st)
	return emit_rho(ch, .REDUCED_RHO, .OK_EXACT if rho_is_pure(&r) else .OK_DECOHERED, u64(r.u00), u64(r.u11), &r, 1)
}

// result = collisions, aux = |rho_01|^2 numerator. With reverse, all collisions are undone again before the receipt.
op_collision :: proc "contextless" (ch: ^Chain, steps: int, reverse: bool) -> Entropia_Receipt_64 {
	st: State
	e := collision_start(&st)
	start := st
	if e == .OK_EXACT { e = collision_forward(&st, steps) }
	if e == .OK_EXACT && reverse { e = collision_reverse(&st, steps) }
	if e != .OK_EXACT { return emit(ch, .COLLISION_DECAY, e, 0, 0, 0, 0, st.sde, 0) }
	r := reduced_rho_qubit0(&st)
	ok := Status.OK_DECOHERED
	if rho_is_pure(&r) { ok = .OK_EXACT }
	if reverse && steps > 0 && state_equal(&st, &start) { ok = .OK_RECOHERED }
	return emit_rho(ch, .COLLISION_DECAY, ok, u64(steps), u64(r.coh_u), &r, u32(steps << 1 if reverse else steps) + 1)
}

// result = fragments that agree with certainty, aux = fragments at one half.
op_darwinism :: proc "contextless" (ch: ^Chain, mode: Darwin_Mode) -> Entropia_Receipt_64 {
	rep := darwin_run(mode)
	if rep.status != .OK_EXACT { return emit(ch, .DARWINISM, rep.status, 0, 0, 0, 0, rep.rho.sde, 0) }
	ok := Status.OK_RECOHERED if rho_is_pure(&rep.rho) else .OK_DECOHERED
	return emit_rho(ch, .DARWINISM, ok, u64(rep.certain), u64(rep.coin_flip), &rep.rho, FRAGMENTS)
}

// result = mode, aux = r. The unencoded qubit is reported as decohered; it has no protection to break.
op_dfs :: proc "contextless" (ch: ^Chain, mode: Dfs_Mode, r: int) -> Entropia_Receipt_64 {
	rho := dfs_run(mode, r)
	ok := Status.OK_DFS_PROTECTED if rho_is_pure(&rho) else .OK_DFS_BROKEN
	if mode == .UNENCODED { ok = .OK_EXACT if rho_is_pure(&rho) else .OK_DECOHERED }
	return emit_rho(ch, .DFS_PROTECT, ok, u64(mode), u64(r & 7), &rho, 2)
}

// One channel step on a density matrix. result = |rho_01|^2 numerator after it.
op_kraus :: proc "contextless" (ch: ^Chain, rho: ^Rho) -> Entropia_Receipt_64 {
	out := kraus_ch_dephase_rho(rho)
	return emit_rho(ch, .KRAUS_EINSELECT, .OK_EXACT if rho_is_pure(&out) else .OK_DECOHERED, u64(out.coh_u), 0, &out, 2)
}
