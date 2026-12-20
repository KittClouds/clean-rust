package chiasma_core

Transition_Error :: enum u8 {
	None,
	Length_Mismatch,
	Non_Finite,
	Edit_Out_Of_Range,
	Edits_Unsorted,
	Edit_Incomplete,
	Before_Mismatch,
	After_Mismatch,
	Scratch_Too_Small,
}

Sparse_Edit :: struct {
	index:  u32,
	before: u32,
	after:  u32,
}

// Fields are values, not pointers into mutable producer storage. Callers obtain this type
// only through certify_producer_receipt and must revalidate the epochs at the Eye_Bus seam.
Certified_Transition :: struct {
	mutation_count: u32,
	before_root:    u64,
	after_root:     u64,
	receipt_root:   u64,
}

finite_f32_bits :: proc "contextless" (raw: u32) -> bool {
	return ((raw >> 23) & 0xff) != 0xff
}

fnv_step :: proc "contextless" (hash: u64, value: u32) -> u64 {
	h := hash
	for shift in 0 ..< 4 {
		b := u64((value >> u64(shift*8)) & 0xff)
		h = h*0x0000_0100_0000_01b3 + b
	}
	return h
}

certify_producer_receipt :: proc "contextless" (
	before, after: []u32,
	edits: []Sparse_Edit,
) -> (Certified_Transition, Transition_Error) {
	if len(before) != len(after) {
		return {}, .Length_Mismatch
	}
	edit_pos := 0
	previous := -1
	count := u32(0)
	before_root := u64(0xcbf2_9ce4_8422_2325)
	after_root := u64(0xcbf2_9ce4_8422_2325)
	for i := 0; i < len(before); i += 1 {
		if !finite_f32_bits(before[i]) || !finite_f32_bits(after[i]) {
			return {}, .Non_Finite
		}
		has_edit := false
		if edit_pos < len(edits) {
			index := int(edits[edit_pos].index)
			if index >= len(before) {
				return {}, .Edit_Out_Of_Range
			}
			if index < i {
				if index <= previous {
					return {}, .Edits_Unsorted
				}
				return {}, .Edit_Incomplete
			}
			if index == i {
				if index <= previous {
					return {}, .Edits_Unsorted
				}
				has_edit = true
				previous = index
			}
		}
		changed := before[i] != after[i]
		if changed != has_edit {
			return {}, .Edit_Incomplete
		}
		if has_edit {
			edit := edits[edit_pos]
			if edit.before != before[i] {
				return {}, .Before_Mismatch
			}
			if edit.after != after[i] {
				return {}, .After_Mismatch
			}
			count += 1
			edit_pos += 1
		}
		before_root = fnv_step(before_root, before[i])
		after_root = fnv_step(after_root, after[i])
	}
	if edit_pos != len(edits) {
		if int(edits[edit_pos].index) >= len(before) {
			return {}, .Edit_Out_Of_Range
		}
		if int(edits[edit_pos].index) <= previous {
			return {}, .Edits_Unsorted
		}
		return {}, .Edit_Incomplete
	}
	receipt_root := fnv_step(fnv_step(before_root, u32(after_root)), u32(after_root >> 32))
	receipt_root = fnv_step(receipt_root, count)
	return Certified_Transition{
		mutation_count = count,
		before_root = before_root,
		after_root = after_root,
		receipt_root = receipt_root,
	}, .None
}

// Validate the full edit list before the first store, so refusal leaves the caller's slice intact.
apply_sparse_in_place :: proc "contextless" (values: []u32, edits: []Sparse_Edit) -> Transition_Error {
	previous := -1
	for edit in edits {
		index := int(edit.index)
		if index >= len(values) {
			return .Edit_Out_Of_Range
		}
		if index <= previous {
			return .Edits_Unsorted
		}
		if values[index] != edit.before {
			return .Before_Mismatch
		}
		if !finite_f32_bits(edit.after) {
			return .Non_Finite
		}
		previous = index
	}
	for edit in edits {
		values[int(edit.index)] = edit.after
	}
	return .None
}

// Produces a sorted raw-bit delta into caller-owned scratch; signed zero is identity-bearing.
read_only_slice_delta :: proc "contextless" (
	before, after: []u32,
	scratch: []Sparse_Edit,
) -> (written: int, err: Transition_Error) {
	if len(before) != len(after) {
		return 0, .Length_Mismatch
	}
	count := 0
	for i := 0; i < len(before); i += 1 {
		if before[i] == after[i] {
			continue
		}
		if count >= len(scratch) {
			return 0, .Scratch_Too_Small
		}
		scratch[count] = Sparse_Edit{index = u32(i), before = before[i], after = after[i]}
		count += 1
	}
	return count, .None
}

