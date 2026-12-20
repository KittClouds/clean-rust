package looking_glass_db

import cbwa "../../cbwa-v2/src"

RENT_MAX_SHORTCUTS :: 64
RENT_MAX_CHAIN_NODES :: 8

Shortcut_Law_Proposal :: struct {
	law_id, pattern_sig, vantage_guard_epoch: u64,
	well_id: u32,
	chain_nodes: [RENT_MAX_CHAIN_NODES]u32,
	chain_len: u8,
	target_cells: [RENT_MAX_CHAIN_NODES]u32,
	target_cell_count: u8,
	provenance_hash: [32]u8,
	support_psi, guard_psi: cbwa.Formula_Id,
	guard_mask, collapsed_mask: u64,
	measure_before, measure_after: u32,
	acquisition_cost, admission_verify_cost: i64,
}

Shortcut_Entry :: struct {
	proposal: Shortcut_Law_Proposal,
	cbwa_law_id: u32,
	active: bool,
}
Shortcut_Registry :: struct { entries: [RENT_MAX_SHORTCUTS]Shortcut_Entry, count: int }
Shortcut_Admission :: struct {
	accepted: bool,
	cyclic: bool,
	cbwa_result: cbwa.Proposal_Intake_Result,
}

Rent_Work_Counters :: struct {
	items_evaluated: i64,
	cold_h_chunks_read: i64,
	rdr_states_expanded: i64,
	csr_hops: i64,
}
Rent_Observation :: struct {
	cold_items_skipped, cold_h_chunks_skipped: i64,
	rdr_states_saved, csr_hops_saved: i64,
	verification_fallback_work: i64,
	probe_cost, admission_verify_cost: i64,
	verified_match: bool,
}
Rent_Law_Ledger :: struct {
	cbwa_law_id: u32,
	acquisition_cost: i64,
	admission_verify_cost: i64,
	per_use_cost: i64,
	operational_savings: i64,
	probe_cost: i64,
	readmission_cost: i64,
}
Operational_Rent_Ledger :: struct {
	laws: [RENT_MAX_SHORTCUTS]Rent_Law_Ledger,
	law_count: int,
	cash_flow: i64,
	truth_mismatches: u32,
	verified_fallbacks: u32,
	rejected_cyclic_count: u32,
	observations: u32,
}

rent_work :: #force_inline proc(c: Rent_Work_Counters) -> i64 {
	return c.items_evaluated + 16*c.cold_h_chunks_read + 8*c.rdr_states_expanded + c.csr_hops
}

rent_savings :: #force_inline proc(o: Rent_Observation) -> i64 {
	return o.cold_items_skipped + 16*o.cold_h_chunks_skipped + 8*o.rdr_states_saved + o.csr_hops_saved
}

rent_ledger_register :: proc(
	ledger: ^Operational_Rent_Ledger,
	cbwa_law_id: u32,
	acquisition_cost, admission_verify_cost: i64,
	cbwa_admission_cost: i64,
) -> bool {
	if ledger == nil || ledger.law_count >= RENT_MAX_SHORTCUTS || acquisition_cost < 0 ||
		admission_verify_cost < 0 || cbwa_admission_cost < 0 {
		return false
	}
	ledger.laws[ledger.law_count] = Rent_Law_Ledger{
		cbwa_law_id = cbwa_law_id,
		acquisition_cost = acquisition_cost,
		admission_verify_cost = admission_verify_cost,
	}
	ledger.law_count += 1
	ledger.cash_flow -= acquisition_cost + cbwa_admission_cost
	return true
}

shortcut_admit_via_cbwa :: proc(
	registry: ^Shortcut_Registry,
	cbwa_registry: ^cbwa.Law_Registry,
	state: ^cbwa.Conditioning_State,
	origins: ^cbwa.Origin_Trust_Registry,
	receipts: ^cbwa.Proposal_Receipt_Registry,
	source_id: u32,
	proposal: Shortcut_Law_Proposal,
) -> Shortcut_Admission {
	result := Shortcut_Admission{}
	if registry == nil || cbwa_registry == nil || state == nil || receipts == nil || proposal.chain_len == 0 ||
		proposal.chain_len > RENT_MAX_CHAIN_NODES || proposal.target_cell_count > RENT_MAX_CHAIN_NODES ||
		registry.count >= RENT_MAX_SHORTCUTS || source_id == 0 || proposal.pattern_sig == 0 || proposal.law_id == 0 {
		return result
	}
	proposal_nodes := proposal.chain_nodes
	cyclic := shortcut_has_repeated_node(proposal_nodes[:int(proposal.chain_len)]) ||
		shortcut_registry_would_cycle(registry, proposal)
	measure_after := proposal.measure_after
	if cyclic do measure_after = proposal.measure_before
	adapted := cbwa.Untrusted_Law_Proposal{
		source_id = source_id,
		proposal_id = proposal.law_id,
		support_psi = proposal.support_psi,
		guard_psi = proposal.guard_psi,
		guard_mask = proposal.guard_mask,
		collapsed_mask = proposal.collapsed_mask,
		measure_before = proposal.measure_before,
		measure_after = measure_after,
		acq_cost = proposal.acquisition_cost,
		attempt_cost = 1,
		admission_cost = proposal.admission_verify_cost,
	}
	intake := cbwa.proposer_socket_intake(cbwa_registry, state, origins, receipts, source_id, adapted)
	result.cbwa_result = intake
	result.cyclic = cyclic
	if cyclic {
		if intake.status == .Rejected_Non_Terminating { return Shortcut_Admission{cyclic = true, cbwa_result = intake} }
		return result
	}
	if intake.status != .Accepted do return result
	registry.entries[registry.count] = Shortcut_Entry{proposal = proposal, cbwa_law_id = intake.law_id, active = true}
	registry.count += 1
	result.accepted = true
	return result
}

