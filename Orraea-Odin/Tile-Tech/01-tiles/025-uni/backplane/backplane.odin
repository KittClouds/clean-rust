package uni_backplane

// Uni Omega Backplane — Strict Two-Phase Deterministic Tick + Immutable Mother Anchor
// Mother is NOT a tile. Sibling tiles NEVER import each other; only Backplane wires them over Omega_Seam_Frame_64!

import bus "../uni_bus"
import w0 "../tile_w0_spine"
import w1 "../tile_w1_brood"
import w2 "../tile_w2_jester"
import w3 "../tile_w3_child"

Uni_Golden_Ledger :: struct {
	cost_billed: [5]u64,
	calls:       [5]u64,
	alerts:      [5]u64,
}

Uni_Organism :: struct {
	mother:              bus.Mother_Constitutional_State,
	mother_sha_pre:      [32]u8,
	mother_sha_post:     [32]u8,
	tile_authority_mask: u16,
	warp_gen:            u32,
	total_cost:          u64,
	ticks:               u32,
	ledger:              Uni_Golden_Ledger,
	// Isolated Omega Tiles
	t_spine:             w0.W0_Spine_State,
	t_brood:             w1.W1_Brood_State,
	t_jester:            w2.W2_Jester_State,
	t_child:             w3.W3_Child_State,
}

uni_init :: proc(
	mother: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	mem_cap: u8,
	seed: u64,
	auth_mask: u16 = bus.UNI_MASK_DEFAULT,
) -> Uni_Organism {
	org: Uni_Organism
	org.mother = mother^
	org.mother_sha_pre = bus.uni_mother_sha256(&org.mother)
	org.tile_authority_mask = auth_mask
	org.t_child = w3.w3_init(cap)
	org.t_brood = w1.w1_init(cap.bias_packed, cap.lineage_tag)
	org.t_jester = w2.w2_init(u32(cap.lineage_tag & 0xFFFF_FFFF))
	org.t_spine = w0.w0_init(cap.bias_packed, cap.skill_slots, cap.skill_cnt, mem_cap, seed)
	return org
}

// Strict Two-Phase Deterministic Tick (Hazard 2 Proof):
//   Phase 1 (Sense & Warp): build immutable Omega_Seam_Frame_64 broadcast snapshot.
//   Phase 2 (Propose & Commit): collect proposals in FIXED order (W3 -> W1 -> W2 -> W0), commit & bill ledger.
uni_step :: proc(org: ^Uni_Organism, tick: u32, obs: ^bus.Uni_Obs, last_contested: bool) -> bus.Uni_Cmd {
	org.ticks = tick

	// ── PHASE 1: Sense & Warp (immutable snapshot) ──
	sig_contrad := u32(1 if last_contested else 0)
	sig_mem     := u32(org.t_spine.mem_used)
	sig_yield   := u32(org.t_spine.wait_streak)
	sig_rev     := u32(1 if obs.rev_blocked else 0)
	sig_word    := (sig_contrad & 0xFF) | ((sig_mem & 0xFF) << 8) | ((sig_yield & 0xFF) << 16) | ((sig_rev & 0xFF) << 24)
	frame_flags := (u32(1) if obs.is_exit_here else 0) |
		(u32(2) if obs.is_exit_open else 0) |
		(u32(4) if obs.is_unrewarded else 0) |
		(u32(8) if obs.has_piton else 0) |
		(u32(16) if last_contested else 0)
	frame := bus.Omega_Seam_Frame_64{
		tick        = tick,
		warp_gen    = org.warp_gen,
		obs_key     = org.t_spine.last_obs_key,
		signal_word = sig_word,
		mask_bits   = org.tile_authority_mask,
		obs_tag     = obs.obs_tag,
		ledger_cost = u32(org.total_cost & 0xFFFF_FFFF),
		last_cost   = obs.last_step_cost,
		last_delta  = obs.last_delta_tag,
		flags       = frame_flags,
	}

	// Baseline defaults if a tile is silenced via tile_authority_mask (physical ablation!)
	eff_bias    := org.mother.mother_baseline_th
	eff_skills  := [4]u8{0, 0, 0, 0}
	eff_cnt     := u8(0)
	eff_faculty := u16(0)

	// ── PHASE 2: Propose & Commit in fixed audited order (W3 -> W1 -> W2 -> W0) ──
	// 1. Tile Omega-3 (Childhood Vault)
	if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0 {
		p3 := w3.w3_propose(&org.t_child, &frame)
		org.ledger.calls[3] += 1
		org.ledger.cost_billed[3] += u64(p3.cost_billed)
		if (p3.flags & bus.UNI_PROP_HAS_CAPS) != 0 {
			eff_bias    = p3.bias_packed
			eff_skills  = p3.skill_slots
			eff_cnt     = p3.skill_cnt
			eff_faculty = p3.faculty_flags
		}
	}

	// 2. Tile Omega-1 (Broodmother Regulatory)
	if (org.tile_authority_mask & bus.UNI_MASK_W1_BROOD) != 0 {
		p1 := w1.w1_propose(&org.t_brood, &frame, eff_bias)
		org.ledger.calls[1] += 1
		org.ledger.cost_billed[1] += u64(p1.cost_billed)
		if (p1.flags & bus.UNI_PROP_HAS_BIAS) != 0 {
			eff_bias = p1.bias_packed
		}
	} else {
		eff_bias = org.mother.mother_baseline_th // Ablating W1 severs inherited/modulated knob bias!
	}

	// 3. Tile Omega-2 (Jester Court & Shock Echo)
	if (org.tile_authority_mask & bus.UNI_MASK_W2_JESTER) != 0 {
		p2 := w2.w2_propose(&org.t_jester, &frame)
		org.ledger.calls[2] += 1
		org.ledger.cost_billed[2] += u64(p2.cost_billed)
		if (p2.flags & bus.UNI_PROP_SEED_ALERT) != 0 {
			org.ledger.alerts[2] += 1
		}
	}

	// 4. Tile Omega-0 (Spine & Embodiment)
	cmd := bus.Uni_Cmd{kind = .Wait_Still, port = 0}
	if (org.tile_authority_mask & bus.UNI_MASK_W0_SPINE) != 0 {
		p0 := w0.w0_propose(&org.t_spine, &frame, obs, eff_bias, eff_skills, eff_cnt, eff_faculty, last_contested)
		org.ledger.calls[0] += 1
		org.ledger.cost_billed[0] += u64(p0.cost_billed)
		if (p0.flags & bus.UNI_PROP_HAS_CMD) != 0 {
			cmd = bus.Uni_Cmd{kind = bus.Uni_Action(p0.action_kind), port = p0.port}
		}
		if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0 {
			w3.w3_commit_feedback(&org.t_child, p0.skill_push, (p0.flags & bus.UNI_PROP_INC_MOLT) != 0)
		}
	} else {
		org.t_spine.stillness_ticks += 1
		if (org.tile_authority_mask & bus.UNI_MASK_W3_CHILD) != 0 {
			w3.w3_commit_feedback(&org.t_child, 0, false)
		}
	}
	return cmd
}

uni_verify_mother :: proc(org: ^Uni_Organism) -> bool {
	org.mother_sha_post = bus.uni_mother_sha256(&org.mother)
	return org.mother_sha_pre == org.mother_sha_post
}
