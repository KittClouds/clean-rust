use crate::pack_eval::{AtlasPacket, PassageRecord};
use anyhow::{ensure, Context, Result};
use std::collections::{BTreeMap, BTreeSet};

pub fn validate_atlas_packet(packet: &AtlasPacket) -> Result<()> {
    ensure!(
        packet.schema == "genesis_gen.atlas_packet/v1",
        "ATLAS_PACKET_SCHEMA_MISMATCH:{}",
        packet.packet_id
    );
    ensure!(!packet.packet_id.trim().is_empty(), "EMPTY_PACKET_ID");
    ensure!(
        !packet.depths.is_empty()
            && packet.depths.contains(&packet.primary_depth)
            && packet.depths.iter().all(|depth| *depth > 0)
            && packet.depths.iter().collect::<BTreeSet<_>>().len() == packet.depths.len(),
        "INVALID_OR_DUPLICATE_PACKET_DEPTHS:{}",
        packet.packet_id
    );
    ensure!(
        packet.item_budget > 0 && packet.byte_budget > 0,
        "INVALID_PACKET_BUDGET:{}",
        packet.packet_id
    );
    let mut passages = BTreeMap::<u64, &PassageRecord>::new();
    for passage in &packet.passages {
        ensure!(
            passages.insert(passage.id, passage).is_none(),
            "DUPLICATE_PASSAGE_ID:{}:{}",
            packet.packet_id,
            passage.id
        );
        ensure!(
            passage
                .validity_from_ms
                .zip(passage.validity_to_ms)
                .is_none_or(|(start, end)| start <= end),
            "INVALID_PASSAGE_VALIDITY_INTERVAL:{}:{}",
            packet.packet_id,
            passage.id
        );
    }
    let mut query_ids = BTreeSet::new();
    for query in &packet.queries {
        ensure!(
            !query.query_id.trim().is_empty() && query_ids.insert(query.query_id.as_str()),
            "EMPTY_OR_DUPLICATE_PACKET_QUERY_ID:{}:{}",
            packet.packet_id,
            query.query_id
        );
        ensure!(
            !query.family_id.trim().is_empty() && !query.text.trim().is_empty(),
            "EMPTY_QUERY_FAMILY_OR_TEXT:{}",
            query.query_id
        );
        for alternative in &query.witness_alternatives {
            for witness in alternative {
                let passage = passages.get(&witness.passage_id).with_context(|| {
                    format!(
                        "WITNESS_PASSAGE_NOT_IN_PACKET:{}:{}",
                        query.query_id, witness.passage_id
                    )
                })?;
                ensure!(
                    witness.start_byte < witness.end_byte
                        && witness.end_byte <= passage.text.len()
                        && passage.text.is_char_boundary(witness.start_byte)
                        && passage.text.is_char_boundary(witness.end_byte),
                    "WITNESS_SPAN_INVALID_OR_NOT_UTF8_BOUNDARY:{}:{}",
                    query.query_id,
                    witness.passage_id
                );
            }
        }
        for foil in &query.semantic_foils {
            ensure!(
                passages.contains_key(&foil.passage_id),
                "FOIL_PASSAGE_NOT_IN_PACKET:{}:{}",
                query.query_id,
                foil.passage_id
            );
            ensure!(
                !foil.foil_reason.trim().is_empty(),
                "FOIL_REASON_EMPTY:{}:{}",
                query.query_id,
                foil.passage_id
            );
        }
    }
    Ok(())
}
