package pharos_ingest

import "core:fmt"
import sub "../../pharos-substrate/src"
import grp "../../pharos-graph/src"

compute_proposal_candidate_id :: proc(p: External_Proposal) -> [32]u8 {
	buf: [128]u8
	off := 0
	put_u8 :: proc(b: []u8, o: ^int, v: u8) { b[o^] = v; o^ += 1 }
	put_u32 :: proc(b: []u8, o: ^int, v: u32) {
		for s in 0 ..< 4 { b[o^] = u8(v >> u32(s * 8)); o^ += 1 }
	}
	put_u64 :: proc(b: []u8, o: ^int, v: u64) {
		for s in 0 ..< 8 { b[o^] = u8(v >> u32(s * 8)); o^ += 1 }
	}

	put_u8(buf[:], &off, u8(p.source))
	put_u32(buf[:], &off, p.producer_id)
	ah := p.artifact_hash
	copy(buf[off : off + 32], ah[:]); off += 32
	put_u32(buf[:], &off, u32(p.handle.rev_id))
	put_u32(buf[:], &off, p.handle.start_byte)
	put_u32(buf[:], &off, p.handle.end_byte)
	put_u64(buf[:], &off, p.src_stable_id)
	put_u64(buf[:], &off, p.dst_stable_id)
	put_u32(buf[:], &off, u32(p.relation_kind))
	return sub.blake3_hash(buf[:off])
}

// Validate External_Proposal against Source_Table and record it strictly inside
// Candidate_Edge_Record / Adjudication_Record (never silently accepted).
ingest_external_proposal :: proc(
	coord: ^Ingest_Coordinator,
	p:     External_Proposal,
) -> (cand_id: [32]u8, reason: Proposal_Reject_Reason) {
	if coord == nil do return {}, .Invalid_Source_Binding

	// 1. Validate source Text_Handle against Source_Table (zero invented spans)
	_, rstat := sub.resolve_excerpt(&coord.sources, p.handle, .Require_Current, false)
	#partial switch rstat {
	case .Ok:
	case .Stale:     return {}, .Stale_Revision
	case .Withdrawn: return {}, .Withdrawn_Revision
	case:            return {}, .Invalid_Source_Binding
	}

	// 2. Verify referenced stable nodes exist
	src_idx, ok_s := coord.working_graph.stable_to_idx[p.src_stable_id]
	if !ok_s || grp.node_is_dead(&coord.working_graph, src_idx) {
		return {}, .Missing_Source_Node
	}
	dst_idx: u32 = grp.NONE_U32
	if p.dst_stable_id != 0 {
		ok_d: bool
		dst_idx, ok_d = coord.working_graph.stable_to_idx[p.dst_stable_id]
		if !ok_d || grp.node_is_dead(&coord.working_graph, dst_idx) {
			return {}, .Missing_Source_Node
		}
	}

	cand_id = compute_proposal_candidate_id(p)
	if cand_id in coord.candidates {
		return cand_id, .Ok
	}

	// Log producer identity in Identity_Record (once per unique producer name/artifact)
	pname := p.producer_name if len(p.producer_name) > 0 else "external_model"
	rname := p.runtime_name if len(p.runtime_name) > 0 else "quarantined"
	already_id := false
	for id_rec in coord.working_graph.narrative.identities {
		if id_rec.artifact_hash == p.artifact_hash && grp.get_string(&coord.working_graph, id_rec.name) == pname {
			already_id = true
			break
		}
	}
	if !already_id {
		grp.narrative_add_identity(&coord.working_graph, pname, rname, p.artifact_hash, p.config_hash)
	}

	coord.next_ev_id += 1
	ev_id := coord.next_ev_id
	conf := transmute(f32)p.confidence_bits
	bidx := grp.graph_add_evidence_binding(
		&coord.working_graph,
		ev_id,
		p.handle,
		0,
		fmt.tprintf("proposal src=%v producer=%d", p.source, p.producer_id),
		conf,
		.Premise,
	)

	grp.narrative_add_evidence(&coord.working_graph, grp.Evidence_Record{
		id        = ev_id,
		entity_id = p.src_stable_id,
		chunk_id  = 0,
		start     = p.handle.start_byte,
		end       = p.handle.end_byte,
	})

	coord.candidates[cand_id] = Stored_Candidate{
		candidate_id = cand_id,
		proposal     = p,
		evidence_id  = ev_id,
		binding_idx  = bidx,
		promoted     = false,
	}

	if p.dst_stable_id != 0 {
		grp.narrative_add_candidate_edge(&coord.working_graph, grp.Candidate_Edge_Record{
			candidate_id  = cand_id,
			source_id     = p.src_stable_id,
			target_id     = p.dst_stable_id,
			premise_start = p.handle.start_byte,
			premise_end   = p.handle.end_byte,
			relation      = p.relation_kind,
			flags         = u16(p.source),
			evidence_id   = ev_id,
		})
		grp.narrative_add_adjudication(&coord.working_graph, grp.Adjudication_Record{
			candidate_id       = cand_id,
			contradiction_bits = p.contradict_bits,
			entailment_bits    = p.entailment_bits,
			label              = 0,
		})

		// Attach candidate edge directly to delta CSR++ marked EDGE_FLAG_CANDIDATE (invisible to default traversals!)
		cert: grp.Edge_Certainty = .Agent_Proposed if p.source == .Agent_Proposed else .Candidate
		deid := u32(len(coord.working_graph.delta_edges))
		ce := grp.CSR_Edge{
			acl_mask   = p.acl_mask,
			target     = dst_idx,
			owner_part = coord.working_graph.nodes[src_idx].owner_part,
			ev_off     = bidx,
			kind       = p.relation_kind,
			certainty  = cert,
			flags      = grp.EDGE_FLAG_CANDIDATE,
		}
		append(&coord.working_graph.delta_edges, grp.Delta_Edge{
			src      = src_idx,
			edge     = ce,
			next_out = coord.working_graph.delta_out_head[src_idx],
			next_in  = coord.working_graph.delta_in_head[dst_idx],
			tx_epoch = coord.working_graph.tx_epoch,
		})
		coord.working_graph.delta_out_head[src_idx] = deid
		coord.working_graph.delta_in_head[dst_idx] = deid
		word_cnt := (len(coord.working_graph.delta_edges) + 63) >> 6
		if word_cnt > len(coord.working_graph.delta_edge_dead) {
			resize(&coord.working_graph.delta_edge_dead, word_cnt)
		}
		coord.working_graph.live_edges += 1
	}

	return cand_id, .Ok
}

