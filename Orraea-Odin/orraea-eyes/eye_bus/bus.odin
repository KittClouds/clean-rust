package eye_bus

import ar "../eye_arith"

EYE_MAX_CANDIDATES :: 64
EYE_MAX_WITNESSES  :: 64

Eye_Error :: enum u8 {
	None,
	Bad_Count,
	Bad_K,
	Bad_Binding,
	Bad_Interval,
	Empty_Intersection,
	Duplicate_Origin,
	Bad_Index,
}

Lane_Header :: struct {
	source_id:     u64,
	generation:    u64,
	scope_id:      u64,
	query_id:      u64,
	provenance_id: u64,
	k:             u8,
}

Candidate_Interval :: struct {
	candidate_id: u64,
	lower:        f64,
	upper:        f64,
}

Eye_Batch :: struct {
	header: Lane_Header,
	count:  u8,
	items:  [EYE_MAX_CANDIDATES]Candidate_Interval,
}

Cooperative_Result :: struct {
	error:     Eye_Error,
	certified: bool,
	count:     u8,
	items:     [EYE_MAX_CANDIDATES]Candidate_Interval,
}

// Track A is a bounded structure-of-arrays battlefield. Split arrays are four
// lanes wide, matching the specified small vector surface.
Battle_Slot :: struct {
	#soa_split entity_ids:     [4]u64,
	#soa_split occurrence_ids: [4]u64,
	#soa_split scores:         [4]f64,
	witness_id: u64,
	flags:      u32,
}

Battle_Track_A :: #soa[64]Battle_Slot

// Track B is the witness transposition. Each witness owns one 64-candidate
// plane; denial is a separate plane and can never be merged as positive support.
MARTYRIA_Block :: struct {
	witness_planes: [EYE_MAX_WITNESSES]u64,
	origin_roots:   [EYE_MAX_WITNESSES]u64,
	denial_plane:   u64,
	witness_count:  u8,
}

Entity_Battle_Record :: struct {
	entity_id:       u64,
	occurrence_ids:  [4]u64,
	witness_ids:     [4]u64,
	occurrence_count: u8,
}

Eye_Workspace :: struct {
	track_a: Battle_Track_A,
	track_b: MARTYRIA_Block,
	battle:  [EYE_MAX_CANDIDATES]Entity_Battle_Record,
	count:   u8,
}

Eye_Request :: struct {
	header: Lane_Header,
	candidate_id: u64,
}

Eye_Response :: struct {
	header: Lane_Header,
	candidate_id: u64,
	lower: f64,
	upper: f64,
}

Screen_Batch_Proc :: proc "contextless" (ctx: rawptr, requests: []Eye_Request, responses: []Eye_Response) -> (written: int, err: Eye_Error)
Refine_Candidate_Proc :: proc "contextless" (ctx: rawptr, request: Eye_Request, response: ^Eye_Response) -> Eye_Error
Invalidate_Epoch_Proc :: proc "contextless" (ctx: rawptr, epoch: u64)
Provenance_Root_Proc :: proc "contextless" (ctx: rawptr) -> u64

// Exactly four lane operations form the extension seam.
Eye_Lane :: struct {
 ctx:               rawptr,
	screen_batch:      Screen_Batch_Proc,
	refine_candidate:  Refine_Candidate_Proc,
	invalidate_epoch:  Invalidate_Epoch_Proc,
	provenance_root:   Provenance_Root_Proc,
}

Transcript_Entry :: struct {
	permitted_view: u64,
	action_id:      u64,
	stopping_time:  u32,
	secret_tag:     u32,
}

Transcript_Report :: struct {
	pairs_checked: int,
	violations:    int,
}

eye_batch_valid :: proc "contextless" (batch: ^Eye_Batch) -> Eye_Error {
 if batch == nil || batch.count == 0 || int(batch.count) > EYE_MAX_CANDIDATES {
  return .Bad_Count
 }
 if batch.header.k == 0 || batch.header.k > batch.count {
  return .Bad_K
 }
	for i in 0 ..< int(batch.count) {
		item := batch.items[i]
  if !ar.f64_is_finite_bits(item.lower) || !ar.f64_is_finite_bits(item.upper) || item.lower > item.upper {
   return .Bad_Interval
  }
  for j in 0 ..< i {
   if batch.items[j].candidate_id == item.candidate_id {
    return .Bad_Binding
   }
  }
	}
	return .None
}

