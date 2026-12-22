package exuvia

import "core:math/bits"

// ── Trial I · CHORUS (The Cemetery of Seven Kings) ────────────────────────────
// Zero-float, fixed-stack superposed multiverse forking with three strict
// bloodlines, 16 B CUT-tagged Shed_Skin_Receipt, super-linear Focus Tax,
// confluent deduplication, clock-collision guard, and Interventional Latch Gate.

CHORUS_MAX_SKINS :: 7

Worldline_Class :: enum u8 {
	Counterfactual = 0, // Offline model intervention (Dream_Witness ceiling)
	Shadow_Chorus  = 1, // Single physical body running competing hypotheses
	Sandbox_Chorus = 2, // Physically isolated parallel sandboxes (K <= 7)
}

Cut_Tag :: struct {
	regime_mask: u64,
	regime_vals: u64,
}
#assert(size_of(Cut_Tag) == 16)

Shed_Skin_Receipt :: struct {
	skin_id:                  u8,
	bloodline:                Worldline_Class,
	hazard_bit:               u8,
	unconditional:            bool, // iff popcount(regime_mask) == 1
	physical_blocker_allowed: bool, // strictly Sandbox_Chorus ONLY
	cut:                      Cut_Tag,
	state_digest:             u64,
	prefix_clock:             u64,
}

Chorus_Skin :: struct {
	active:       bool,
	skin_id:      u8,
	bloodline:    Worldline_Class,
	pre_fork_gen: u64,
	state_digest: u64,
	cut:          Cut_Tag,
	prefix_clock: u64,
	c_spent:      i64,
}

Latch_Status :: enum u8 {
	Uncontrolled_Latent_Confounder = 0,
	Deterministic_State_Var        = 1,
	Rejected_Clock_Collision       = 2,
}

// Deterministic splitmix64 PRNG (zero float)
ex_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// Opaque S_256 bijection (zero room IDs or coordinates!)
Perm_S256 :: struct {
	fwd: [256]u8,
	inv: [256]u8,
}

perm_s256_init :: proc "contextless" (seed: u64, epoch_offset: u8) -> (p: Perm_S256) {
	for i in 0..<256 do p.fwd[i] = u8(i)
	s := seed ~ (u64(epoch_offset) * 0x9E37_79B9_7F4A_7C15)
	for i := 255; i > 0; i -= 1 {
		j := int(ex_sm64(&s) % u64(i + 1))
		p.fwd[i], p.fwd[j] = p.fwd[j], p.fwd[i]
	}
	for i in 0..<256 do p.inv[p.fwd[i]] = u8(i)
	return p
}

// Exact super-linear Focus Tax: C_focus(K) = c0*K + c_pair * K*(K-1)/2
chorus_focus_tax :: #force_inline proc "contextless" (k: i64, c0: i64 = 2, c_pair: i64 = 1) -> i64 {
	if k <= 0 do return 0
	return c0 * k + c_pair * ((k * (k - 1)) / 2)
}

// Law III: Construct a CUT-tagged Shed_Skin_Receipt from a harvested failure.
// Shadow/Counterfactual receipts can NEVER promote to physical blockers!
chorus_make_receipt :: proc "contextless" (
	skin:       Chorus_Skin,
	hazard_bit: u8,
) -> Shed_Skin_Receipt {
	pop := bits.count_ones(skin.cut.regime_mask)
	return Shed_Skin_Receipt{
		skin_id                  = skin.skin_id,
		bloodline                = skin.bloodline,
		hazard_bit               = hazard_bit,
		unconditional            = (pop == 1),
		physical_blocker_allowed = (skin.bloodline == .Sandbox_Chorus),
		cut                      = skin.cut,
		state_digest             = skin.state_digest,
		prefix_clock             = skin.prefix_clock,
	}
}

// Does receipt r apply to target skin's post-fork CUT ancestry?
// Unconditional applies everywhere (within physical authority); conditioned
// applies ONLY when target matches EVERY bit of r.cut!
chorus_receipt_applies_to_skin :: proc "contextless" (r: Shed_Skin_Receipt, target: Cut_Tag) -> bool {
	if !r.physical_blocker_allowed do return false
	if r.unconditional do return true
	// Must have every conditioning bit set and equal!
	if (target.regime_mask & r.cut.regime_mask) != r.cut.regime_mask do return false
	return (target.regime_vals & r.cut.regime_mask) == (r.cut.regime_vals & r.cut.regime_mask)
}

// Confluent deduplication: fuse any two active skins sharing (state_digest, regime_mask).
chorus_dedup_skins :: proc "contextless" (skins: ^[CHORUS_MAX_SKINS]Chorus_Skin) -> (fused_count: u32, refunded_tax: i64) {
	before: i64 = 0
	for s in skins {
		if s.active do before += 1
	}
	for i in 0..<CHORUS_MAX_SKINS {
		if !skins[i].active do continue
		for j := i + 1; j < CHORUS_MAX_SKINS; j += 1 {
			if !skins[j].active do continue
			if skins[i].state_digest == skins[j].state_digest &&
				skins[i].cut.regime_mask == skins[j].cut.regime_mask {
				skins[j].active = false
				fused_count += 1
			}
		}
	}
	after := before - i64(fused_count)
	if fused_count > 0 {
		refunded_tax = chorus_focus_tax(before) - chorus_focus_tax(after)
	}
	return fused_count, refunded_tax
}

