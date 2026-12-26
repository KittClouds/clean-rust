package pantheon_r3

// ============================================================================
// PANTHEON-R3-a001 · Core Types, Receipt ABI & Zero-Alloc Helpers
// Composes frozen echomantia and prismatic (zero edits, zero world peeks).
// Zero binary-real, zero loop-control keyword, zero division or remainder.
// ============================================================================

R3_Isomer :: enum u8 {
	ECHO_ONLY        = 0, // Constituent 1 alone (raw biased/noisy readings -> fails)
	ISO_A_SEQ_CAL    = 1, // Uncoupled Sequential: Prismatic calibrates all N rows independently -> Echomantia
	ISO_C_SYM_FEEDBK = 2, // Feedback: Echomantia symmetry (A[u][u]=0, A[v][u]=A[u][v]) halves Prismatic probes
	ISO_D_FULL_AUDIT = 3, // Parallel Fusion Winner: ISO_C + Echomantia dual-prime (257,263) post-cal audit
}

R3_Status :: enum u8 {
	UNSET                 = 0,
	OK_CERTIFIED_ISOMETRY = 1, // Calibrated chart passed dual-prime audit AND partial-cube u64 embedding
	OK_CALIBRATED_GRAPH   = 2, // Exact graph recovered (non-partial-cube or audit clean)
	CAUGHT_OVERBUDGET_AEG = 3, // Prismatic AEGIS caught >k faults (INCONSISTENT/AMBIGUOUS)
	CAUGHT_BY_ECHO_AUDIT  = 4, // Prismatic silently miscalibrated (>k faults), Echomantia dual-prime audit caught it!
	SILENT_WRONG_CHART    = 5, // Diagnostic status for ablation / residual negative control
	REFUSED_CONTRACT      = 6,
}

R3_FLAG_BIASED_SENSOR     :: u16(1 << 0)
R3_FLAG_FAULT_REPAIRED    :: u16(1 << 1)
R3_FLAG_SYM_PRUNED        :: u16(1 << 2)
R3_FLAG_ECHO_AUDIT_PASSED :: u16(1 << 3)
R3_FLAG_ECHO_CAUGHT_SIL   :: u16(1 << 4)
R3_FLAG_CUBE_EMBEDDED     :: u16(1 << 5)

// Strict black-box port: combines an uncalibrated/faulty affine parity sensor with echomantia's dual-prime echo.
R3_Sensor_Port :: struct {
	ctx:               rawptr,
	n_ports:           u16,
	read_affine_probe: proc "contextless" (ctx: rawptr, port_u: u16, x_mask: u64, probe_idx: u16) -> (reading: u8, ok: bool),
	emit_linear_mod:   proc "contextless" (ctx: rawptr, origin: u16, out257, out263: []u16) -> bool,
}

// 64 bytes exact (1 cache line, zero dead padding)
R3_Receipt_64 :: struct #align (64) {
	tick_u64:         u64,       // 0..8
	chart_digest:     u64,       // 8..16
	origin_root:      u64,       // 16..24  Chained SplitMix64 digest
	isomer_id:        R3_Isomer, // 24
	status:           R3_Status, // 25
	flags:            u16,       // 26..28
	n_ports:          u16,       // 28..30
	chart_dim:        u16,       // 30..32  Partial-cube u64 dimension
	cal_probes:       u32,       // 32..36  Affine parity probes billed through read_affine_probe
	echo_probes:      u32,       // 36..40  Dual-prime origin launches billed through emit_linear_mod
	faults_repaired:  u16,       // 40..42
	silent_miscal:    u16,       // 42..44
	audit_caught:     u16,       // 44..46
	t_diff_audit:     u16,       // 46..48
	greedy_ok_pairs:  u32,       // 48..52
	greedy_tot_pairs: u32,       // 52..56
	aux_digest:       u64,       // 56..64
}
#assert(size_of(R3_Receipt_64) == 64 && align_of(R3_Receipt_64) == 64)

R3_ORIGIN :: u64(0x5233_4543_485F_5052)

R3_Chain :: struct {
	root: u64,
	tick: u64,
}

R3_Rng :: struct {
	state: u64,
}

r3_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

r3_fold64 :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return r3_mix64((h ~ w) + 0x9e37_79b9_7f4a_7c15)
}

r3_rng_next :: #force_inline proc "contextless" (r: ^R3_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	return r3_mix64(r.state)
}

r3_rng_below :: #force_inline proc "contextless" (r: ^R3_Rng, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	return u32((u64(u32(r3_rng_next(r))) * u64(bound)) >> 32)
}

r3_receipt_root :: proc "contextless" (prev: u64, r: ^R3_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for i in ([7]int{0, 1, 3, 4, 5, 6, 7}) {
		h = r3_fold64(h, words[i])
	}
	return h
}

r3_receipt_seal :: proc "contextless" (ch: ^R3_Chain, r: ^R3_Receipt_64) {
	ch.tick += 1
	r.tick_u64 = ch.tick
	r.origin_root = r3_receipt_root(ch.root, r)
	ch.root = r.origin_root
}

// Exact integer floor(num * 1000 / den) using binary restoring shift-subtract (zero divide operator)
r3_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	u := num * 1000
	if u < den { return 0 }
	q: u64 = 0
	sh: uint = 0
	for (den << sh) <= (u >> 1) && sh < 62 { sh += 1 }
	for {
		ds := den << sh
		if u >= ds { u -= ds; q |= u64(1) << sh }
		if sh == 0 { break }
		sh -= 1
	}
	return u32(q)
}