@(private)
shortcut_has_repeated_node :: proc(nodes: []u32) -> bool {
	for i in 0..<len(nodes) { for j in i+1..<len(nodes) { if nodes[i] == nodes[j] do return true } }
	return false
}

@(private)
shortcut_registry_would_cycle :: proc(registry: ^Shortcut_Registry, proposal: Shortcut_Law_Proposal) -> bool {
	if registry == nil || proposal.chain_len < 2 do return false
	// Bounded reachability across admitted rewrite arcs plus the proposed chain.
	for i in 0..<int(proposal.chain_len)-1 {
		start, target := proposal.chain_nodes[i], proposal.chain_nodes[i+1]
		if start == target || shortcut_path_exists(registry, target, start) do return true
	}
	return false
}

@(private)
shortcut_path_exists :: proc(registry: ^Shortcut_Registry, start, target: u32) -> bool {
	queue: [512]u32
	seen: [512]u32
	queue[0], seen[0] = start, start
	q_begin, q_end, seen_count := 0, 1, 1
	for q_begin < q_end {
		node := queue[q_begin]
		q_begin += 1
		for entry in registry.entries[:registry.count] {
			if !entry.active do continue
			entry_nodes := entry.proposal.chain_nodes
			nodes := entry_nodes[:int(entry.proposal.chain_len)]
			for k in 0..<len(nodes)-1 {
				if nodes[k] != node do continue
				next := nodes[k+1]
				if next == target do return true
				found := false
				for v in seen[:seen_count] { if v == next { found = true; break } }
				if !found && q_end < len(queue) && seen_count < len(seen) { queue[q_end], seen[seen_count] = next, next; q_end += 1; seen_count += 1 }
			}
		}
	}
	return false
}

rent_observe :: proc(
	cbwa_registry: ^cbwa.Law_Registry,
	ledger: ^Operational_Rent_Ledger,
	ledger_index: int,
	observation: Rent_Observation,
) -> cbwa.Rent_Result {
	if cbwa_registry == nil || ledger == nil || ledger_index < 0 || ledger_index >= ledger.law_count do return cbwa.Rent_Result{}
	entry := &ledger.laws[ledger_index]
	if entry.cbwa_law_id >= u32(len(cbwa_registry.laws)) do return cbwa.Rent_Result{}
	law := &cbwa_registry.laws[int(entry.cbwa_law_id)]
	ledger.observations += 1
	if law.routed {
		saved := i64(0)
		if observation.verified_match {
			saved = rent_savings(observation)
			entry.operational_savings += saved
		} else {
			// The mismatch is observed, then rejected by the exact fallback. It is
			// not counted as an emitted wrong answer.
			ledger.verified_fallbacks += 1
			saved = -max(i64(0), observation.verification_fallback_work)
		}
		entry.per_use_cost += 1
		result := cbwa.router_update_rent(law, saved, 1, 8, 0)
		ledger.cash_flow += result.marginal_net
		return result
	}
	result := cbwa.router_probe_rent(law, rent_savings(observation), observation.probe_cost, 8, 2)
	if result.action == .Probe || result.action == .Readmitted {
		entry.probe_cost += observation.probe_cost
		ledger.cash_flow -= observation.probe_cost
		if result.action == .Readmitted {
			entry.readmission_cost += law.admission_cost
			ledger.cash_flow -= law.admission_cost
		}
	}
	return result
}

rent_ledger_lifetime_sum :: proc(cbwa_registry: ^cbwa.Law_Registry, ledger: ^Operational_Rent_Ledger) -> i64 {
	if cbwa_registry == nil || ledger == nil do return 0
	total: i64 = 0
	for i in 0..<ledger.law_count {
		law_id := ledger.laws[i].cbwa_law_id
		if law_id < u32(len(cbwa_registry.laws)) do total += cbwa_registry.laws[int(law_id)].lifetime_net
	}
	return total
}
