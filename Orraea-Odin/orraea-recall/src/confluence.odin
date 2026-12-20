package orraea_recall

import "core:mem"
import "core:slice"
import "core:strings"
import om "../../orraea-memory/src"

// ── Deterministic RRF Fusion, Distinct-Resource Non-Collapse & Obligations ──

fuse_and_reconcile :: proc(
	ws:          ^Recall_Workspace,
	candidates:  []Recall_Candidate,
	obligations: []Acquisition_Obligation,
	rrf_k:       f64,
	max_total:   int,
	out_alloc:   mem.Allocator,
) -> (ob_cov: []Obligation_Coverage) {
	k := rrf_k if rrf_k > 0.0 else 60.0
	ws_alloc := workspace_allocator(ws)

	clear(&ws.ranked)

	for cand_in in candidates {
		s0 := cand_in.span.start if cand_in.has_span else u64(0)
		s1 := cand_in.span.end if cand_in.has_span else u64(0)
		ck := Corresp_Key{
			domain_id   = cand_in.key.domain_id,
			local_id    = cand_in.key.local_id,
			revision_id = cand_in.revision_id,
			span_start  = s0,
			span_end    = s1,
		}
		new_idx := u32(len(ws.ranked))
		existing_idx, found := corresp_lookup_or_insert(ws, ck, new_idx)

		if !found {
			// Copy into ws.ranked using ws_alloc for dynamic contribution/relationship arrays
			cand := cand_in
			rank := max(1, cand.raw_rank)
			if cand.organ == .Direct_Record || cand.organ == .Lifeboat_Capsule {
				cand.fused_rrf_score = 10.0 + 1.0 / (k + f64(rank))
			} else {
				cand.fused_rrf_score = 1.0 / (k + f64(rank))
			}
			if cand.resolution == .Record && s0 == 0 && s1 == 0 {
				cand.has_span = false
			}
			// Preserve or create contributing_organs list
			contribs := make([dynamic]Organ_Contribution, 0, 4, ws_alloc)
			if len(cand.contributing_organs) > 0 {
				for oc in cand.contributing_organs do append(&contribs, oc)
			} else {
				append(&contribs, Organ_Contribution{
					organ         = cand.organ,
					raw_score     = cand.raw_score,
					raw_rank      = rank,
					generation_id = cand.generation_id,
					has_gen_id    = cand.has_gen_id,
					note          = "primary",
				})
			}
			cand.contributing_organs = contribs[:]

			rels := make([dynamic]string, 0, max(2, len(cand.relationships)), ws_alloc)
			for r in cand.relationships do append(&rels, r)
			cand.relationships = rels[:]

			append(&ws.ranked, cand)
		} else {
			ex := &ws.ranked[existing_idx]
			// Reconstruct dynamic slices if needed or append via ws_alloc
			ex_contribs := make([dynamic]Organ_Contribution, 0, len(ex.contributing_organs) + 2, ws_alloc)
			for oc in ex.contributing_organs do append(&ex_contribs, oc)

			// Merge contributing organs without double counting same organ
			if len(cand_in.contributing_organs) > 0 {
				for oc in cand_in.contributing_organs {
					dup_organ := false
					for prev in ex_contribs {
						if prev.organ == oc.organ {
							dup_organ = true
							break
						}
					}
					if !dup_organ {
						rk := max(1, oc.raw_rank)
						ex.fused_rrf_score += 1.0 / (k + f64(rk))
						append(&ex_contribs, oc)
					}
				}
			} else {
				dup_organ := false
				for prev in ex_contribs {
					if prev.organ == cand_in.organ {
						dup_organ = true
						break
					}
				}
				if !dup_organ {
					rk := max(1, cand_in.raw_rank)
					ex.fused_rrf_score += 1.0 / (k + f64(rk))
					append(&ex_contribs, Organ_Contribution{
						organ         = cand_in.organ,
						raw_score     = cand_in.raw_score,
						raw_rank      = rk,
						generation_id = cand_in.generation_id,
						has_gen_id    = cand_in.has_gen_id,
						note          = "corroborated",
					})
				}
			}
			ex.contributing_organs = ex_contribs[:]

			if len(cand_in.relationships) > 0 {
				merged_rels := make([dynamic]string, 0, len(ex.relationships) + len(cand_in.relationships), ws_alloc)
				for r in ex.relationships do append(&merged_rels, r)
				for nr in cand_in.relationships {
					seen := false
					for pr in merged_rels {
						if pr == nr {
							seen = true
							break
						}
					}
					if !seen do append(&merged_rels, nr)
				}
				ex.relationships = merged_rels[:]
			}
		}
	}

	// Deterministic tie-breaking: fused_rrf_score DESC, domain ASC, local_id ASC, revision ASC, span ASC
	slice.sort_by(ws.ranked[:], proc(a, b: Recall_Candidate) -> bool {
		if a.fused_rrf_score != b.fused_rrf_score do return a.fused_rrf_score > b.fused_rrf_score
		if a.key.domain_id != b.key.domain_id do return a.key.domain_id < b.key.domain_id
		if a.key.local_id != b.key.local_id do return a.key.local_id < b.key.local_id
		if a.revision_id != b.revision_id do return a.revision_id < b.revision_id
		as0 := a.span.start if a.has_span else u64(0)
		bs0 := b.span.start if b.has_span else u64(0)
		if as0 != bs0 do return as0 < bs0
		as1 := a.span.end if a.has_span else u64(0)
		bs1 := b.span.end if b.has_span else u64(0)
		return as1 < bs1
	})

	lim := max(1, max_total)
	if len(ws.ranked) > lim {
		resize(&ws.ranked, lim)
	}

	// Evaluate Acquisition_Obligation coverage
	ob_out := make([]Obligation_Coverage, len(obligations), out_alloc)
	for ob, i in obligations {
		sup_refs := make([dynamic]om.Record_Ref, 0, 8, out_alloc)
		for cand in ws.ranked {
			if len(ob.required_families) > 0 {
				fam_ok := false
				for rf in ob.required_families {
					if cand.family == rf {
						fam_ok = true
						break
					}
				}
				if !fam_ok do continue
			}
			if len(ob.required_identities) > 0 {
				id_ok := false
				low_title := ascii_tolower_str(cand.title, ws_alloc)
				low_lid := ascii_tolower_str(cand.key.local_id, ws_alloc)
				low_spk := ascii_tolower_str(cand.speaker_or_author, ws_alloc) if cand.has_speaker else ""
				for rid in ob.required_identities {
					low_rid := ascii_tolower_str(rid, ws_alloc)
					if strings.contains(low_title, low_rid) ||
						strings.contains(low_lid, low_rid) ||
						(len(low_spk) > 0 && strings.contains(low_spk, low_rid)) {
						id_ok = true
						break
					}
				}
				if !id_ok do continue
			}
			if ob.require_temporal && !cand.has_temporal_min && !cand.has_temporal_max {
				continue
			}
			append(&sup_refs, om.Record_Ref{
				key = om.Record_Key{
					domain_id = strings.clone(cand.key.domain_id, out_alloc),
					local_id  = strings.clone(cand.key.local_id, out_alloc),
				},
				revision_id = strings.clone(cand.revision_id, out_alloc),
			})
		}
		need := max(1, ob.min_witnesses)
		ob_out[i] = Obligation_Coverage{
			obligation_id   = strings.clone(ob.obligation_id, out_alloc),
			description     = strings.clone(ob.description, out_alloc),
			satisfied       = len(sup_refs) >= need,
			witness_count   = len(sup_refs),
			supporting_refs = sup_refs[:],
		}
	}

	return ob_out
}

