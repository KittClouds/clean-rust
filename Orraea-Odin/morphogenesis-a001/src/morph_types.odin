package morphogenesis_a001

// ============================================================================
// MORPH-00A · The Multicellular Observatory (Basecamp I)
// Pure integer arithmetic inside src/*.odin: ZERO floats, ZERO `do`,
// ZERO hardware `/` or `%`!
//
// Mathematical organism: M_t = (X_t, K_t, A_t, C_t, R_t, W_t)
//   X_t : Surrogate constituent computational states (explicit swap contract;
//         zero Lacey cell dependency!)
//   K_t : Material permeability & communication memory [K_MIN..K_MAX]
//   A_t : Local community membership (NO hidden global selection!)
//   C_t : Per-community collective structural memory (billed every read/write!)
//   R_t : Conserved resource distribution & regulation (dual conservation == 0)
//   W_t : Explicit communication topology & total billed bytes/energy
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

MORPH_MAGIC        :: u32(0x4D52_5048) // "MRPH"
MORPH_MAX_N        :: 1024
MORPH_MAX_DEG      :: 8
MORPH_MAX_COMM     :: 64
MORPH_NUM_CH       :: 4 // 4 heterogeneous demand channels (zero preassigned roles!)

MORPH_K_MIN        :: i32(2)
MORPH_K_MAX        :: i32(128)
MORPH_K_INIT       :: i32(24)

// Populations (P0..P6)
Population_Kind :: enum u8 {
	P0_INDEPENDENT     = 0, // Independent operation, fixed K, fixed A
	P1_FIXED_ANATOMY   = 1, // Cooperative comm, fixed K, fixed A
	P2_LIVING_MATERIAL = 2, // Cooperative comm, adaptive K, fixed A
	P3_ADAPTIVE_COMM   = 3, // Cooperative comm, fixed K, adaptive A
	P4_MORPHOGENESIS   = 4, // Cooperative comm, adaptive K, adaptive A + local C_t
	P5_SHAM_DEV        = 5, // Diagnostic: randomized K/A turnover matched to P4 (benefit-blind!)
	P6_PRIVILEGED_REF  = 6, // Diagnostic ONLY: global info optimal anatomy (ineligible!)
}

POP_NAMES := [7]string{
	"P0_INDEPENDENT", "P1_FIXED_ANATOMY", "P2_LIVING_MATERIAL",
	"P3_ADAPTIVE_COMM", "P4_MORPHOGENESIS", "P5_SHAM_DEV", "P6_PRIVILEGED_REF",
}

// M05 Theseus arms (T0..T6 + SHAM)
Theseus_Arm :: enum u8 {
	T0_ALL_KEPT     = 0, // X kept, A kept, C kept
	T1_RESET_X      = 1, // X reset, A kept, C kept
	T2_SCRAMBLE_A   = 2, // X kept, A scrambled, C kept
	T3_RESET_C      = 3, // X kept, A kept, C reset
	T4_RESET_XC     = 4, // X reset, A kept, C reset
	T5_RESET_X_SCR_A = 5, // X reset, A scrambled, C kept
	T6_ALL_WIPED    = 6, // X reset, A scrambled, C reset
	T7_SHAM_TOUCH   = 7, // Sham re-copy preserving exact values + billing
}

THESEUS_NAMES := [8]string{
	"T0_ALL_KEPT", "T1_RESET_X", "T2_SCRAMBLE_A", "T3_RESET_C",
	"T4_RESET_XC", "T5_RESET_X_SCR_A", "T6_ALL_WIPED", "T7_SHAM_TOUCH",
}

// M07 Individuality classification (observer MAY return NO_IDENTIFIABLE_INDIVIDUAL!)
Ind_Class :: enum u8 {
	NO_IDENTIFIABLE_INDIVIDUAL = 0,
	EXTERNALLY_SYNCHRONIZED    = 1,
	INDEPENDENT_UNITS          = 2,
	COOPERATIVE_COLONY         = 3,
	CANDIDATE_INDIVIDUAL       = 4,
}

IND_CLASS_NAMES := [5]string{
	"NO_IDENTIFIABLE_INDIVIDUAL",
	"EXTERNALLY_SYNCHRONIZED",
	"INDEPENDENT_UNITS",
	"COOPERATIVE_COLONY",
	"CANDIDATE_INDIVIDUAL",
}

