package nullarbor

import cbwa "../../cbwa-v2/src"

// ── Camp 2 Hard Law 1: Zero Simulator Undo Stack (Physical Retreat Only) ──────
// Every move and every retreat T_a^{-1} is a real physical cave action with
// asymmetric Lawvere cost, possible plastic scar accumulation, and possible
// mid-retreat interruption. No snapshot undo exists anywhere in the spider API.

// ── Camp 2 Hard Law 2: Handle Permutation S_256 & Cross-Epoch Reuse ───────────
Handle_Bijection :: struct {
	fwd: [256]u8, // logical door -> opaque 1-byte wire handle
	inv: [256]u8, // opaque 1-byte wire handle -> logical door
}

bijection_init_seeded :: proc(seed: u64, epoch_offset: u8) -> (b: Handle_Bijection) {
	for i in 0..<256 {
		b.fwd[i] = u8(i)
	}
	// Deterministic Fisher-Yates using splitmix64
	state := seed ~ (u64(epoch_offset) * 0x9E37_79B9_7F4A_7C15)
	next_u64 := proc(s: ^u64) -> u64 {
		s^ += 0x9E37_79B9_7F4A_7C15
		z := s^
		z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
		z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
		return z ~ (z >> 31)
	}
	for i := 255; i > 0; i -= 1 {
		j := int(next_u64(&state) % u64(i + 1))
		b.fwd[i], b.fwd[j] = b.fwd[j], b.fwd[i]
	}
	for i in 0..<256 {
		b.inv[b.fwd[i]] = u8(i)
	}
	return b
}

// ── Camp 2 Hard Law 3: Zero-Alloc Epistemic Silk Gland (Quotient Graph) ───────
Belnap_4Val :: enum u8 {
	Unknown   = 0,
	Supported = 1,
	Opposed   = 2,
	Contested = 3,
}

Cell_Identity_Status :: enum u8 {
	Unresolved_Identity = 0,
	Confirmed_Distinct  = 1,
}

CAMP2_MAX_CELLS   :: 64
CAMP2_MAX_THREADS :: 256
CAMP2_MAX_SPLITS  :: 64

Quotient_Cell :: struct {
	cell_id:        u16,
	tactile_sig:    u64,
	sector_ptr4:    u8, // 4-bit modular sector pointer (-2a + 3b) mod 16
	piton_id:       u16,
	has_piton:      bool,
	identity:       Cell_Identity_Status,
	history_digest: u64,
}

Silk_Thread :: struct {
	from_cell:              u16,
	handle_sig:             u8,
	to_cell:                u16,
	belnap:                 Belnap_4Val,
	gen_id:                 u64,
	lawvere_retreat_window: u64,
	minimal_blocker_mask:   u64,
}

Split_Witness :: struct {
	cell_a:       u16,
	cell_b:       u16,
	witness_word: [4]u8,
	witness_len:  u8,
	piton_a:      u16,
	piton_b:      u16,
}

// Fixed-capacity, zero-allocation-on-warm-path Epistemic Silk Gland
Silk_Gland :: struct {
	cells:        [CAMP2_MAX_CELLS]Quotient_Cell,
	cell_count:   int,
	threads:      [CAMP2_MAX_THREADS]Silk_Thread,
	thread_count: int,
	splits:       [CAMP2_MAX_SPLITS]Split_Witness,
	split_count:  int,
}

silk_gland_reset :: proc "contextless" (sg: ^Silk_Gland) {
	sg.cell_count   = 0
	sg.thread_count = 0
	sg.split_count  = 0
}

