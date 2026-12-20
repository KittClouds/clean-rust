package crystallis_ner

import ing "../../pharos-ingest/src"
import sub "../../pharos-substrate/src"

// Emit decoded Crystallis-NER Mentions directly into pharos-ingest's Quarantine Wall
// using `.External_NER` and exact `sub.Text_Handle` byte bounds (zero JSONL, zero subprocess).
emit_mentions_to_pharos :: proc(
	coord: ^ing.Ingest_Coordinator,
	tel: ^Crystal_Telemetry,
	rev_id: sub.Rev_Id,
	src_stable_id: u64,
	acl_mask: u64,
	runtime_name: string,
	schema_hash: [32]u8,
	mentions: []Mention,
	base_offset_bytes: u32 = 0,
	rel_kind_for_label: proc(label: string) -> u16 = nil,
) -> (submitted, accepted, rejected: int) {
	if coord == nil || tel == nil do return 0, 0, len(mentions)
	for m in mentions {
		submitted += 1
		rkind: u16 = u16(m.query_id + 1)
		if rel_kind_for_label != nil {
			rkind = rel_kind_for_label(m.label)
		}
		prop := ing.External_Proposal{
			source          = .External_NER,
			producer_id     = 1,
			producer_name   = "crystallis-ner",
			runtime_name    = runtime_name,
			artifact_hash   = tel.blake3,
			config_hash     = schema_hash,
			handle          = sub.Text_Handle{
				rev_id     = rev_id,
				start_byte = base_offset_bytes + m.start_byte,
				end_byte   = base_offset_bytes + m.end_byte,
			},
			src_stable_id   = src_stable_id,
			dst_stable_id   = 0, // mention-only proposal
			relation_kind   = rkind,
			confidence_bits = transmute(u32)m.score,
			entailment_bits = transmute(u32)m.score,
			contradict_bits = 0,
			acl_mask        = acl_mask,
		}
		_, reason := ing.ingest_external_proposal(coord, prop)
		if reason == .Ok {
			accepted += 1
		} else {
			rejected += 1
		}
	}
	return submitted, accepted, rejected
}