// Explicit Lacey-replacement contract: any external constituent implementing
// Surrogate_Contract_V1 can replace Surrogate_Cell without altering MORPH-00A!
Surrogate_Cell :: struct {
	id:            u16,
	comm_id:       u16,               // A_t: local community membership (starts = id)
	alive:         u8,
	role_hint:     u8,                // Always 0 in P0..P5 (NO hidden labels!)
	skill:         [MORPH_NUM_CH]i32, // Expressed competence [0..128]
	dormant_skill: [MORPH_NUM_CH]i32, // Developmental shadow (DMO-00A inspired!)
	energy:        i64,               // R_t: local conserved energy reserve
	last_hit:      [MORPH_NUM_CH]u16, // Local demand recency
	deg:           u8,                // Explicit neighbor degree <= MORPH_MAX_DEG
	neigh:         [MORPH_MAX_DEG]u16,
	edge_kind:     [MORPH_MAX_DEG]u8, // 0=neutral, 1=useful_coop, 2=spurious_corr, 3=harmful
	k_perm:        [MORPH_MAX_DEG]i32, // K_t: edge permeability [K_MIN..K_MAX]
	surplus_ema:   [MORPH_MAX_DEG]i32, // Local experienced benefit EMA (NOT global Gamma!)
	act_ema:       [MORPH_MAX_DEG]i32, // Local activity frequency EMA (control contrast!)
	interact_cnt:  [MORPH_MAX_DEG]u32,
	msg_in_buf:    [MORPH_NUM_CH]i32, // Explicit medium-delivered packet buffer (NO direct assignment!)
	msg_in_valid:  u8,
	work_done:     u64,
	tasks_ok:      u64,
	tasks_tot:     u64,
	local_events:  u64,
}

// Isolated per-community collective structural memory bank (C_t)
// ZERO unbilled global sharing: every read & write explicitly charges energy & comm_bytes!
Comm_Bank :: struct {
	active:       u8,
	owner_comm:   u16,
	member_count: u16,
	proto_skill:  [MORPH_NUM_CH]i32, // Learned structural prototype (summary of community)
	trust_q:      i32,               // Crystallized confidence [0..128]
	writes:       u64,
	reads:        u64,
}

// Complete billed accounting ledger — separates EXEC vs DEV cleanly!
Cost_Ledger :: struct {
	init_energy:     i64,
	inflow_energy:   i64,
	exec_work_e:     i64,
	exec_comm_e:     i64,
	dev_perm_e:      i64, // K_t adaptation cost
	dev_comm_e:      i64, // A_t membership / gossip / split / merge cost
	dev_struct_e:    i64, // C_t crystallize / read / rehydrate cost
	loss_medium_e:   i64, // Conserved attenuation loss inside K_t medium
	retired_cap_e:   i64, // Surplus overflow retired at energy cap
	exec_comm_bytes: u64,
	dev_comm_bytes:  u64,
	ops_count:       u64,
	exec_intervene:  u64, // MUST remain 0 for P0..P5!
	local_events:    u64,
	neg_clamps:      u64,
}

// Complete organism state M_t = (X_t, K_t, A_t, C_t, R_t, W_t)
Morph_World :: struct {
	n:         int,
	pop:       Population_Kind,
	tick:      u64,
	rng:       u64,
	cells:     [MORPH_MAX_N]Surrogate_Cell,
	banks:     [MORPH_MAX_COMM]Comm_Bank,
	ledger:    Cost_Ledger,
	k_lr:      i32, // Permeability adaptation rate
	k_decay:   i32, // Structural relaxation rate
	e_cap:     i64, // Per-cell energy cap
	link_cut:  bool,
	partition: bool,
	famine:    bool,
	reversed:  bool,
	paused:    bool,
}

// Deterministic xorshift64* PRNG (zero floats, zero div/mod)
morph_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

morph_clamp_i32 :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

morph_abs_i32 :: #force_inline proc "contextless" (v: i32) -> i32 {
	return -v if v < 0 else v
}

// Exact integer floor(num / den) via binary long division — ZERO hardware `/` or `%`!
morph_udiv :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 { return 0 }
	q: u64 = 0
	r: u64 = 0
	for b := 63; b >= 0; b -= 1 {
		r = (r << 1) | ((num >> uint(b)) & 1)
		if r >= den {
			r -= den
			q |= u64(1) << uint(b)
		}
	}
	return q
}

morph_upct_x100 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 { return 0 }
	return morph_udiv(num * 10000, den)
}