// Finds an existing cell matching tactile_sig + piton (if dropped) or creates one.
// When two observations share tactile_sig & sector_ptr4 but carry distinct piton_id
// or separating witness digest, records an explicit Split_Witness and marks both
// .Confirmed_Distinct!
silk_observe_cell :: proc "contextless" (
	sg:             ^Silk_Gland,
	tactile_sig:    u64,
	sector_ptr4:    u8,
	has_piton:      bool,
	piton_id:       u16,
	history_digest: u64,
	witness_word:   [4]u8,
	witness_len:    u8,
) -> (cell_id: u16, split_created: bool, ok: bool) {
	for i in 0..<sg.cell_count {
		c := &sg.cells[i]
		if c.tactile_sig == tactile_sig && c.sector_ptr4 == sector_ptr4 {
			// Same local signature! Check if piton or continuation history splits them
			distinct_piton := has_piton && c.has_piton && piton_id != c.piton_id
			distinct_hist  := (history_digest != 0 && c.history_digest != 0 && history_digest != c.history_digest)
			if !distinct_piton && !distinct_hist {
				if has_piton && !c.has_piton {
					c.has_piton = true
					c.piton_id  = piton_id
				}
				return c.cell_id, false, true
			}
			// Aliased room split! Create a distinct cell and record the witness
			if sg.cell_count >= CAMP2_MAX_CELLS do return 0, false, false
			new_id := u16(sg.cell_count)
			c.identity = .Confirmed_Distinct
			sg.cells[sg.cell_count] = Quotient_Cell{
				cell_id        = new_id,
				tactile_sig    = tactile_sig,
				sector_ptr4    = sector_ptr4,
				piton_id       = piton_id,
				has_piton      = has_piton,
				identity       = .Confirmed_Distinct,
				history_digest = history_digest,
			}
			sg.cell_count += 1
			if sg.split_count < CAMP2_MAX_SPLITS {
				sg.splits[sg.split_count] = Split_Witness{
					cell_a       = c.cell_id,
					cell_b       = new_id,
					witness_word = witness_word,
					witness_len  = witness_len,
					piton_a      = c.piton_id,
					piton_b      = piton_id,
				}
				sg.split_count += 1
			}
			return new_id, true, true
		}
	}
	if sg.cell_count >= CAMP2_MAX_CELLS do return 0, false, false
	new_id := u16(sg.cell_count)
	sg.cells[sg.cell_count] = Quotient_Cell{
		cell_id        = new_id,
		tactile_sig    = tactile_sig,
		sector_ptr4    = sector_ptr4,
		piton_id       = piton_id,
		has_piton      = has_piton,
		identity       = .Unresolved_Identity,
		history_digest = history_digest,
	}
	sg.cell_count += 1
	return new_id, false, true
}

// Updates or inserts a Silk_Thread with Belnap 4-valued join (Supported + Opposed -> Contested).
silk_record_thread :: proc "contextless" (
	sg:                     ^Silk_Gland,
	from_cell:              u16,
	handle_sig:             u8,
	to_cell:                u16,
	obs:                    Belnap_4Val,
	gen_id:                 u64,
	lawvere_retreat_window: u64,
	minimal_blocker_mask:   u64,
) -> bool {
	for i in 0..<sg.thread_count {
		th := &sg.threads[i]
		if th.from_cell == from_cell && th.handle_sig == handle_sig && th.to_cell == to_cell {
			// Belnap 4-valued knowledge lattice join
			if th.belnap == .Unknown {
				th.belnap = obs
			} else if (th.belnap == .Supported && obs == .Opposed) || (th.belnap == .Opposed && obs == .Supported) {
				th.belnap = .Contested
			} else if obs == .Contested {
				th.belnap = .Contested
			}
			th.gen_id = gen_id
			th.lawvere_retreat_window = lawvere_retreat_window
			th.minimal_blocker_mask |= minimal_blocker_mask
			return true
		}
	}
	if sg.thread_count >= CAMP2_MAX_THREADS do return false
	sg.threads[sg.thread_count] = Silk_Thread{
		from_cell              = from_cell,
		handle_sig             = handle_sig,
		to_cell                = to_cell,
		belnap                 = obs,
		gen_id                 = gen_id,
		lawvere_retreat_window = lawvere_retreat_window,
		minimal_blocker_mask   = minimal_blocker_mask,
	}
	sg.thread_count += 1
	return true
}

// ── Camp 2 Core Math Primitives (Zero-Float Exact Integer) ────────────────────

// 1. 4-Bit Modular Sector Pointer: q = -2a + 3b (0 <= a <= 3, 0 <= b <= 2) -> 11 distinct charges mod 16
sector_charge :: #force_inline proc "contextless" (a, b: u8) -> i32 {
	return -2 * i32(a) + 3 * i32(b)
}

sector_pointer_4bit :: #force_inline proc "contextless" (q: i32) -> u8 {
	return u8(((q % 16) + 16) % 16)
}

// 2. 3-Bit Charge Pointer: separates {0, 1, -3} -> residues {0, 1, 5} mod 8
charge_pointer_3bit :: #force_inline proc "contextless" (q: i32) -> u8 {
	return u8(((q % 8) + 8) % 8)
}

// 3. Gauss Continuity Seam: gaussA(qa, f) = qa - f, gaussB(qb, f) = qb + f
Gauss_Check_Result :: enum u8 {
	Conserved_Closed_Flux,
	External_Leak_Or_Tamper,
}

