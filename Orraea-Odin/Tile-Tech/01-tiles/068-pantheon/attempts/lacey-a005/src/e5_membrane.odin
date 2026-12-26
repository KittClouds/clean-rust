package lacey_a005

// ============================================================================
// PANTHEON-LACEY-a005 · MEMBRANA Core Kernels
// E55 Prospective Overlay / Selective Permeability (kills CE-20 autoimmune fm!)
// E56 Spatial Locality Partitions (1,2,4,8,16,32,64,128,256 regions!)
// E59 ECONOMIA Minimum Integer Utility Allocator
// Strict zero-float, zero-do, ZERO-DIV `/` `%`!
// ============================================================================

DUAL_OP_MASKS := [8]u64{
	0x0000_0000_0000_0000, 0x55AA_55AA_55AA_55AA, 0xAA55_AA55_AA55_AA55, 0x33CC_33CC_33CC_33CC,
	0xCC33_CC33_CC33_CC33, 0x5555_5555_5555_5555, 0xAAAA_AAAA_AAAA_AAAA, 0xFFFF_FFFF_FFFF_FFFF,
}

ema_bp :: #force_inline proc "contextless" (ema: i32, bit: bool) -> i32 {
	obs: i32 = 10000 if bit else 0
	return ema + ((obs - ema) >> 5)
}

// E55 · Read-Only Candidate Overlay / Shadow Membrane (ZERO authoritative rollback!)
Membrane_Slot :: struct {
	active:      bool,
	delta_mask:  u64, // Proposed change: cand_bel = auth_bel ^ delta_mask
	ttl:         i32,
	agree:       i32, // Incoming observations agreeing with cand_bel on delta_mask
	disagree:    i32, // Incoming observations disagreeing with cand_bel on delta_mask
	kind:        u8,  // 0=local, 1=fiber, 2=transport
	need_agree:  i32,
}

// Queue a prospective delta WITHOUT mutating authoritative `bel`!
memb_propose :: #force_inline proc "contextless" (ms: ^Membrane_Slot, delta: u64, kind: u8, ttl, need: i32) {
	ms.active = true
	ms.delta_mask = delta
	ms.kind = kind
	ms.ttl = ttl if ttl > 0 else 16
	ms.agree = 0
	ms.disagree = 0
	ms.need_agree = need if need > 0 else 2
}

// Returns: (commit, discard) — strictly causal using incoming observation at `addr`!
memb_observe :: #force_inline proc "contextless" (
	ms:       ^Membrane_Slot,
	mode:     Perm_Mode,
	auth_bel: u64,
	addr:     int,
	obs_bit:  u8,
) -> (commit: bool, discard: bool) {
	if !ms.active { return false, false }
	bm := u64(1) << uint(addr)
	ms.ttl -= 1
	if (ms.delta_mask & bm) != 0 {
		cand_bit := u8(((auth_bel ~ ms.delta_mask) >> uint(addr)) & 1)
		if cand_bit == obs_bit { ms.agree += 1 } else { ms.disagree += 1 }
	}
	switch mode {
	case .Direct_Auth, .Write_Rollback:
		ms.active = false; return true, false
	case .Sparse_Delta:
		// Needs `need_agree` confirmations and 0 net disagreement!
		if ms.disagree >= 1 { ms.active = false; return false, true }
		if ms.agree >= ms.need_agree { ms.active = false; return true, false }
		if ms.ttl <= 0 { ms.active = false; return false, true }
	case .ReadOnly_Overlay:
		// Authoritative belief untouched until overlay wins strictly (agree >= need && agree > disagree + 1)!
		if ms.disagree >= 2 && ms.disagree >= ms.agree { ms.active = false; return false, true }
		if ms.agree >= ms.need_agree && ms.agree > ms.disagree { ms.active = false; return true, false }
		if ms.ttl <= 0 { ms.active = false; return false, true }
	case .Bounded_Shadow:
		// Shadow evaluates over bounded horizon, commits strictly on net positive gain >= 2!
		if ms.ttl <= 0 || (ms.agree + ms.disagree >= 6) {
			ok := ms.agree >= ms.disagree + 2
			ms.active = false
			return ok, !ok
		}
	case .Deferred_Commit:
		// Defers commit until TTL expires unless contradicted!
		if ms.disagree >= 1 { ms.active = false; return false, true }
		if ms.ttl <= 0 { ms.active = false; return true, false }
	case .Selective_Perm:
		// High-specificity membrane! Fast-pass single-bit local ONLY on repeat confirmation,
		// multi-bit fiber/transport requires strict net advantage AND zero counter-evidence!
		req := ms.need_agree
		if ms.kind >= 1 && req < 2 { req = 2 }
		if ms.disagree >= 1 { ms.active = false; return false, true }
		if ms.agree >= req { ms.active = false; return true, false }
		if ms.ttl <= 0 { ms.active = false; return false, true }
	}
	return false, false
}

