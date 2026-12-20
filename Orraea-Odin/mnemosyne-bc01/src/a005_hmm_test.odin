package mnemosyne_bc01

import "core:testing"
import "core:mem"

@(private)
a005_test_transition :: proc(k: int, dst: ^[MAX_HMM_STATES][MAX_HMM_STATES]u64) {
	for i in 0..<k {
		remaining := HMM_PROB_SCALE/4
		base := remaining/u64(k-1)
		rest := remaining%u64(k-1)
		dst[i][i] = HMM_PROB_SCALE*3/4
		for j in 0..<k {
			if j == i do continue
			dst[i][j] = base
			if rest > 0 { dst[i][j] += 1; rest -= 1 }
		}
	}
}

@(test)
test_a005_hmm_interval_k16_long_stream_sound_and_bounded :: proc(t: ^testing.T) {
	ks := [4]int{2, 4, 8, 16}
	for k in ks {
		prior: [MAX_HMM_STATES]u64
		for i in 0..<k do prior[i] = HMM_PROB_SCALE/u64(k)
		state: HMM_Interval_State
		if !testing.expect(t, hmm_init(&state, prior[:k]) == .None, "K-state prior is an exact Q40 simplex") do return
		transition: [MAX_HMM_STATES][MAX_HMM_STATES]u64
		a005_test_transition(k, &transition)
		if !testing.expect(t, hmm_transition_valid(k, transition[:k]) , "transition rows are exact Q40 simplexes") do return
		oracle: [MAX_HMM_STATES]f64
		for i in 0..<k do oracle[i] = 1.0/f64(k)
		max_width: u64 = 0
		for step in 0..<1000 {
			likes: [MAX_HMM_STATES]u64
			favored := step%k
			for j in 0..<k {
				likes[j] = 1
				if j == favored do likes[j] = 100
			}
			if !testing.expect(t, hmm_interval_step(&state, transition[:k], likes[:k]) == .None, "bounded HMM forward step completes") do return
			next: [MAX_HMM_STATES]f64
			mass: f64 = 0
			for j in 0..<k {
				for i in 0..<k {
					next[j] += oracle[i]*f64(transition[i][j])/f64(HMM_PROB_SCALE)
				}
				next[j] *= f64(likes[j])
				mass += next[j]
			}
			for j in 0..<k do oracle[j] = next[j]/mass
			for j in 0..<k {
				result := hmm_predictive_state(&state, j)
				lo := f64(result.probability.lower_q40)/f64(HMM_PROB_SCALE)
				hi := f64(result.probability.upper_q40)/f64(HMM_PROB_SCALE)
				if !testing.expect(t, result.error == .None && lo <= oracle[j]+1e-12 && oracle[j] <= hi+1e-12, "floating oracle remains inside outward HMM interval") do return
				width := result.probability.upper_q40-result.probability.lower_q40
				if width > max_width do max_width = width
			}
		}
		if !testing.expect(t, f64(max_width)/f64(HMM_PROB_SCALE) < 1e-9, "1000-step posterior interval stays below 1e-9") do return
	}
}

@(test)
test_a005_hmm_safe_subset_decision_and_invalid_inputs :: proc(t: ^testing.T) {
	prior := [4]u64{HMM_PROB_SCALE/4, HMM_PROB_SCALE/4, HMM_PROB_SCALE/4, HMM_PROB_SCALE/4}
	state: HMM_Interval_State
	_ = hmm_init(&state, prior[:])
	lo := hmm_decide_safe_subset(&state, 0b0011, HMM_PROB_SCALE/2)
	hi := hmm_decide_safe_subset(&state, 0b0111, HMM_PROB_SCALE*3/4)
	bad := hmm_decide_safe_subset(&state, 0b0001, HMM_PROB_SCALE/2)
	zero_prior := [2]u64{0, 0}
	bad_init: HMM_Interval_State
	ambiguous_state: HMM_Interval_State
	ambiguous_state.k=2
	ambiguous_state.alpha_hi[0],ambiguous_state.alpha_hi[1]=1,1
	ambiguous := hmm_decide_safe_subset(&ambiguous_state,0b01,HMM_PROB_SCALE/2)
	testing.expect(t, lo.error == .None && lo.decision == .Viable && lo.probability.lower_q40 == HMM_PROB_SCALE/2, "safe subset at exact threshold is viable")
	testing.expect(t, hi.error == .None && hi.decision == .Viable, "safe subset above threshold is viable")
	testing.expect(t, bad.error == .None && bad.decision == .Non_Viable, "safe subset below threshold is non-viable")
	testing.expect(t, ambiguous.error == .None && ambiguous.decision == .Ambiguous_Reconstitute && ambiguous.probability.lower_q40 == 0 && ambiguous.probability.upper_q40 == HMM_PROB_SCALE,
		"zero lower mass returns a full uncertainty interval and requests reconstitution")
	testing.expect(t, hmm_init(&bad_init, zero_prior[:]) == .Invalid_Prior, "zero prior mass is refused")
}

@(test)
test_a005_hmm_warm_forward_and_readout_allocate_zero :: proc(t: ^testing.T) {
	k :: 4
	prior := [4]u64{HMM_PROB_SCALE/4,HMM_PROB_SCALE/4,HMM_PROB_SCALE/4,HMM_PROB_SCALE/4}
	transition: [MAX_HMM_STATES][MAX_HMM_STATES]u64
	a005_test_transition(k,&transition)
	state: HMM_Interval_State
	if !testing.expect(t,hmm_init(&state,prior[:])==.None,"tracked HMM state initializes") do return
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_allocator := context.allocator
	context.allocator=mem.tracking_allocator(&track)
	ok := true
	for _ in 0..<1000 {
		like := [4]u64{1,2,3,1}
		if hmm_interval_step(&state,transition[:],like[:]) != .None { ok=false; break }
		_ = hmm_decide_safe_subset(&state,0b0011,HMM_PROB_SCALE/2)
	}
	context.allocator=old_allocator
	testing.expect(t,ok && track.total_memory_allocated==0 && len(track.allocation_map)==0,"1000 warm HMM forward/readout steps allocate zero bytes")
}