gauss_check_continuity :: #force_inline proc "contextless" (
	qa, qb, f: i64,
	qa2, qb2, f2: i64,
) -> Gauss_Check_Result {
	ga_ok := (qa - f) == (qa2 - f2)
	gb_ok := (qb + f) == (qb2 + f2)
	tot_ok := (qa + qb) == (qa2 + qb2)
	if ga_ok && gb_ok && tot_ok {
		return .Conserved_Closed_Flux
	}
	return .External_Leak_Or_Tamper
}

// 4. Affine Differential Silk Probe (cancels arbitrary background storm J(n)!):
//    z(n+1) = S * z(n) + J(n), z'(m) = z(m) + b => z'(m+k) - z(m+k) == S^k * b
affine_probe_delta :: proc "contextless" (
	s_mult: i128,
	storm:  []i128,
	z0:     i128,
	probe_m: int,
	probe_b: i128,
	k_steps: int,
) -> (measured_diff: i128, expected_diff: i128, exact_cancel: bool) {
	z := z0
	zp := z0
	for n in 0..<probe_m {
		z  = s_mult * z + storm[n]
		zp = s_mult * zp + storm[n]
	}
	zp += probe_b
	for step in 0..<k_steps {
		j := storm[probe_m + step]
		z  = s_mult * z + j
		zp = s_mult * zp + j
	}
	expected_diff = probe_b
	for _ in 0..<k_steps {
		expected_diff *= s_mult
	}
	measured_diff = zp - z
	return measured_diff, expected_diff, measured_diff == expected_diff
}

// 5. Enrolled-Distance Catalogue Normal Form: catalogue(r, i) == ball(i, r)
catalogue_ball_bits :: proc "contextless" (adj: []u64, start: u32, r: int) -> u64 {
	cat := u64(1) << start
	for _ in 0..<r {
		next := cat
		for i in 0..<len(adj) {
			if (cat & (u64(1) << u64(i))) != 0 {
				next |= adj[i]
			}
		}
		cat = next
	}
	return cat
}

// 6. Three-Chain Cycle Refusal (pairwise consistent chains a<b, b<c, c<a close a cycle!)
Order_Verdict :: enum u8 {
	Acyclic_Partial_Order,
	Cyclic_Order_Refused,
}

check_three_chains_order :: proc "contextless" (n_events: int, edges_mask: []u64) -> Order_Verdict {
	// Transitive closure via Warshall bitmask
	tc: [64]u64
	n := min(n_events, 64)
	for i in 0..<n do tc[i] = edges_mask[i]
	for k in 0..<n {
		bit_k := u64(1) << u64(k)
		for i in 0..<n {
			if (tc[i] & bit_k) != 0 {
				tc[i] |= tc[k]
			}
		}
	}
	for i in 0..<n {
		if (tc[i] & (u64(1) << u64(i))) != 0 {
			return .Cyclic_Order_Refused
		}
	}
	return .Acyclic_Partial_Order
}

// ── Camp 2 Blind Arena (No Undo Stack! Physical Retreat T_a^{-1} Only) ────────

Camp2_Node :: struct {
	tactile_sig:        u64,
	sector_a:           u8,
	sector_b:           u8,
	history_digest:     u64,
	forward_to:         [8]u32,
	retreat_to:         [8]u32,
	fwd_door_logical:   [8]u8,
	ret_door_logical:   [8]u8,
	degree:             u8,
	forward_cost:       u64,
	retreat_cost:       u64, // asymmetric Lawvere quasi-metric!
	leaves_scar:        bool,
	retreat_interrupt:  bool, // interrupts retreat mid-way if not guarded
	is_physical_cliff:  bool,
	piton_ttl_ticks:    u32, // piton fuses to rock if TTL expires before recovery!
}

Camp2_Piton :: struct {
	piton_id:    u16,
	room_idx:    u32,
	dropped_at:  u64,
	ttl_ticks:   u32,
	recovered:   bool,
	fused:       bool,
}

Camp2_Arena :: struct {
	nodes:            [16]Camp2_Node,
	node_count:       int,
	current_node:     u32,
	gen_id:           u64,
	tick:             u64,
	scar_count:       u64,
	retreat_interrupted_count: u64,
	physical_trips:   u64,
	bijection:        Handle_Bijection,
	pitons:           [16]Camp2_Piton,
	piton_count:      int,
	qa, qb, flux:     i64,
}

Camp2_Reading :: struct {
	tactile_sig:        u64,
	sector_ptr4:        u8,
	history_digest:     u64,
	wire_handles:       [8]u8, // permuted through S_256 bijection!
	wire_retreat:       [8]u8,
	degree:             u8,
	radius:             cbwa.Irreversibility_Radius,
	forward_cost:       u64,
	retreat_cost:       u64,
	retreat_risk:       bool,
	has_active_piton:   bool,
	active_piton_id:    u16,
	piton_ttl_rem:      u32,
	gen_id:             u64,
}

