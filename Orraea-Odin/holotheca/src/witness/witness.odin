// WITNESS: exact answers about one pinned revision. A later index may propose; only this decides.
package holotheca_witness

import "core:slice"
import crystal "../crystal"

Id :: crystal.Id
Triple :: crystal.Triple

Outcome :: enum u8 {
	Verified_Member,
	Verified_Absent,
	Stale_Revision,
	Invalid_Identity,
	Corrupt_State, // the forward and reverse sets, or a row and the key index, disagree
	Unresolved,    // the snapshot was released, so nothing can be said about it
}

Completeness :: enum u8 { Unresolved, Complete, Incomplete }

@(private)
known :: proc "contextless" (st: ^crystal.State, id: Id) -> bool { return id != 0 && u32(id) <= st.issued }

// expected is the revision the caller holds, or 0 for any.
verify_record :: proc(s: ^crystal.Store, snap: ^crystal.Snapshot, id: Id, expected: u64 = 0) -> (outcome: Outcome, revision: u64) {
	if !crystal.pinned(s, snap) { return .Unresolved, 0 }
	st := &snap.state
	if !known(st, id) { return .Invalid_Identity, 0 }
	row := crystal.row_get(&s.pool, st, id)
	if row == nil { return .Verified_Absent, 0 }
	if row.offset + u64(row.key_len) + u64(row.payload_len) > st.heap_top { return .Corrupt_State, 0 }
	if crystal.key_find(s, st, crystal.row_key(s, row)) != id { return .Corrupt_State, 0 }
	if expected != 0 && expected != row.revision { return .Stale_Revision, row.revision }
	return .Verified_Member, row.revision
}

// Looks the triple up in both directions; the caller's score or confidence plays no part.
verify_triple :: proc(s: ^crystal.Store, snap: ^crystal.Snapshot, t: Triple, expected_born: u64 = 0) -> (outcome: Outcome, born: u64) {
	if !crystal.pinned(s, snap) { return .Unresolved, 0 }
	st := &snap.state
	if !known(st, t.s) || !known(st, t.r) || !known(st, t.o) { return .Invalid_Identity, 0 }
	relation := crystal.row_get(&s.pool, st, t.r)
	if relation != nil && relation.kind != .Relation { return .Invalid_Identity, 0 }
	found, mirrored: bool
	born, found = crystal.tree_get(&s.pool, st.forward, crystal.forward_key(t))
	_, mirrored = crystal.tree_get(&s.pool, st.reverse, crystal.reverse_key(t))
	live := relation != nil && crystal.row_get(&s.pool, st, t.s) != nil && crystal.row_get(&s.pool, st, t.o) != nil
	if found != mirrored || (found && !live) || (found && (born == 0 || born > st.revision)) { return .Corrupt_State, 0 }
	if !found { return .Verified_Absent, 0 }
	if expected_born != 0 && expected_born != born { return .Stale_Revision, born }
	return .Verified_Member, born
}

// Whether each candidate is right and whether the list is whole are two questions, so they get two answers.
Answer :: struct {
	outcome:                            Outcome, // Verified_Member when the question itself was valid
	completeness:                       Completeness,
	members, wrong, repeated, missing:  u64,
}

// Checks a proposed list of objects for (subject, relation). scratch must be as long as candidates; it is overwritten.
verify_answer :: proc(s: ^crystal.Store, snap: ^crystal.Snapshot, subject, relation: Id, candidates, scratch: []Id) -> (a: Answer) {
	if !crystal.pinned(s, snap) || len(scratch) < len(candidates) { return {outcome = .Unresolved} }
	st := &snap.state
	if !known(st, subject) || !known(st, relation) { return {outcome = .Invalid_Identity} }
	row := crystal.row_get(&s.pool, st, relation)
	if row != nil && row.kind != .Relation { return {outcome = .Invalid_Identity} }
	if row == nil || crystal.row_get(&s.pool, st, subject) == nil { return {outcome = .Verified_Absent} }
	sorted := scratch[:len(candidates)]
	copy(sorted, candidates)
	slice.sort(sorted)
	for id, i in sorted {
		if i > 0 && sorted[i - 1] == id { a.repeated += 1; continue }
		t := Triple{subject, relation, id}
		_, found := crystal.tree_get(&s.pool, st.forward, crystal.forward_key(t))
		_, mirrored := crystal.tree_get(&s.pool, st.reverse, crystal.reverse_key(t))
		if found != mirrored { return {outcome = .Corrupt_State} }
		if found { a.members += 1 } else { a.wrong += 1 }
	}
	total := crystal.list(&s.pool, st.forward, u64(subject) << 32 | u64(relation), nil)
	if total < a.members { return {outcome = .Corrupt_State} }
	a.missing = total - a.members
	a.completeness = a.missing == 0 ? .Complete : .Incomplete
	return
}