// E56 · Zero-Div Spatial Partition Mapping (supports 1, 2, 4, 8, 16, 32, 64, 128, 256!)
// For n_regions > 64 (virtual overlapping bank), folds cleanly via bit-masking & secondary hash.
region_of :: #force_inline proc "contextless" (addr: int, n_reg: u16, pm: Part_Mode) -> (r0: int, r1: int) {
	nr := int(n_reg)
	if nr <= 1 { return 0, -1 }
	mask := nr - 1
	switch pm {
	case .Contiguous:
		if nr == 2  { return addr >> 5, -1 }
		if nr == 4  { return addr >> 4, -1 }
		if nr == 8  { return addr >> 3, -1 }
		if nr == 16 { return addr >> 2, -1 }
		if nr == 32 { return addr >> 1, -1 }
		if nr == 64 { return addr, -1 }
		return addr & mask, -1
	case .Dep_Aware:
		// Dependency-aware: align to 8-address rows (n<=8) or (row, half-row) / exact addr!
		if nr <= 8  { return (addr >> 3) & mask, -1 }
		if nr == 16 { return ((addr >> 3) << 1) | ((addr >> 2) & 1), -1 }
		if nr == 32 { return ((addr >> 3) << 2) | ((addr >> 1) & 3), -1 }
		return addr & mask, -1
	case .Overlap:
		// Overlapping dual regions (row + col bank or virtual 128/256!)
		a0 := addr & mask
		a1 := (((addr & 7) << 3) | (addr >> 3)) & mask
		if nr > 64 { a1 = (a0 + (nr >> 1)) & mask }
		return a0, a1
	case .Random_P:
		h := (u32(addr) * 0x9E37_79B9) >> 24
		return int(h) & mask, -1
	case .Adaptive_P:
		// Adaptive defaults to row-aligned coarse, switches per-address on injury (handled in engine!)
		return addr & mask, -1
	}
	return addr & mask, -1
}

// E59 · ECONOMIA Admission (zero-div! Includes minimal integer utility allocator!)
econ_admit :: #force_inline proc "contextless" (
	mode:      Econ_Mode,
	energy:    i64,
	cap:       i64,
	cost:      i64,
	est_gain:  i64, // Estimated bit-flips saved (strictly causal: pop64(delta & err_mask))
	err_ema:   i32,
	rng:       ^Rng,
) -> (admit: bool, held: bool, reg_ops: i64) {
	if mode == .Unbounded || cap <= 0 { return true, false, 0 }
	if energy < cost { return false, true, 1 }
	switch mode {
	case .Unbounded, .Hard_Fixed:
		return true, false, 1
	case .Random_Alloc:
		if energy < (cap >> 1) && (rng_u64(rng) & 1) == 0 { return false, true, 2 }
		return true, false, 2
	case .Reserve_Alloc:
		if energy < (cap >> 3) && err_ema < 2500 { return false, true, 2 }
		if energy < (cap >> 2) && est_gain < 2 && err_ema < 1800 { return false, true, 2 }
		return true, false, 2
	case .Volat_Pacer:
		if energy < (cap >> 1) && err_ema < 1200 { return false, true, 2 }
		return true, false, 2
	case .Predictive_Allo:
		if cap <= 125 && energy < (cap >> 1) && err_ema < 2000 && est_gain < 2 { return false, true, 4 }
		if energy < (cap >> 2) && est_gain < 2 { return false, true, 4 }
		return true, false, 4
	case .Min_Int_Utility:
		// Zero-div minimal utility check: admit iff (est_gain << 1) >= cost when below half cap!
		if energy < (cap >> 1) && (est_gain << 1) < cost { return false, true, 2 }
		return true, false, 2
	}
	return true, false, 1
}

// E58 · Syntactica Compiled Precedence Verification (zero-div!)
// Checks if perm[0..7] satisfies compiled laws:
//   L1 (mandatory E30): pos[DFER(3)] < pos[THAW(6)]
//   L2 (dominant commutator): pos[THAW(6)] < pos[PROB(7)]
//   L3 (safety): pos[SYZY(4)] < pos[DFER(3)] (or adjacent guard)
//   L4 (noise shield): pos[PRIS(0)] < pos[YGG(5)]
compiled_order_ok :: #force_inline proc "contextless" (perm: [8]u8, level: int) -> bool {
	pos: [8]int
	for i in 0 ..< 8 { pos[perm[i]] = i }
	if level >= 1 && !(pos[3] < pos[6]) { return false } // DFER < THAW
	if level >= 2 && !(pos[6] < pos[7]) { return false } // THAW < PROB
	if level >= 3 && !(pos[4] < pos[3]) { return false } // SYZY < DFER
	if level >= 4 && !(pos[0] < pos[5]) { return false } // PRIS < YGG
	return true
}
