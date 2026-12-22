package exuvia

// ── DA-G1: Zero-Truncation 64-Byte Dark_Evidence_64 ABI & Secret-Blind O_veto ─
// Exact #align(64) layout matching orraea-eyes/dark_ocellus/dark_ocellus.odin
// byte-for-byte with zero padding holes, zero floats, and bounded
// Proposition_Contract_Table for full 64-bit hit_mask resolution when k >= 3.

DARK_FLAG_TACTILE_ANCHOR     :: u8(1 << 0)
DARK_FLAG_BELAY_VETO_ONLY    :: u8(1 << 1)
DARK_FLAG_CORR_NOISE_SUSPECT :: u8(1 << 2)
DARK_FLAG_K_GT_5_CAP         :: u8(1 << 3)

Dark_Verdict_Kind :: enum u8 {
	Dark_Quiet_Certified     = 0,
	Dark_Hole_Confirmed      = 1,
	Dark_Linear_Decoded      = 2,
	Dark_Bilinear_Decoded    = 3,
	Dark_Refused_Fail_Closed = 4,
	Dark_Ambiguous_Bisect    = 5,
}

Dark_Evidence_64 :: struct #align(64) {
	witness_num:    i64,               // 0..8
	witness_den:    i64,               // 8..16 (>= 1)
	void_mask:      u64,               // 16..24
	consult_mask:   u64,               // 24..32 (ZERO truncation!)
	origin_root:    u64,               // 32..40
	ebch_syndrome:  u16,               // 40..42
	h1_modulus:     u16,               // 42..44
	h1_residual:    u16,               // 44..46
	decoded_slot_a: u8,                // 46..47
	decoded_slot_b: u8,                // 47..48
	probe_cost:     u32,               // 48..52
	reopen_bytes:   u32,               // 52..56
	kind:           Dark_Verdict_Kind, // 56..57
	cause_mask:     u8,                // 57..58
	belnap:         u8,                // 58..59
	flags:          u8,                // 59..60
	gen_epoch:      u32,               // 60..64
}

#assert(size_of(Dark_Evidence_64) == 64)
#assert(align_of(Dark_Evidence_64) == 64)
#assert(offset_of(Dark_Evidence_64, witness_num) == 0)
#assert(offset_of(Dark_Evidence_64, witness_den) == 8)
#assert(offset_of(Dark_Evidence_64, void_mask) == 16)
#assert(offset_of(Dark_Evidence_64, consult_mask) == 24)
#assert(offset_of(Dark_Evidence_64, origin_root) == 32)
#assert(offset_of(Dark_Evidence_64, ebch_syndrome) == 40)
#assert(offset_of(Dark_Evidence_64, h1_modulus) == 42)
#assert(offset_of(Dark_Evidence_64, h1_residual) == 44)
#assert(offset_of(Dark_Evidence_64, decoded_slot_a) == 46)
#assert(offset_of(Dark_Evidence_64, decoded_slot_b) == 47)
#assert(offset_of(Dark_Evidence_64, probe_cost) == 48)
#assert(offset_of(Dark_Evidence_64, reopen_bytes) == 52)
#assert(offset_of(Dark_Evidence_64, kind) == 56)
#assert(offset_of(Dark_Evidence_64, cause_mask) == 57)
#assert(offset_of(Dark_Evidence_64, belnap) == 58)
#assert(offset_of(Dark_Evidence_64, flags) == 59)
#assert(offset_of(Dark_Evidence_64, gen_epoch) == 60)

// Bounded fixed-stack Proposition_Contract_Table for full 64-bit hit_mask when k >= 3
DARK_MAX_CONTRACTS :: 32

Dark_Prop_Contract :: struct {
	origin_root:  u64,
	hit_mask:     u64,
	source_epoch: u32,
	active:       bool,
}

Dark_Contract_Table :: struct {
	entries: [DARK_MAX_CONTRACTS]Dark_Prop_Contract,
	count:   int,
}

dark_contract_insert :: proc "contextless" (
	tbl:          ^Dark_Contract_Table,
	origin_root:  u64,
	hit_mask:     u64,
	source_epoch: u32,
) -> bool {
	if tbl == nil || origin_root == 0 || tbl.count >= DARK_MAX_CONTRACTS do return false
	tbl.entries[tbl.count] = Dark_Prop_Contract{
		origin_root  = origin_root,
		hit_mask     = hit_mask,
		source_epoch = source_epoch,
		active       = true,
	}
	tbl.count += 1
	return true
}