// Explicitly adjudicate & promote (or reject) a quarantined candidate_id into Accepted_Edge_Record.
apply_durable_decision :: proc(
	coord: ^Ingest_Coordinator,
	dec:   Durable_Decision,
) -> Proposal_Reject_Reason {
	if coord == nil do return .Candidate_Not_Found
	cand, ok := &coord.candidates[dec.candidate_id]
	if !ok do return .Candidate_Not_Found

	// Only BC1_Authority or explicit owner decision can promote
	if dec.approve && dec.authority_source != .BC1_Authority && dec.authority_source != .Agent_Proposed {
		return .Unauthorized_Promote
	}

	status: u16 = 1 if dec.approve else 2
	grp.narrative_add_decision(
		&coord.working_graph,
		dec.decision_id,
		dec.candidate_id,
		dec.reason,
		dec.decided_at_revision,
		status,
	)
	append(&coord.decisions, dec)

	if !dec.approve || cand.promoted {
		return .Ok
	}
	cand.promoted = true

	p := cand.proposal
	if p.dst_stable_id != 0 {
		src_idx, ok_s := coord.working_graph.stable_to_idx[p.src_stable_id]
		dst_idx, ok_d := coord.working_graph.stable_to_idx[p.dst_stable_id]
		if !ok_s || !ok_d do return .Missing_Source_Node

		grp.narrative_add_accepted_edge(&coord.working_graph, grp.Accepted_Edge_Record{
			id          = dec.decision_id,
			source_id   = p.src_stable_id,
			target_id   = p.dst_stable_id,
			evidence_id = cand.evidence_id,
			weight_bits = p.confidence_bits,
			relation    = p.relation_kind,
			flags       = 1,
		})

		deid := u32(len(coord.working_graph.delta_edges))
		ce := grp.CSR_Edge{
			acl_mask   = p.acl_mask,
			target     = dst_idx,
			owner_part = coord.working_graph.nodes[src_idx].owner_part,
			ev_off     = cand.binding_idx,
			kind       = p.relation_kind,
			certainty  = .Compiler_Resolved,
			flags      = grp.EDGE_FLAG_ACCEPTED,
		}
		append(&coord.working_graph.delta_edges, grp.Delta_Edge{
			src      = src_idx,
			edge     = ce,
			next_out = coord.working_graph.delta_out_head[src_idx],
			next_in  = coord.working_graph.delta_in_head[dst_idx],
			tx_epoch = coord.working_graph.tx_epoch,
		})
		coord.working_graph.delta_out_head[src_idx] = deid
		coord.working_graph.delta_in_head[dst_idx] = deid
		word_cnt := (len(coord.working_graph.delta_edges) + 63) >> 6
		if word_cnt > len(coord.working_graph.delta_edge_dead) {
			resize(&coord.working_graph.delta_edge_dead, word_cnt)
		}
		coord.working_graph.live_edges += 1
	}
	return .Ok
}