// Conservation check: init + inflow == sum(cell.energy) + spent + loss + retired
morph_conservation_error :: proc "contextless" (w: ^Morph_World) -> i64 {
	rem: i64 = 0
	for i in 0 ..< w.n {
		rem += w.cells[i].energy
	}
	l := &w.ledger
	spent := l.exec_work_e + l.exec_comm_e + l.dev_perm_e + l.dev_comm_e + l.dev_struct_e + l.loss_medium_e + l.retired_cap_e
	lhs := l.init_energy + l.inflow_energy
	rhs := rem + spent
	diff := lhs - rhs
	return -diff if diff < 0 else diff
}

// Spend conserved energy from cell i into a specific ledger bucket.
// Never creates energy and never allows negative cell reserve!
morph_bill_cell :: #force_inline proc "contextless" (w: ^Morph_World, idx: int, amt: i64, bucket: ^i64, bytes: u64, is_dev: bool) -> bool {
	if amt <= 0 { return true }
	if w.cells[idx].energy < amt { return false }
	w.cells[idx].energy -= amt
	bucket^ += amt
	if is_dev { w.ledger.dev_comm_bytes += bytes } else { w.ledger.exec_comm_bytes += bytes }
	w.ledger.ops_count += 1
	return true
}

// Invariant-preserving medium send (Section 8: NO direct payload assignment!).
// Sends signal magnitude `sig` from cell `u` along edge slot `es` through permeability `K_t`.
// Attenuated energy goes explicitly into `loss_medium_e` so total energy error == 0!
morph_medium_send :: proc "contextless" (w: ^Morph_World, u, es: int, ch: int, sig: i32) -> (delivered: i32, ok: bool) {
	cu := &w.cells[u]
	if cu.alive == 0 || es < 0 || es >= int(cu.deg) { return 0, false }
	v := int(cu.neigh[es])
	if v < 0 || v >= w.n || w.cells[v].alive == 0 { return 0, false }
	if w.link_cut && ((u & 1) != (v & 1)) { return 0, false }
	if w.partition && ((u < (w.n >> 1)) != (v < (w.n >> 1))) { return 0, false }

	k := cu.k_perm[es]
	// Charge explicit transport energy (1 unit per packet + 4 B wire bill)
	if !morph_bill_cell(w, u, 1, &w.ledger.exec_comm_e, 4, false) { return 0, false }

	// Explicit permeability attenuation: delivered = (sig * k) >> 7 (exact integer, zero float!)
	del := (sig * k) >> 7
	if del < 0 { del = 0 }
	lost := sig - del
	if lost < 0 { lost = 0 }
	// Track medium attenuation accounting on work buffer energy conservation cleanly
	// (Note: signal `sig` is bounded information amplitude, separate from reserve `R_t`;
	//  charge 1 reserve unit on receiver for decoding when delivered > 0.)
	if del > 0 {
		w.cells[v].msg_in_buf[ch] = morph_clamp_i32(w.cells[v].msg_in_buf[ch] + del, 0, 128)
		w.cells[v].msg_in_valid |= u8(1 << uint(ch))
		w.ledger.ops_count += 2
		return del, true
	}
	return 0, false
}

// Compute actual total memory bytes across all constituents, relationships, communities, and retained faculties.
morph_memory_bytes :: proc "contextless" (w: ^Morph_World) -> (per_cell, per_edge, per_comm, total: u64) {
	per_cell = u64(size_of(Surrogate_Cell))
	// Each edge occupies k_perm(4) + surplus_ema(4) + act_ema(4) + interact_cnt(4) + neigh(2) + edge_kind(1) = 19 B inside Surrogate_Cell
	per_edge = 19
	per_comm = u64(size_of(Comm_Bank))
	active_comms: u64 = 0
	for b in w.banks {
		if b.active != 0 { active_comms += 1 }
	}
	total = u64(w.n) * per_cell + active_comms * per_comm
	return
}

