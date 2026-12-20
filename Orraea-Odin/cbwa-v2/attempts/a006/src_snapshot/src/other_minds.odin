package cbwa_v2

import "core:mem"

Other_Mind_Witness :: struct {
	witness_id:  u32,
	observer_id: u32,
	feature_bit: u8,
	value:       bool,
	event_id:    u32,
	generation:  u32,
}

Other_Mind_Ledger :: struct {
	witnesses: [dynamic]Other_Mind_Witness,
	allocator: mem.Allocator,
}

other_mind_ledger_init :: proc(allocator := context.allocator) -> Other_Mind_Ledger {
	return Other_Mind_Ledger{witnesses = make([dynamic]Other_Mind_Witness, 0, 32, allocator), allocator = allocator}
}

other_mind_ledger_destroy :: proc(ledger: ^Other_Mind_Ledger) {
	if ledger == nil do return
	delete(ledger.witnesses)
	ledger^ = {}
}

Minimal_Disclosure_Status :: enum u8 {
	Disclosed,
	Invalid_Event,
	Outside_Event_Read_Set,
	Generation_Mismatch,
	Duplicate_Conflict,
}

Minimal_Disclosure :: struct {
	status:        Minimal_Disclosure_Status,
	witness_id:    u32,
	observer_id:   u32,
	feature_bit:   u8,
	value:          bool,
}

// The caller can expose exactly one state bit, and only if the exposure event
// read it. The returned value contains no surrounding state assignment.
other_mind_disclose_minimal :: proc(
	ledger: ^Other_Mind_Ledger,
	events: []Cbwa_Event,
	observer_id: u32,
	event_id: u32,
	state_bits: u64,
	feature_bit: u8,
) -> Minimal_Disclosure {
	refused := Minimal_Disclosure{status = .Invalid_Event, witness_id = max(u32), observer_id = observer_id, feature_bit = feature_bit}
	if ledger == nil || observer_id == 0 || feature_bit >= 64 || event_id >= u32(len(events)) do return refused
	event := &events[event_id]
	bit := u64(1) << u64(feature_bit)
	if (event.r_mask & bit) == 0 do return Minimal_Disclosure{status = .Outside_Event_Read_Set, witness_id = max(u32), observer_id = observer_id, feature_bit = feature_bit}
	value := (state_bits & bit) != 0
	for prior in ledger.witnesses {
		if prior.observer_id == observer_id && prior.feature_bit == feature_bit && prior.event_id == event_id {
			if prior.generation != event.clock.history_generation do return Minimal_Disclosure{status = .Generation_Mismatch, witness_id = max(u32), observer_id = observer_id, feature_bit = feature_bit}
			if prior.value != value do return Minimal_Disclosure{status = .Duplicate_Conflict, witness_id = max(u32), observer_id = observer_id, feature_bit = feature_bit}
			return Minimal_Disclosure{status = .Disclosed, witness_id = prior.witness_id, observer_id = observer_id, feature_bit = feature_bit, value = value}
		}
	}
	witness_id := u32(len(ledger.witnesses))
	append(&ledger.witnesses, Other_Mind_Witness{
		witness_id = witness_id,
		observer_id = observer_id,
		feature_bit = feature_bit,
		value = value,
		event_id = event_id,
		generation = event.clock.history_generation,
	})
	return Minimal_Disclosure{status = .Disclosed, witness_id = witness_id, observer_id = observer_id, feature_bit = feature_bit, value = value}
}

Exposure_Summary :: struct {
	observer_id:              u32,
	disclosed_feature_mask:   u64,
	unique_feature_count:     u8,
	witness_count:             u32,
	state_bits_leak_upper_bound: u8,
}

other_mind_exposure_summary :: proc(ledger: ^Other_Mind_Ledger, observer_id: u32) -> Exposure_Summary {
	result := Exposure_Summary{observer_id = observer_id}
	if ledger == nil || observer_id == 0 do return result
	for witness in ledger.witnesses {
		if witness.observer_id != observer_id do continue
		result.disclosed_feature_mask |= u64(1) << u64(witness.feature_bit)
		result.witness_count += 1
	}
	for bit in 0..<64 do if (result.disclosed_feature_mask & (u64(1) << u64(bit))) != 0 do result.unique_feature_count += 1
	// Each distinct Boolean feature can leak at most one bit. This is a
	// representation-level upper bound, not an entropy estimate.
	result.state_bits_leak_upper_bound = result.unique_feature_count
	return result
}

Other_Mind_Claim :: struct {
	observer_id: u32,
	claim_id:    u64,
	feature_bit: u8,
	value:       bool,
	event_id:    u32,
}

Other_Mind_Claim_Status :: enum u8 {
	Invalid_Claim,
	Consistent_With_Cone,
	Contradicts_Causal_Cone,
	Outside_Causal_Cone,
	Generation_Mismatch,
}

Other_Mind_Claim_Check :: struct {
	status:            Other_Mind_Claim_Status,
	claim_id:          u64,
	contradicting_witness_id: u32,
	feature_bit:       u8,
}

@(private)
event_is_direct_parent :: proc(events: []Cbwa_Event, parent_id, child_id: u32) -> bool {
	if child_id >= u32(len(events)) do return false
	for parent in events[child_id].parents do if parent == parent_id do return true
	return false
}

// Depth-one epistemic cone: a witness is usable only at the same event or on
// one direct parent edge. No transitive or cross-generation knowledge is
// silently attributed to the observer.
other_mind_check_claim :: proc(
	events: []Cbwa_Event,
	ledger: ^Other_Mind_Ledger,
	claim: Other_Mind_Claim,
) -> Other_Mind_Claim_Check {
	refused := Other_Mind_Claim_Check{status = .Invalid_Claim, claim_id = claim.claim_id, contradicting_witness_id = max(u32), feature_bit = claim.feature_bit}
	if ledger == nil || claim.observer_id == 0 || claim.claim_id == 0 || claim.feature_bit >= 64 || claim.event_id >= u32(len(events)) do return refused
	claim_generation := events[claim.event_id].clock.history_generation
	found_support := false
	for witness in ledger.witnesses {
		if witness.observer_id != claim.observer_id || witness.feature_bit != claim.feature_bit do continue
		if witness.event_id >= u32(len(events)) || events[witness.event_id].clock.history_generation != witness.generation do continue
		if witness.generation != claim_generation {
			if witness.event_id == claim.event_id || event_is_direct_parent(events, witness.event_id, claim.event_id) {
				return Other_Mind_Claim_Check{status = .Generation_Mismatch, claim_id = claim.claim_id, contradicting_witness_id = witness.witness_id, feature_bit = claim.feature_bit}
			}
			continue
		}
		in_cone := witness.event_id == claim.event_id || event_is_direct_parent(events, witness.event_id, claim.event_id)
		if !in_cone do continue
		if witness.value != claim.value {
			return Other_Mind_Claim_Check{status = .Contradicts_Causal_Cone, claim_id = claim.claim_id, contradicting_witness_id = witness.witness_id, feature_bit = claim.feature_bit}
		}
		found_support = true
	}
	if found_support do return Other_Mind_Claim_Check{status = .Consistent_With_Cone, claim_id = claim.claim_id, contradicting_witness_id = max(u32), feature_bit = claim.feature_bit}
	return Other_Mind_Claim_Check{status = .Outside_Causal_Cone, claim_id = claim.claim_id, contradicting_witness_id = max(u32), feature_bit = claim.feature_bit}
}