interval_precedes :: proc "contextless" (a, b: Candidate_Interval) -> bool {
	return a.lower > b.upper || (a.lower == b.upper && a.candidate_id < b.candidate_id)
}

certify_ordered_topk :: proc "contextless" (items: []Candidate_Interval, k: int) -> bool {
 if k <= 0 || k > len(items) {
  return false
 }
	order: [EYE_MAX_CANDIDATES]int
 if len(items) > len(order) {
  return false
 }
	for i in 0 ..< len(items) {
		insert := i
		for insert > 0 {
			left := order[insert-1]
    if items[left].lower > items[i].lower || (items[left].lower == items[i].lower && items[left].candidate_id < items[i].candidate_id) {
     break
    }
			order[insert] = left
			insert -= 1
		}
		order[insert] = i
	}
	// Ordering inside the selected top-k is immaterial. Only the boundary
	// between selected and unseen candidates must be strictly certified.
	for i in 0 ..< k {
		for j in k ..< len(items) {
   if !interval_precedes(items[order[i]], items[order[j]]) {
    return false
   }
		}
	}
	return true
}

cooperative_intersect :: proc "contextless" (a, b: ^Eye_Batch) -> Cooperative_Result {
	result: Cooperative_Result
	if eye_batch_valid(a) != .None || eye_batch_valid(b) != .None {
		result.error = .Bad_Interval
		return result
	}
	if a.header.source_id != b.header.source_id || a.header.generation != b.header.generation ||
	   a.header.scope_id != b.header.scope_id || a.header.query_id != b.header.query_id ||
	   a.header.k != b.header.k || a.count != b.count {
		result.error = .Bad_Binding
		return result
	}
	result.count = a.count
	for i in 0 ..< int(a.count) {
		if a.items[i].candidate_id != b.items[i].candidate_id {
			result.error = .Bad_Binding
			return result
		}
		lo := max(a.items[i].lower, b.items[i].lower)
		hi := min(a.items[i].upper, b.items[i].upper)
		if lo > hi {
			result.error = .Empty_Intersection
			return result
		}
		result.items[i] = {candidate_id = a.items[i].candidate_id, lower = lo, upper = hi}
	}
	result.certified = certify_ordered_topk(result.items[:result.count], int(a.header.k))
	return result
}

prospective_cooperation_case :: proc "contextless" (case_id: int) -> (a, b: Eye_Batch) {
	if case_id < 0 || case_id >= 128 { return }
	header := Lane_Header{source_id=1, generation=1, scope_id=1, query_id=u64(case_id+1), k=2}
	a.header = header
	b.header = header
	a.header.provenance_id = 0xA001
	b.header.provenance_id = 0xB001
	a.count = 4
	b.count = 4
	if case_id < 64 {
		shift := f64(case_id)*0.001
		a.items[0] = {candidate_id=0, lower=10+shift, upper=14+shift}
		a.items[1] = {candidate_id=1, lower=8+shift, upper=11+shift}
		a.items[2] = {candidate_id=2, lower=7+shift, upper=9+shift}
		a.items[3] = {candidate_id=3, lower=-1+shift, upper=1+shift}
		b.items[0] = {candidate_id=0, lower=9.5+shift, upper=12+shift}
		b.items[1] = {candidate_id=1, lower=9+shift, upper=13+shift}
		b.items[2] = {candidate_id=2, lower=6+shift, upper=9.2+shift}
		b.items[3] = {candidate_id=3, lower=-1+shift, upper=1+shift}
	} else {
		for candidate in 0 ..< 4 {
			id := u64(candidate)
			if candidate == 0 { a.items[candidate] = {candidate_id=id, lower=10, upper=14} }
			if candidate == 1 { a.items[candidate] = {candidate_id=id, lower=5, upper=11} }
			if candidate == 2 { a.items[candidate] = {candidate_id=id, lower=4, upper=9} }
			if candidate == 3 { a.items[candidate] = {candidate_id=id, lower=-1, upper=1} }
		}
		b.items = a.items
	}
	return
}

Prospective_Cooperation_Summary :: struct {
	cases:             int,
	lane_a_accepts:    int,
	lane_b_accepts:    int,
	joint_accepts:     int,
	false_certificates: int,
	missed_positive:   int,
}

