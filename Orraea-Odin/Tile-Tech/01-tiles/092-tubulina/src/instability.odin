package tb

import "core:math/bits"

// Growth and collapse of the plus end. Credit from outside grows the tip and its GTP cap; without credit the cap wears
// off, and a tip without a cap shrinks until an island of old GTP or new credit stops it.

TIP_MAX :: 63
TIP_MIN :: 2
CAP_MAX :: 15

Mode :: enum u8 {
	GROWING     = 0,
	RESCUED     = 1,
	CATASTROPHE = 2,
}

Tip :: struct {
	gtp_islands: u64, // bit z: an island at height z
	tip_len:     u8,
	gtp_cap:     u8,
	mode:        Mode,
	rescued:     bool, // this step ended a collapse
}

Command :: struct {
	credit:             i8, // 1 grow, 0 nothing came, -1 contested
	plant_island:       bool,
	force_catastrophe:  bool,
	deploy_tau_quiesce: bool,
}

tip_init :: proc "contextless" () -> Tip {
	return {tip_len = TIP_MIN, gtp_cap = 6}
}

dynamic_instability_step :: proc "contextless" (t: ^Tip, c: Command) {
	t.rescued = false
	if c.force_catastrophe {
		t.gtp_cap, t.mode = 0, .CATASTROPHE
		return
	}
	if t.mode != .CATASTROPHE {
		if c.credit > 0 {
			t.tip_len = min(t.tip_len + 2, TIP_MAX)
			t.gtp_cap = min(t.gtp_cap + 3, CAP_MAX)
			t.mode = .GROWING
			if c.plant_island { t.gtp_islands |= 1 << t.tip_len }
			return
		}
		loss := u8(3) if c.credit < 0 else 1
		t.gtp_cap -= min(loss, t.gtp_cap)
		if t.gtp_cap == 0 { t.mode = .CATASTROPHE }
		return
	}
	if c.credit > 0 { // new credit arrives while the tip shrinks: cap it where it is
		t.mode, t.gtp_cap, t.rescued = .GROWING, 6, true
		return
	}
	new_len := max(t.tip_len, TIP_MIN + 6) - 6
	reach := (u64(2) << t.tip_len - 1) &~ (u64(1) << new_len - 1) // heights new_len to tip_len
	if hit := t.gtp_islands & reach; hit != 0 {
		new_len = u8(63 - bits.count_leading_zeros(hit))
		t.gtp_islands &~= 1 << new_len
		t.mode, t.gtp_cap, t.rescued = .RESCUED, 6, true
	}
	t.tip_len = new_len
}

// Values as in axon_tile, repeated here so that nothing is imported.
Axon_Op_Kind :: enum u8 {
	DATA    = 0,
	GRAFT   = 1,
	DETACH  = 2,
	QUIESCE = 3,
	WAKE    = 4,
	FENCE   = 5,
}

Belnap :: enum u8 {
	UNKNOWN   = 0,
	TRUE      = 1,
	FALSE     = 2,
	CONTESTED = 3,
}

// DETACH always collapses the tip. QUIESCE and FENCE set out Tau and move no credit. DATA, GRAFT and WAKE give credit
// when the evidence is TRUE, take it when it is CONTESTED and do nothing otherwise; GRAFT with TRUE leaves an island.
axon_event_to_tubulin_cmd :: proc "contextless" (op: Axon_Op_Kind, belnap: Belnap) -> Command {
	switch op {
	case .DETACH:         return {force_catastrophe = true}
	case .QUIESCE, .FENCE: return {deploy_tau_quiesce = true}
	case .DATA, .GRAFT, .WAKE:
		#partial switch belnap {
		case .TRUE:      return {credit = 1, plant_island = op == .GRAFT}
		case .CONTESTED: return {credit = -1}
		}
	}
	return {}
}
