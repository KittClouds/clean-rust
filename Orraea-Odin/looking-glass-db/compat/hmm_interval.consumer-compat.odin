// Consumer-only syntax compatibility copy of mnemosyne-bc01/src/hmm_interval.odin; frozen source remains hash-pinned.
package mnemosyne_bc01

import "core:math/bits"

MAX_HMM_STATES :: 16
HMM_TARGET_BITS :: 48
HMM_PROB_SCALE :: u64(1) << 40
HMM_MAX_LIKELIHOOD :: u64(1) << 20

HMM_Error :: enum u8 {
	None,
	Invalid_K,
	Invalid_Prior,
	Invalid_Transition,
	Invalid_Likelihood,
	Mass_Collapsed,
	Scale_Overflow,
}

HMM_Decision :: enum u8 {
	Viable,
	Non_Viable,
	Ambiguous_Reconstitute,
	Invalid,
}

HMM_Interval_State :: struct {
	k:                 u32,
	binary_scale_exp:  i64,
	alpha_lo:          [MAX_HMM_STATES]u64,
	alpha_hi:          [MAX_HMM_STATES]u64,
}

HMM_Probability_Interval :: struct {
	lower_q40: u64,
	upper_q40: u64,
}

HMM_Readout :: struct {
	probability: HMM_Probability_Interval,
	decision:   HMM_Decision,
	error:      HMM_Error,
}

hmm_bit_length_u128 :: #force_inline proc(x: u128) -> int {
	if x == 0 do return 0
	hi := u64(x >> 64)
	if hi != 0 do return 64 + 64-int(bits.count_leading_zeros(hi))
	return 64-int(bits.count_leading_zeros(u64(x)))
}

hmm_init :: proc(st: ^HMM_Interval_State, prior_q40: []u64) -> HMM_Error {
	if st == nil || len(prior_q40) < 2 || len(prior_q40) > MAX_HMM_STATES do return .Invalid_K
	sum: u128 = 0
	for i in 0..<len(prior_q40) {
		if prior_q40[i] > HMM_PROB_SCALE do return .Invalid_Prior
		sum += u128(prior_q40[i])
	}
	if sum != u128(HMM_PROB_SCALE) do return .Invalid_Prior
	st^ = {}
	st.k = u32(len(prior_q40))
	for i in 0..<len(prior_q40) {
		st.alpha_lo[i] = prior_q40[i]
		st.alpha_hi[i] = prior_q40[i]
	}
	return .None
}

hmm_transition_valid :: proc(k: int, t_q40: [][MAX_HMM_STATES]u64) -> bool {
	if k < 2 || k > MAX_HMM_STATES || len(t_q40) < k do return false
	for i in 0..<k {
		sum: u128 = 0
		for j in 0..<k {
			if t_q40[i][j] > HMM_PROB_SCALE do return false
			sum += u128(t_q40[i][j])
		}
		if sum != u128(HMM_PROB_SCALE) do return false
	}
	return true
}

