package catbox

Op :: enum u8 {
	CAT_PARITY, // a: phase in octants
	COIN_PARITY, // a: 1 = dead
	DAMP, // a: cat size
	PHOTON_PEEK, // a: 1 = peek, b: qubit
	HEISENBERG, // a: cat size
	ECC_SENSE, // a: flipped qubit or 7, b: 1 = repair
	FRIEND_SEALED, // a: 1 = leak
	FRIEND_REVERSED, // a: 1 = leak
	CHSH_UNDO_ALL, // a: 1 = leak
	CHSH_ASK_FRIEND, // a: 1 = leak
	LEGGETT_GARG, // a: 3 or 4 terms, b: 1 = peek
	CAT3_FAULT, // a: 0 none, 1..3 bit, 4..6 phase
	BIASED_POLY, // a: code, b: log2 of D, px, pz
	POINCARE, // a: ticks
	OPEN_BATH, // a: ticks
}

Request :: struct {
	op:     Op,
	a, b:   u8,
	px, pz: u16,
}

ORGAN := [Op]Catbox_Organ {
	.CAT_PARITY      = .CAT_VS_COIN,
	.COIN_PARITY     = .CAT_VS_COIN,
	.DAMP            = .FRAGILITY,
	.PHOTON_PEEK     = .FRAGILITY,
	.HEISENBERG      = .HEISENBERG_SENSOR,
	.ECC_SENSE       = .HEISENBERG_SENSOR,
	.FRIEND_SEALED   = .WIGNER_FRIEND,
	.FRIEND_REVERSED = .WIGNER_FRIEND,
	.CHSH_UNDO_ALL   = .WIGNER_FRIEND,
	.CHSH_ASK_FRIEND = .WIGNER_FRIEND,
	.LEGGETT_GARG    = .LEGGETT_GARG,
	.CAT3_FAULT      = .BIASED_CATCODE,
	.BIASED_POLY     = .BIASED_CATCODE,
	.POINCARE        = .POINCARE_REVIVAL,
	.OPEN_BATH       = .POINCARE_REVIVAL,
}

request_word :: proc "contextless" (q: Request) -> u64 {
	return u64(q.op) | u64(q.a) << 8 | u64(q.b) << 16 | u64(q.px) << 32 | u64(q.pz) << 48
}

request_from_word :: proc "contextless" (w: u64) -> (q: Request, ok: bool) {
	if w & 0xFF > u64(max(Op)) || w >> 24 & 0xFF != 0 { return {}, false }
	return {Op(w & 0xFF), u8(w >> 8), u8(w >> 16), u16(w >> 32), u16(w >> 48)}, true
}

// Runs one experiment and seals its receipt. The request alone decides everything but the chain.
run :: proc "contextless" (chain: ^Chain, q: Request) -> (r: Catbox_Receipt_64) {
	o: Outcome
	a, b := u32(q.a), u32(q.b)
	switch q.op {
	case .CAT_PARITY:
		o = cat_parity(a)
	case .COIN_PARITY:
		o = coin_parity(a != 0)
	case .DAMP:
		o = damp(a)
	case .PHOTON_PEEK:
		o = photon_peek(a != 0, b)
	case .HEISENBERG:
		o = heisenberg(a)
	case .ECC_SENSE:
		o = ecc_sense(a, b != 0)
	case .FRIEND_SEALED:
		o = friend_sealed(a != 0)
	case .FRIEND_REVERSED:
		o = friend_reversed(a != 0)
	case .CHSH_UNDO_ALL:
		o = chsh_undo_all(a != 0)
	case .CHSH_ASK_FRIEND:
		o = chsh_ask_friend(a != 0)
	case .LEGGETT_GARG:
		o = leggett_garg(a, b != 0)
	case .CAT3_FAULT:
		o = cat3_fault(a)
	case .BIASED_POLY:
		o = biased_poly(Code(a), b, u32(q.px), u32(q.pz)) if a <= u32(max(Code)) else {status = .REFUSED_OVERFLOW}
	case .POINCARE:
		o = poincare(a)
	case .OPEN_BATH:
		o = open_bath(a)
	}
	r = {result_u64 = o.result, aux_u64 = request_word(q), val_u_i64 = o.value.u, val_v_i64 = o.value.v, den_shift_i32 = o.value.shift, ops_u32 = o.ops, organ = ORGAN[q.op], status = o.status}
	seal(&r, chain)
	return
}
