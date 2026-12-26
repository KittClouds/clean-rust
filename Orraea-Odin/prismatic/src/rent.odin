package prismatic

// Dispatch by measured size limits (receipts/TOURNAMENT-*.json).

plan_method :: proc "contextless" (dim, probes: int) -> Method {
	if dim <= SWEEP_DIM && 1 << uint(dim) <= 1 << uint((probes + 1) >> 1) + 256 { return .SWEEP }
	if probes <= 2 * MEET_HALF { return .MEET }
	return .SWEEP if dim <= SWEEP_DIM else .GREEDY
}

// Fault patterns or states, whichever is fewer. Falls back to the other route when the first does not fit.
decide_with_faults :: proc "contextless" (o: ^Observer, q: u64, k: int, s: ^Fault_Scratch, budget: int) -> Verdict {
	r, live := observer_rank(o), 0
	for x in o.obs[:o.count] { if x.state == .LIVE { live += 1 } }
	patterns := 1
	for _ in 1..<k { patterns *= live }
	by_state := r <= 24 && 1 << uint(r) < 4 * patterns + 64
	v := aegis_decide_states(o, q, k, budget) if by_state else aegis_decide(o, q, k, s, budget)
	if v.outcome != .CAPACITY_EXCEEDED && v.outcome != .BUDGET_EXHAUSTED && v.outcome != .UNSUPPORTED { return v }
	return aegis_decide(o, q, k, s, budget) if by_state else aegis_decide_states(o, q, k, budget)
}