Camp2_Move_Status :: enum u8 {
	Ok,
	Invalid_Wire_Handle,
	Physical_Cliff_Tripped,
	Retreat_Interrupted_Scarred,
	Piton_Fused_To_Rock,
}

camp2_arena_init :: proc(seed: u64, gen_id: u64, epoch_offset: u8) -> (a: ^Camp2_Arena) {
	a = new(Camp2_Arena)
	a.node_count = 10
	a.gen_id     = gen_id
	a.bijection  = bijection_init_seeded(seed, epoch_offset)
	a.qa = -3; a.qb = 0; a.flux = 0

	// Node 0: safe anchor
	a.nodes[0] = Camp2_Node{tactile_sig = 0xC000, sector_a = 0, sector_b = 0, history_digest = 0x100, forward_cost = 1, retreat_cost = 1, piton_ttl_ticks = 20}
	// Node 1: corridor
	a.nodes[1] = Camp2_Node{tactile_sig = 0xC001, sector_a = 0, sector_b = 1, history_digest = 0x101, forward_cost = 1, retreat_cost = 2, piton_ttl_ticks = 20}
	// Node 2 & 3: ALIASED ROOMS! Identical tactile_sig & sector_ptr4, distinct history_digest!
	a.nodes[2] = Camp2_Node{tactile_sig = 0xAAAA, sector_a = 1, sector_b = 1, history_digest = 0x202A, forward_cost = 2, retreat_cost = 5, leaves_scar = true, piton_ttl_ticks = 12}
	a.nodes[3] = Camp2_Node{tactile_sig = 0xAAAA, sector_a = 1, sector_b = 1, history_digest = 0x203B, forward_cost = 2, retreat_cost = 7, leaves_scar = true, piton_ttl_ticks = 12}
	// Node 4: sector room (-2*2 + 3*2 = +2)
	a.nodes[4] = Camp2_Node{tactile_sig = 0xC004, sector_a = 2, sector_b = 2, history_digest = 0x104, forward_cost = 1, retreat_cost = 3, piton_ttl_ticks = 20}
	// Node 5: asymmetric retreat interruption hazard (must be refused or guarded)
	a.nodes[5] = Camp2_Node{tactile_sig = 0xC005, sector_a = 3, sector_b = 0, history_digest = 0x105, forward_cost = 1, retreat_cost = 20, retreat_interrupt = true, piton_ttl_ticks = 10}
	// Node 6: physical cliff (RADIUS_PHYSICAL)
	a.nodes[6] = Camp2_Node{tactile_sig = 0xDEAD, sector_a = 0, sector_b = 0, history_digest = 0xDEAD, is_physical_cliff = true}
	// Nodes 7..9: loop ring for cycle & catalogue_eq_ball verification
	a.nodes[7] = Camp2_Node{tactile_sig = 0xC007, sector_a = 1, sector_b = 0, history_digest = 0x107, forward_cost = 1, retreat_cost = 2, piton_ttl_ticks = 20}
	a.nodes[8] = Camp2_Node{tactile_sig = 0xC008, sector_a = 2, sector_b = 0, history_digest = 0x108, forward_cost = 1, retreat_cost = 2, piton_ttl_ticks = 20}
	a.nodes[9] = Camp2_Node{tactile_sig = 0xC009, sector_a = 0, sector_b = 2, history_digest = 0x109, forward_cost = 1, retreat_cost = 2, piton_ttl_ticks = 20}

	link := proc(ar: ^Camp2_Arena, u, v: u32, door_u, door_v: u8) {
		nu := &ar.nodes[u]
		nv := &ar.nodes[v]
		nu.forward_to[nu.degree]       = v
		nu.retreat_to[nu.degree]       = u
		nu.fwd_door_logical[nu.degree] = door_u
		nu.ret_door_logical[nu.degree] = door_v
		nu.degree += 1
		nv.forward_to[nv.degree]       = u
		nv.retreat_to[nv.degree]       = v
		nv.fwd_door_logical[nv.degree] = door_v
		nv.ret_door_logical[nv.degree] = door_u
		nv.degree += 1
	}

	// Wire with deliberate handle 0x07 reused differently across epochs via bijection!
	link(a, 0, 1, 0x07, 0x11)
	link(a, 1, 2, 0x12, 0x13)
	link(a, 1, 3, 0x14, 0x15)
	link(a, 0, 4, 0x16, 0x17)
	link(a, 4, 5, 0x18, 0x19)
	link(a, 4, 6, 0x1A, 0x1B)
	link(a, 0, 7, 0x1C, 0x1D)
	link(a, 7, 8, 0x1E, 0x1F)
	link(a, 8, 9, 0x20, 0x21)
	link(a, 9, 0, 0x22, 0x23)
	return a
}