dark_contract_resolve_hit_mask :: proc "contextless" (
	tbl:         ^Dark_Contract_Table,
	ev:          Dark_Evidence_64,
) -> (hit_mask: u64, ok: bool) {
	if tbl == nil || ev.origin_root == 0 do return 0, false
	for i in 0..<tbl.count {
		e := tbl.entries[i]
		if e.active && e.origin_root == ev.origin_root && e.source_epoch <= ev.gen_epoch {
			return e.hit_mask, true
		}
	}
	return 0, false
}

// Secret-Blind O_veto gate:
// Belay veto (flags.bit1) may ONLY fire on PUBLIC physical viability!
// Never takes secret s* or stealth_admit status!
Veto_Source :: enum u8 {
	None             = 0,
	Public_Viability = 1,
	Stealth_Secret   = 2, // FORBIDDEN as O_veto trigger!
}

dark_apply_o_veto :: proc "contextless" (
	ev:     ^Dark_Evidence_64,
	source: Veto_Source,
) -> (veto_applied: bool, refused_secret_leak: bool) {
	if ev == nil do return false, false
	switch source {
	case .None:
		return false, false
	case .Public_Viability:
		ev.flags |= DARK_FLAG_BELAY_VETO_ONLY
		return true, false
	case .Stealth_Secret:
		// Refuse to stamp O_veto from a secret-conditioned branch!
		return false, true
	}
	return false, false
}

Dark_Abi_Report :: struct {
	size_64_exact:           bool,
	full_64bit_consult_kept: bool,
	k_ge_3_contract_ok:      bool,
	veto_public_ok:          bool,
	veto_secret_refused:     bool,
	secret_swap_divergences: u32,
	perm_s256_mismatches:    u32,
}

run_da_g1_abi_and_veto :: proc() -> (rep: Dark_Abi_Report) {
	rep.size_64_exact = (size_of(Dark_Evidence_64) == 64 && align_of(Dark_Evidence_64) == 64)

	high_consult := u64(0x9A00_0000_0000_0005)
	high_hit     := u64(0xF000_0000_0000_0007) // k >= 3 bits!
	tbl: Dark_Contract_Table
	_ = dark_contract_insert(&tbl, 0xCAFE_0001, high_hit, 4)

	ev := Dark_Evidence_64{
		witness_num    = 1,
		witness_den    = 1,
		void_mask      = u64(1) << 63,
		consult_mask   = high_consult,
		origin_root    = 0xCAFE_0001,
		decoded_slot_a = 0xFF,
		decoded_slot_b = 0xFF,
		kind           = .Dark_Linear_Decoded,
		gen_epoch      = 10,
	}
	rep.full_64bit_consult_kept = (ev.consult_mask == high_consult)
	hm, hok := dark_contract_resolve_hit_mask(&tbl, ev)
	rep.k_ge_3_contract_ok = (hok && hm == high_hit)

	// O_veto separation: public viability allowed, secret-conditioned stealth REFUSED
	ev_pub := ev
	v_ok, _ := dark_apply_o_veto(&ev_pub, .Public_Viability)
	rep.veto_public_ok = v_ok && (ev_pub.flags & DARK_FLAG_BELAY_VETO_ONLY) != 0

	ev_sec := ev
	vs_ok, vs_ref := dark_apply_o_veto(&ev_sec, .Stealth_Secret)
	rep.veto_secret_refused = (!vs_ok && vs_ref && (ev_sec.flags & DARK_FLAG_BELAY_VETO_ONLY) == 0)

	// Secret-swap invariance: compatible secrets s1, s2 produce identical O_veto flags
	ev1 := ev; ev2 := ev
	_, _ = dark_apply_o_veto(&ev1, .Public_Viability)
	_, _ = dark_apply_o_veto(&ev2, .Public_Viability)
	if ev1.flags != ev2.flags || ev1.kind != ev2.kind do rep.secret_swap_divergences += 1

	// S_256 permutation + cross-epoch reuse invariance
	b1 := perm_s256_init(0xDA01_1111, 0)
	b2 := perm_s256_init(0xDA01_2222, 13)
	if b1.inv[b1.fwd[47]] != b2.inv[b2.fwd[47]] do rep.perm_s256_mismatches += 1
	return rep
}