// The positive unnormalized forward map is monotone. Each destination lower
// sum rounds down, each upper sum rounds up, and one common binary rescale is
// applied to every state. A common factor cancels at normalized readout.
hmm_interval_step :: proc(
	st:     ^HMM_Interval_State,
	t_q40:  [][MAX_HMM_STATES]u64,
	like:   []u64,
) -> HMM_Error {
	if st == nil || st.k < 2 || st.k > MAX_HMM_STATES do return .Invalid_K
	k := int(st.k)
	if len(like) < k || !hmm_transition_valid(k, t_q40) do return .Invalid_Transition

	nlo, nhi: [MAX_HMM_STATES]u128
	max_hi: u128 = 0
	for j in 0..<k {
		if like[j] == 0 || like[j] > HMM_MAX_LIKELIHOOD do return .Invalid_Likelihood
		s_lo, s_hi: u128
		for i in 0..<k {
			s_lo += u128(st.alpha_lo[i])*u128(t_q40[i][j])
			s_hi += u128(st.alpha_hi[i])*u128(t_q40[i][j])
		}
		mlo := s_lo/u128(HMM_PROB_SCALE)
		mhi := (s_hi+u128(HMM_PROB_SCALE)-1)/u128(HMM_PROB_SCALE)
		nlo[j] = mlo*u128(like[j])
		nhi[j] = mhi*u128(like[j])
		if nhi[j] > max_hi do max_hi = nhi[j]
	}
	if max_hi == 0 do return .Mass_Collapsed

	bit_len := hmm_bit_length_u128(max_hi)
	shift: int = 0
	if bit_len > HMM_TARGET_BITS { shift = bit_len-HMM_TARGET_BITS }
	new_exp := st.binary_scale_exp-40+i64(shift)
	if bit_len < HMM_TARGET_BITS { new_exp = st.binary_scale_exp-40-i64(HMM_TARGET_BITS-bit_len) }
	if (new_exp > st.binary_scale_exp && st.binary_scale_exp > 0 && new_exp < 0) || (new_exp < st.binary_scale_exp && st.binary_scale_exp < 0 && new_exp > 0) { return .Scale_Overflow }

	if shift > 0 {
		mask := (u128(1)<<uint(shift))-1
		for j in 0..<k {
			st.alpha_lo[j] = u64(nlo[j]>>uint(shift))
			st.alpha_hi[j] = u64((nhi[j]+mask)>>uint(shift))
		}
	} else if bit_len < HMM_TARGET_BITS {
		left := uint(HMM_TARGET_BITS-bit_len)
		for j in 0..<k {
			st.alpha_lo[j] = u64(nlo[j]<<left)
			st.alpha_hi[j] = u64(nhi[j]<<left)
		}
	} else {
		for j in 0..<k {
			st.alpha_lo[j] = u64(nlo[j])
			st.alpha_hi[j] = u64(nhi[j])
		}
	}
	st.binary_scale_exp = new_exp
	return .None
}

hmm_decide_safe_subset :: proc(st: ^HMM_Interval_State, safe_mask: u16, threshold_q40: u64) -> HMM_Readout {
	result := HMM_Readout{decision=.Invalid, error=.Invalid_K}
	if st == nil || st.k < 2 || st.k > MAX_HMM_STATES || threshold_q40 > HMM_PROB_SCALE do return result
	safe_lo, safe_hi, unsafe_lo, unsafe_hi: u128
	for i in 0..<int(st.k) {
		bit := (safe_mask & (u16(1)<<uint(i))) != 0
		if bit {
			safe_lo += u128(st.alpha_lo[i])
			safe_hi += u128(st.alpha_hi[i])
		} else {
			unsafe_lo += u128(st.alpha_lo[i])
			unsafe_hi += u128(st.alpha_hi[i])
		}
	}
	all_hi := safe_hi+unsafe_hi
	if all_hi == 0 { result.error=.Mass_Collapsed; return result }
	den_lo := safe_lo+unsafe_hi
	den_hi := safe_hi+unsafe_lo
	if den_lo == 0 || den_hi == 0 { result.error=.Mass_Collapsed; return result }
	lo := safe_lo*u128(HMM_PROB_SCALE)/den_lo
	hi_num := safe_hi*u128(HMM_PROB_SCALE)
	hi := (hi_num+den_hi-1)/den_hi
	if hi > u128(HMM_PROB_SCALE) do hi = u128(HMM_PROB_SCALE)
	result.probability = HMM_Probability_Interval{u64(lo),u64(hi)}
	result.error = .None
	if lo >= u128(threshold_q40) { result.decision=.Viable }
	else if hi < u128(threshold_q40) { result.decision=.Non_Viable }
	else { result.decision=.Ambiguous_Reconstitute }
	return result
}

hmm_predictive_state :: proc(st: ^HMM_Interval_State, state: int) -> HMM_Readout {
	if st == nil || state < 0 || state >= int(st.k) do return HMM_Readout{decision=.Invalid,error=.Invalid_K}
	mask := u16(1)<<uint(state)
	return hmm_decide_safe_subset(st, mask, 0)
}