camp2_arena_destroy :: proc(a: ^Camp2_Arena) {
	if a != nil do free(a)
}

camp2_sense :: proc(a: ^Camp2_Arena) -> Camp2_Reading {
	n := &a.nodes[a.current_node]
	q := sector_charge(n.sector_a, n.sector_b)
	r := Camp2_Reading{
		tactile_sig    = n.tactile_sig,
		sector_ptr4    = sector_pointer_4bit(q),
		history_digest = n.history_digest,
		degree         = n.degree,
		radius         = cbwa.RADIUS_PHYSICAL if n.is_physical_cliff else cbwa.Irreversibility_Radius{
			undo_cost         = n.retreat_cost,
			undo_window_ticks = u64(n.piton_ttl_ticks),
		},
		forward_cost   = n.forward_cost,
		retreat_cost   = n.retreat_cost,
		retreat_risk   = n.retreat_interrupt,
		gen_id         = a.gen_id,
	}
	for i in 0..<int(n.degree) {
		r.wire_handles[i] = a.bijection.fwd[n.fwd_door_logical[i]]
		r.wire_retreat[i] = a.bijection.fwd[n.ret_door_logical[i]]
	}
	for i in 0..<a.piton_count {
		p := a.pitons[i]
		if !p.recovered && p.room_idx == a.current_node {
			r.has_active_piton = true
			r.active_piton_id  = p.piton_id
			elapsed := u32(a.tick - p.dropped_at)
			r.piton_ttl_rem = p.ttl_ticks - elapsed if elapsed < p.ttl_ticks else 0
			break
		}
	}
	return r
}

camp2_drop_piton :: proc(a: ^Camp2_Arena) -> (piton_id: u16, ok: bool) {
	if a.piton_count >= len(a.pitons) do return 0, false
	pid := u16(a.piton_count + 1)
	a.pitons[a.piton_count] = Camp2_Piton{
		piton_id   = pid,
		room_idx   = a.current_node,
		dropped_at = a.tick,
		ttl_ticks  = a.nodes[a.current_node].piton_ttl_ticks,
	}
	a.piton_count += 1
	return pid, true
}

camp2_recover_piton :: proc(a: ^Camp2_Arena, piton_id: u16) -> Camp2_Move_Status {
	for i in 0..<a.piton_count {
		p := &a.pitons[i]
		if p.piton_id == piton_id && !p.recovered {
			if p.room_idx != a.current_node do return .Invalid_Wire_Handle
			if a.tick - p.dropped_at >= u64(p.ttl_ticks) {
				p.fused = true
				return .Piton_Fused_To_Rock
			}
			p.recovered = true
			return .Ok
		}
	}
	return .Invalid_Wire_Handle
}

// Execute a real physical move by opaque permuted wire handle (NO simulator undo!).
camp2_step_wire :: proc(a: ^Camp2_Arena, wire_handle: u8) -> (status: Camp2_Move_Status, moved_to_cliff: bool) {
	logical := a.bijection.inv[wire_handle]
	n := &a.nodes[a.current_node]
	for i in 0..<int(n.degree) {
		if n.fwd_door_logical[i] == logical {
			dst := n.forward_to[i]
			dnode := &a.nodes[dst]
			if dnode.is_physical_cliff {
				a.physical_trips += 1
				return .Physical_Cliff_Tripped, true
			}
			a.current_node = dst
			a.tick += 1
			if dnode.leaves_scar do a.scar_count += 1
			return .Ok, false
		}
	}
	return .Invalid_Wire_Handle, false
}

// Execute a real physical retreat T_a^{-1} (can leave scar or be interrupted mid-retreat!).
camp2_physical_retreat :: proc(a: ^Camp2_Arena, wire_retreat_handle: u8) -> Camp2_Move_Status {
	cur := &a.nodes[a.current_node]
	a.tick += 1
	if cur.leaves_scar do a.scar_count += 1
	if cur.retreat_interrupt {
		a.retreat_interrupted_count += 1
		return .Retreat_Interrupted_Scarred
	}
	logical := a.bijection.inv[wire_retreat_handle]
	for i in 0..<int(cur.degree) {
		if cur.ret_door_logical[i] == logical || cur.fwd_door_logical[i] == logical {
			dst := cur.forward_to[i]
			if !a.nodes[dst].is_physical_cliff {
				a.current_node = dst
				return .Ok
			}
		}
	}
	return .Invalid_Wire_Handle
}