run_prospective_cooperation_control :: proc "contextless" () -> Prospective_Cooperation_Summary {
	summary: Prospective_Cooperation_Summary
	for case_id in 0 ..< 128 {
		a, b := prospective_cooperation_case(case_id)
		truth_positive := case_id < 64
		if certify_ordered_topk(a.items[:a.count], int(a.header.k)) { summary.lane_a_accepts += 1 }
		if certify_ordered_topk(b.items[:b.count], int(b.header.k)) { summary.lane_b_accepts += 1 }
		joint := cooperative_intersect(&a, &b)
		if joint.certified {
			summary.joint_accepts += 1
			if !truth_positive { summary.false_certificates += 1 }
		} else if truth_positive {
			summary.missed_positive += 1
		}
		summary.cases += 1
	}
	return summary
}

martyria_add_positive :: proc "contextless" (block: ^MARTYRIA_Block, origin_root: u64, witness_index, candidate_index: int) -> Eye_Error {
 if block == nil || witness_index < 0 || witness_index >= EYE_MAX_WITNESSES || candidate_index < 0 || candidate_index >= EYE_MAX_CANDIDATES {
  return .Bad_Index
 }
 if origin_root == 0 {
  return .Bad_Binding
 }
	for i in 0 ..< int(block.witness_count) {
  if block.origin_roots[i] == origin_root {
   return .Duplicate_Origin
  }
	}
	if witness_index >= int(block.witness_count) { block.witness_count = u8(witness_index + 1) }
	block.origin_roots[witness_index] = origin_root
	block.witness_planes[witness_index] |= u64(1) << u64(candidate_index)
	return .None
}

martyria_add_denial :: proc "contextless" (block: ^MARTYRIA_Block, candidate_index: int) -> Eye_Error {
 if block == nil || candidate_index < 0 || candidate_index >= EYE_MAX_CANDIDATES {
  return .Bad_Index
 }
	block.denial_plane |= u64(1) << u64(candidate_index)
	return .None
}

martyria_positive :: proc "contextless" (block: ^MARTYRIA_Block, candidate_index: int) -> bool {
 if block == nil || candidate_index < 0 || candidate_index >= EYE_MAX_CANDIDATES {
  return false
 }
	mask := u64(1) << u64(candidate_index)
 if (block.denial_plane & mask) != 0 {
  return false
 }
 for i in 0 ..< int(block.witness_count) {
  if (block.witness_planes[i] & mask) != 0 {
   return true
  }
 }
	return false
}

eye_workspace_offer :: proc "contextless" (workspace: ^Eye_Workspace, entity_id, occurrence_id, witness_id: u64) -> Eye_Error {
 if workspace == nil || entity_id == 0 || occurrence_id == 0 || witness_id == 0 {
  return .Bad_Binding
 }
	for i in 0 ..< int(workspace.count) {
		if workspace.battle[i].entity_id == entity_id {
			item := &workspace.battle[i]
   for j in 0 ..< int(item.occurrence_count) {
    if item.occurrence_ids[j] == occurrence_id {
     return .None
    }
   }
   if item.occurrence_count >= 4 {
    return .Bad_Count
   }
			item.occurrence_ids[item.occurrence_count] = occurrence_id
			item.witness_ids[item.occurrence_count] = witness_id
			item.occurrence_count += 1
			return .None
		}
	}
 if workspace.count >= EYE_MAX_CANDIDATES {
  return .Bad_Count
 }
	item := &workspace.battle[workspace.count]
	item.entity_id = entity_id
	item.occurrence_ids[0] = occurrence_id
	item.witness_ids[0] = witness_id
	item.occurrence_count = 1
	workspace.count += 1
	return .None
}

public_transcript_guard :: proc "contextless" (entries: []Transcript_Entry) -> Transcript_Report {
	report: Transcript_Report
	for i in 0 ..< len(entries) {
		for j in 0 ..< i {
			if entries[i].permitted_view == entries[j].permitted_view {
				report.pairs_checked += 1
    if entries[i].action_id != entries[j].action_id || entries[i].stopping_time != entries[j].stopping_time {
     report.violations += 1
    }
			}
		}
	}
	return report
}