clone_recall_candidate :: proc(c: Recall_Candidate, alloc: mem.Allocator) -> Recall_Candidate {
	rels := make([]string, len(c.relationships), alloc)
	for r, i in c.relationships do rels[i] = strings.clone(r, alloc)
	contribs := make([]Organ_Contribution, len(c.contributing_organs), alloc)
	for oc, i in c.contributing_organs {
		contribs[i] = Organ_Contribution{
			organ         = oc.organ,
			raw_score     = oc.raw_score,
			raw_rank      = oc.raw_rank,
			generation_id = clone_optional_str(oc.has_gen_id, oc.generation_id, alloc),
			has_gen_id    = oc.has_gen_id,
			note          = strings.clone(oc.note, alloc),
		}
	}
	return Recall_Candidate{
		key                 = om.Record_Key{domain_id = strings.clone(c.key.domain_id, alloc), local_id = strings.clone(c.key.local_id, alloc)},
		revision_id         = strings.clone(c.revision_id, alloc),
		is_current          = c.is_current,
		branch_id           = clone_optional_str(c.has_branch_id, c.branch_id, alloc),
		has_branch_id       = c.has_branch_id,
		family              = c.family,
		lifecycle           = c.lifecycle,
		resolution          = c.resolution,
		span                = c.span,
		has_span            = c.has_span,
		observation_id      = clone_optional_str(c.has_observation_id, c.observation_id, alloc),
		has_observation_id  = c.has_observation_id,
		organ               = c.organ,
		raw_score           = c.raw_score,
		raw_rank            = c.raw_rank,
		fused_rrf_score     = c.fused_rrf_score,
		generation_id       = clone_optional_str(c.has_gen_id, c.generation_id, alloc),
		has_gen_id          = c.has_gen_id,
		title               = strings.clone(c.title, alloc),
		speaker_or_author   = clone_optional_str(c.has_speaker, c.speaker_or_author, alloc),
		has_speaker         = c.has_speaker,
		temporal_min        = c.temporal_min,
		has_temporal_min    = c.has_temporal_min,
		temporal_max        = c.temporal_max,
		has_temporal_max    = c.has_temporal_max,
		relationships       = rels,
		contributing_organs = contribs,
	}
}
