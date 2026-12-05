use super::{hex, Generation, QueryReceipt, Region};
use anyhow::Result;
use blake3::Hasher as Blake3;
use phoenix_gliner25::features::RawMention;
use phoenix_lexical_qps_ascii::{QpsIndex, SearchHit, SearchScratch};
use std::collections::{BTreeMap, BTreeSet};

pub(super) fn qps_fingerprint(index: &QpsIndex, queries: &[String]) -> Result<QueryReceipt> {
    let stats = index.stats();
    let mut hash = Blake3::new_derive_key("phoenix-forge/enoch-b08-qps-query-v1");
    for value in [
        stats.documents,
        stats.terms,
        stats.posting_rows,
        stats.positions,
        stats.estimated_bytes,
    ] {
        hash.update(&(value as u64).to_le_bytes());
    }
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(5);
    let mut queries_with_hits = 0;
    for query in queries {
        hits.clear();
        index.search_into(query, 5, &mut scratch, &mut hits)?;
        queries_with_hits += usize::from(!hits.is_empty());
        hash.update(&(hits.len() as u64).to_le_bytes());
        for hit in &hits {
            hash.update(&hit.document.get().to_le_bytes());
            hash.update(&hit.external_id.to_le_bytes());
            hash.update(&hit.score.to_bits().to_le_bytes());
            hash.update(&hit.v2_score.to_bits().to_le_bytes());
            hash.update(&hit.lexical_score.to_bits().to_le_bytes());
        }
    }
    Ok(QueryReceipt {
        fingerprint_blake3: hex(hash.finalize().as_bytes()),
        query_count: queries.len(),
        queries_with_hits,
    })
}

pub(super) fn structural_fingerprint(source: &str, generation: &Generation) -> Result<String> {
    let mut hash = Blake3::new_derive_key("phoenix-forge/enoch-b08-structure-v1");
    for book in &generation.structure.books {
        hash.update(&book.number.to_le_bytes());
        hash.update(&(book.start as u64).to_le_bytes());
        hash.update(&(book.end as u64).to_le_bytes());
        hash.update(&(book.first_chapter as u64).to_le_bytes());
        hash.update(&(book.chapter_count as u64).to_le_bytes());
    }
    for chapter in &generation.structure.chapters {
        hash.update(&chapter.book.to_le_bytes());
        hash.update(&chapter.number.to_le_bytes());
        hash.update(&(chapter.heading_start as u64).to_le_bytes());
        hash.update(&(chapter.body_start as u64).to_le_bytes());
        hash.update(&(chapter.end as u64).to_le_bytes());
    }
    for line in &generation.lines {
        hash_span(&mut hash, *line, 0);
    }
    for region in &generation.regions {
        hash_span(&mut hash, region.span, region.kind.tag());
    }
    for item in &generation.sentences {
        hash_span(&mut hash, item.span, item.region_index as u8);
    }
    for item in &generation.chunks {
        hash_span(&mut hash, item.span, item.region_index as u8);
    }
    for span in generation
        .regions
        .iter()
        .filter(|region| region.kind.has_content())
        .map(|region| region.span)
    {
        hash.update(blake3::hash(&source.as_bytes()[span.start..span.end]).as_bytes());
    }
    Ok(hex(hash.finalize().as_bytes()))
}

pub(super) fn ner_fingerprint(
    source: &str,
    regions: &[Region],
    mentions: &[RawMention],
    labels: &[String],
) -> (String, BTreeMap<String, usize>, usize, usize, usize, usize) {
    let allowed: BTreeSet<&str> = labels.iter().map(String::as_str).collect();
    let mut counts = BTreeMap::new();
    let mut invalid_source = 0;
    let mut invalid_region = 0;
    let mut invalid_labels = 0;
    let mut non_finite = 0;
    let mut hash = Blake3::new_derive_key("phoenix-forge/enoch-b08-ner-v1");
    for mention in mentions {
        if source.get(mention.char_start..mention.char_end) != Some(mention.text.as_str()) {
            invalid_source += 1;
        }
        if !regions.iter().any(|region| {
            region.kind.has_content()
                && mention.char_start >= region.span.start
                && mention.char_end <= region.span.end
        }) {
            invalid_region += 1;
        }
        if !allowed.contains(mention.field.as_str()) {
            invalid_labels += 1;
        }
        if !mention.score.is_finite() {
            non_finite += 1;
        }
        *counts.entry(mention.field.clone()).or_insert(0) += 1;
        hash.update(&(mention.char_start as u64).to_le_bytes());
        hash.update(&(mention.char_end as u64).to_le_bytes());
        hash.update(&[region_for_mention(regions, mention)]);
        hash.update(&(mention.field.len() as u64).to_le_bytes());
        hash.update(mention.field.as_bytes());
        hash.update(&mention.score.to_bits().to_le_bytes());
        hash.update(&(mention.text.len() as u64).to_le_bytes());
        hash.update(mention.text.as_bytes());
    }
    (
        hex(hash.finalize().as_bytes()),
        counts,
        invalid_source,
        invalid_region,
        invalid_labels,
        non_finite,
    )
}

pub(super) fn hash_generation_fingerprint(structural: &str, qps: &str, ner: &str) -> String {
    let mut hash = Blake3::new_derive_key("phoenix-forge/enoch-b08-generation-v1");
    hash.update(structural.as_bytes());
    hash.update(qps.as_bytes());
    hash.update(ner.as_bytes());
    hex(hash.finalize().as_bytes())
}

fn region_for_mention(regions: &[Region], mention: &RawMention) -> u8 {
    regions
        .iter()
        .find(|region| {
            region.kind.has_content()
                && mention.char_start >= region.span.start
                && mention.char_end <= region.span.end
        })
        .map_or(u8::MAX, |region| region.kind.tag())
}

fn hash_span(hash: &mut Blake3, span: super::Span, tag: u8) {
    hash.update(&[tag]);
    hash.update(&(span.start as u64).to_le_bytes());
    hash.update(&(span.end as u64).to_le_bytes());
}