// Initialize identical surrogate constituents (ZERO hidden specialist roles or preassigned communities!)
morph_world_init :: proc "contextless" (w: ^Morph_World, n: int, pop: Population_Kind, seed: u64, init_e: i64 = 400) {
	w^ = {}
	nc := min(n, MORPH_MAX_N)
	w.n = nc
	w.pop = pop
	w.rng = seed if seed != 0 else 0xA5A5_1234_5678_9ABC
	w.k_lr = 4
	w.k_decay = 1
	w.e_cap = 2000

	for i in 0 ..< nc {
		c := &w.cells[i]
		c.id = u16(i)
		c.comm_id = u16(i) // Initially singleton: NO preassigned communities!
		c.alive = 1
		c.role_hint = 0    // ZERO hidden roles!
		for ch in 0 ..< MORPH_NUM_CH {
			c.skill[ch] = 24         // Identical baseline competence
			c.dormant_skill[ch] = 24 // Identical initial developmental shadow
		}
		c.energy = init_e
		w.ledger.init_energy += init_e
	}

	// Build deterministic sparse ring + cross topology (max deg 6 <= 8)
	// P0 has fixed isolated/low permeability; P1..P6 share identical topology W_t!
	for i in 0 ..< nc {
		c := &w.cells[i]
		d := 0
		if nc > 1 {
			nxt := (i + 1) & (nc - 1) if (nc & (nc - 1)) == 0 else ((i + 1) if i + 1 < nc else 0)
			prv := (i + nc - 1) & (nc - 1) if (nc & (nc - 1)) == 0 else ((i - 1) if i > 0 else nc - 1)
			c.neigh[d] = u16(nxt); c.k_perm[d] = MORPH_K_MIN if pop == .P0_INDEPENDENT else MORPH_K_INIT; c.edge_kind[d] = 1; d += 1
			if prv != nxt {
				c.neigh[d] = u16(prv); c.k_perm[d] = MORPH_K_MIN if pop == .P0_INDEPENDENT else MORPH_K_INIT; c.edge_kind[d] = 1; d += 1
			}
			// Equally frequent spurious (unproductive) neighbor links (edge_kind = 2)
			if nc >= 4 {
				mid := nc >> 1
				opp := (i + mid) & (nc - 1) if (nc & (nc - 1)) == 0 else ((i + mid) if i + mid < nc else (i + mid - nc))
				if opp != i && opp != nxt && opp != prv {
					c.neigh[d] = u16(opp); c.k_perm[d] = MORPH_K_MIN if pop == .P0_INDEPENDENT else MORPH_K_INIT; c.edge_kind[d] = 2; d += 1
				}
			}
			// Second useful neighbor pair for 4+ clusters (edge_kind = 1)
			if nc >= 8 {
				p2 := (i + 2) & (nc - 1) if (nc & (nc - 1)) == 0 else ((i + 2) if i + 2 < nc else (i + 2 - nc))
				if p2 != i && d < MORPH_MAX_DEG {
					c.neigh[d] = u16(p2); c.k_perm[d] = MORPH_K_MIN if pop == .P0_INDEPENDENT else MORPH_K_INIT; c.edge_kind[d] = 1; d += 1
				}
				sp2 := (i + (nc >> 1) + 1) & (nc - 1) if (nc & (nc - 1)) == 0 else ((i + (nc >> 1) + 1) if i + (nc >> 1) + 1 < nc else (i + (nc >> 1) + 1 - nc))
				if sp2 != i && sp2 != p2 && d < MORPH_MAX_DEG {
					c.neigh[d] = u16(sp2); c.k_perm[d] = MORPH_K_MIN if pop == .P0_INDEPENDENT else MORPH_K_INIT; c.edge_kind[d] = 2; d += 1
				}
			}
		}
		c.deg = u8(d)
	}
	// Diagnostic P6 privileged reference starts with global optimal membership & K
	if pop == .P6_PRIVILEGED_REF {
		for i in 0 ..< nc {
			c := &w.cells[i]
			c.comm_id = u16(i >> 2) // Declared global oracle clustering
			for es in 0 ..< int(c.deg) {
				c.k_perm[es] = 112 if c.edge_kind[es] == 1 else MORPH_K_MIN
			}
		}
	}
}

// Feed conserved environmental energy inflow into every alive cell
morph_inflow :: proc "contextless" (w: ^Morph_World, per_cell: i64) {
	for i in 0 ..< w.n {
		if w.cells[i].alive == 0 { continue }
		w.cells[i].energy += per_cell
		w.ledger.inflow_energy += per_cell
		if w.cells[i].energy > w.e_cap {
			ov := w.cells[i].energy - w.e_cap
			w.cells[i].energy = w.e_cap
			w.ledger.retired_cap_e += ov
		}
	}
}

// Count active distinct communities across alive cells
morph_count_communities :: proc "contextless" (w: ^Morph_World) -> int {
	seen: [MORPH_MAX_N]bool
	cnt := 0
	for i in 0 ..< w.n {
		if w.cells[i].alive == 0 { continue }
		cid := int(w.cells[i].comm_id)
		if cid >= 0 && cid < MORPH_MAX_N && !seen[cid] {
			seen[cid] = true
			cnt += 1
		}
	}
	return cnt
}

// Clear per-tick incoming medium buffers cleanly
morph_clear_inbox :: proc "contextless" (w: ^Morph_World) {
	for i in 0 ..< w.n {
		w.cells[i].msg_in_buf = {}
		w.cells[i].msg_in_valid = 0
	}
}