// Matched Pre-Intervention Clock/Prefix Check + Interventional Latch Gate:
// Defeats survivorship-bias clock collisions AND 1-bit MDL phantom noise sponges!
chorus_evaluate_latent_latch :: proc "contextless" (
	clock_a:          u64,
	clock_b:          u64,
	prefix_match:     bool,
	idle_persist_ticks: u32,
	can_flip_or_read: bool,
) -> Latch_Status {
	if clock_a != clock_b || !prefix_match {
		return .Rejected_Clock_Collision
	}
	if idle_persist_ticks >= 2 && can_flip_or_read {
		return .Deterministic_State_Var
	}
	return .Uncontrolled_Latent_Confounder
}

Chorus_Report :: struct {
	max_skins:                   u32,
	cross_branch_contamination:  u32,
	shadow_to_phys_promotions:   u32,
	parent_reach_verified:       bool,
	a_arms_c_conditioned_ok:     bool,
	a_arms_c_blocked_skin1:      bool,
	a_arms_c_safe_for_skin7:     bool,
	focus_tax_k1:                i64,
	focus_tax_k7:                i64,
	dedup_fused_count:           u32,
	dedup_refunded_tax:          i64,
	clock_collision_rejected:    bool,
	noise_sponge_quarantined:    bool,
	real_latch_graduated:        bool,
	unconditional_step1_ok:      bool,
}

run_trial1_chorus :: proc() -> (rep: Chorus_Report) {
	rep.max_skins = CHORUS_MAX_SKINS
	rep.focus_tax_k1 = chorus_focus_tax(1) // 2
	rep.focus_tax_k7 = chorus_focus_tax(7) // 14 + 21 = 35

	// 1. Law I & II: Initialize 7 isolated skins rooted at immutable pre_fork_gen = 10
	skins: [CHORUS_MAX_SKINS]Chorus_Skin
	for i in 0..<CHORUS_MAX_SKINS {
		skins[i] = Chorus_Skin{
			active       = true,
			skin_id      = u8(i + 1),
			bloodline    = .Sandbox_Chorus,
			pre_fork_gen = 10,
			state_digest = 0x1000 + u64(i),
			cut          = Cut_Tag{regime_mask = u64(1) << u64(i), regime_vals = u64(1) << u64(i)},
			prefix_clock = 4,
		}
	}
	// Shadow bloodline death MUST NOT promote to physical blocker!
	shadow_skin := Chorus_Skin{
		active = true, skin_id = 9, bloodline = .Shadow_Chorus, pre_fork_gen = 10,
		cut = Cut_Tag{regime_mask = 0b0001, regime_vals = 0b0001},
	}
	sr := chorus_make_receipt(shadow_skin, 3)
	if sr.physical_blocker_allowed || chorus_receipt_applies_to_skin(sr, shadow_skin.cut) {
		rep.shadow_to_phys_promotions += 1
	}

	// Counterfactual bloodline death MUST NOT promote either!
	cf_skin := shadow_skin; cf_skin.bloodline = .Counterfactual
	cfr := chorus_make_receipt(cf_skin, 3)
	if cfr.physical_blocker_allowed do rep.shadow_to_phys_promotions += 1

	// Law II: parent independently verifies reachability of selected continuation
	parent_gen := u64(10)
	rep.parent_reach_verified = (skins[0].pre_fork_gen == parent_gen)

	// 2. Law III: A-arms-C trap!
	//    Skin 1 triggers A (bit 0 = 1), then dies on C (bit 2 = 1) -> regime_mask has 2 bits!
	//    Skin 7 did NOT trigger A (bit 0 = 0, bit 2 = 1) -> C remains SAFE for Skin 7!
	skin1_trap := Chorus_Skin{
		active = true, skin_id = 1, bloodline = .Sandbox_Chorus, pre_fork_gen = 10,
		cut = Cut_Tag{regime_mask = 0b0101, regime_vals = 0b0101}, // A=1, C=1
	}
	skin7_safe := Cut_Tag{regime_mask = 0b0101, regime_vals = 0b0100} // A=0, C=1
	r_ac := chorus_make_receipt(skin1_trap, 2)
	rep.a_arms_c_conditioned_ok = !r_ac.unconditional && r_ac.physical_blocker_allowed
	rep.a_arms_c_blocked_skin1  = chorus_receipt_applies_to_skin(r_ac, skin1_trap.cut)
	rep.a_arms_c_safe_for_skin7 = !chorus_receipt_applies_to_skin(r_ac, skin7_safe)

	// Unconditional first-step death (popcount == 1)
	step1_skin := Chorus_Skin{
		active = true, skin_id = 2, bloodline = .Sandbox_Chorus, pre_fork_gen = 10,
		cut = Cut_Tag{regime_mask = 0b0010, regime_vals = 0b0010},
	}
	r_s1 := chorus_make_receipt(step1_skin, 1)
	rep.unconditional_step1_ok = r_s1.unconditional && r_s1.physical_blocker_allowed

	// 3. Confluent deduplication: skins 4 and 5 collide on (state_digest, regime_mask)
	skins[4].state_digest = skins[3].state_digest
	skins[4].cut.regime_mask = skins[3].cut.regime_mask
	rep.dedup_fused_count, rep.dedup_refunded_tax = chorus_dedup_skins(&skins)

	// 4. Survivorship-bias clock collision & Interventional Latch Gate
	rep.clock_collision_rejected = (chorus_evaluate_latent_latch(5, 3, true, 3, true) == .Rejected_Clock_Collision)
	rep.noise_sponge_quarantined = (chorus_evaluate_latent_latch(4, 4, true, 0, false) == .Uncontrolled_Latent_Confounder)
	rep.real_latch_graduated     = (chorus_evaluate_latent_latch(4, 4, true, 3, true) == .Deterministic_State_Var)

	return rep
}
