//! Portable GNRF v2 codec for the logical IDX-P1 state record.

use super::{DenseState, PosNamespaceState, PosState};
use crate::compiled_format::v2::{DecodeBudget, Decoder, Encoder};
use crate::pos_store::NS_COUNT;

const STATE_SCHEMA: u32 = 1;

pub(super) fn encode(state: &DenseState) -> Result<Vec<u8>, &'static str> {
    let mut out = Encoder::new();
    out.u32(STATE_SCHEMA);
    put_u64s(&mut out, &state.external_ids);
    put_u64s(&mut out, &state.doc_text_bytes);
    put_u64s(&mut out, &state.doc_tok_counts);
    put_u64s(&mut out, &state.doc_att_bytes);
    put_bools(&mut out, &state.doc_is_stale);
    put_dictionary(&mut out, &state.lit_dict)?;
    put_u32s(&mut out, &state.lit_df);
    put_postings(&mut out, &state.lit_postings);
    put_positions(&mut out, &state.pos);
    put_dictionary(&mut out, &state.alias_dict)?;
    put_postings(&mut out, &state.alias_postings);
    put_dictionary(&mut out, &state.morph_dict)?;
    put_postings(&mut out, &state.morph_postings);
    put_helpers(&mut out, &state.helper_docs);
    out.count(state.temporal_docs.len());
    for (from, to, group) in &state.temporal_docs {
        put_option_i64(&mut out, *from);
        put_option_i64(&mut out, *to);
        put_option_u32(&mut out, *group);
    }
    out.u64(state.n_rev_groups);
    put_bools(&mut out, &state.text_stale_marker);
    put_dictionary(&mut out, &state.stem_dict)?;
    put_postings(&mut out, &state.stem_postings);
    put_dictionary(&mut out, &state.compound_dict)?;
    put_postings(&mut out, &state.compound_postings);
    Ok(out.finish())
}

pub(super) fn decode(
    bytes: &[u8],
    budget: &mut DecodeBudget,
) -> Result<DenseState, &'static str> {
    let mut input = Decoder::new(bytes, budget);
    if input.u32()? != STATE_SCHEMA {
        return Err("unsupported GNRF v2 query-state schema");
    }
    let external_ids = read_u64s(&mut input)?;
    let doc_text_bytes = read_u64s(&mut input)?;
    let doc_tok_counts = read_u64s(&mut input)?;
    let doc_att_bytes = read_u64s(&mut input)?;
    let doc_is_stale = read_bools(&mut input)?;
    let lit_dict = read_dictionary(&mut input)?;
    let lit_df = read_u32s(&mut input)?;
    let lit_postings = read_postings(&mut input)?;
    let pos = read_positions(&mut input)?;
    let alias_dict = read_dictionary(&mut input)?;
    let alias_postings = read_postings(&mut input)?;
    let morph_dict = read_dictionary(&mut input)?;
    let morph_postings = read_postings(&mut input)?;
    let helper_docs = read_helpers(&mut input)?;
    let temporal_count = input.count()?;
    let mut temporal_docs = input.vec(temporal_count)?;
    for _ in 0..temporal_count {
        temporal_docs.push((
            read_option_i64(&mut input)?,
            read_option_i64(&mut input)?,
            read_option_u32(&mut input)?,
        ));
    }
    let n_rev_groups = input.u64()?;
    let text_stale_marker = read_bools(&mut input)?;
    let stem_dict = read_dictionary(&mut input)?;
    let stem_postings = read_postings(&mut input)?;
    let compound_dict = read_dictionary(&mut input)?;
    let compound_postings = read_postings(&mut input)?;
    input.finish()?;
    Ok(DenseState {
        schema: "genesis.idx-p1-query-state/v1".to_owned(),
        external_ids,
        doc_text_bytes,
        doc_tok_counts,
        doc_att_bytes,
        doc_is_stale,
        lit_dict,
        lit_df,
        lit_postings,
        pos,
        alias_dict,
        alias_postings,
        morph_dict,
        morph_postings,
        helper_docs,
        temporal_docs,
        n_rev_groups,
        text_stale_marker,
        stem_dict,
        stem_postings,
        compound_dict,
        compound_postings,
    })
}

pub(super) fn charge_runtime_materialization_estimate(
    state: &DenseState,
    budget: &mut DecodeBudget,
) -> Result<(), &'static str> {
    let docs = state.external_ids.len() as u64;
    let dicts = [
        state.lit_dict.len(),
        state.alias_dict.len(),
        state.morph_dict.len(),
        state.stem_dict.len(),
        state.compound_dict.len(),
    ]
    .into_iter()
    .try_fold(0u64, |sum, n| sum.checked_add(n as u64))
    .ok_or("dictionary materialization estimate overflow")?;
    let posting_rows = [
        &state.lit_postings,
        &state.alias_postings,
        &state.morph_postings,
        &state.stem_postings,
        &state.compound_postings,
    ]
    .into_iter()
    .flat_map(|channel| channel.iter())
    .try_fold(0u64, |sum, rows| sum.checked_add(rows.len() as u64))
    .ok_or("posting materialization estimate overflow")?;
    let helper_rows = state
        .helper_docs
        .iter()
        .try_fold(0u64, |sum, rows| sum.checked_add(rows.len() as u64))
        .ok_or("helper materialization estimate overflow")?;
    let positional_bytes = state
        .pos
        .namespaces
        .iter()
        .try_fold(0u64, |sum, ns| {
            sum.checked_add((ns.offsets.len() as u64).checked_mul(4)?)
                .and_then(|value| value.checked_add((ns.directory.len() as u64).checked_mul(12)?))
                .and_then(|value| value.checked_add(ns.encoded_spans.len() as u64))
        })
        .ok_or("positional materialization estimate overflow")?;
    let estimate = docs
        .checked_mul(64)
        .and_then(|v| v.checked_add(dicts.checked_mul(64)?))
        .and_then(|v| v.checked_add(posting_rows.checked_mul(64)?))
        .and_then(|v| v.checked_add(helper_rows.checked_mul(32)?))
        .and_then(|v| v.checked_add(state.temporal_docs.len() as u64 * 32))
        .and_then(|v| v.checked_add(positional_bytes))
        .ok_or("runtime materialization estimate overflow")?;
    budget.charge_bytes(estimate)
}

fn put_u64s(out: &mut Encoder, values: &[u64]) {
    out.count(values.len());
    for value in values {
        out.u64(*value);
    }
}

fn put_u32s(out: &mut Encoder, values: &[u32]) {
    out.count(values.len());
    for value in values {
        out.u32(*value);
    }
}

fn put_bools(out: &mut Encoder, values: &[bool]) {
    out.count(values.len());
    for value in values {
        out.u8(u8::from(*value));
    }
}

fn put_dictionary(out: &mut Encoder, values: &[(String, u32)]) -> Result<(), &'static str> {
    out.count(values.len());
    for (key, id) in values {
        out.string(key)?;
        out.u32(*id);
    }
    Ok(())
}

fn put_postings(out: &mut Encoder, values: &[Vec<(u32, u32)>]) {
    out.count(values.len());
    for list in values {
        out.count(list.len());
        for (doc, bits) in list {
            out.u32(*doc);
            out.u32(*bits);
        }
    }
}

fn put_positions(out: &mut Encoder, pos: &PosState) {
    out.u32(NS_COUNT as u32);
    for ns in &pos.namespaces {
        put_u32s(out, &ns.offsets);
        out.count(ns.directory.len());
        for (term, start, count) in &ns.directory {
            out.u32(*term);
            out.u32(*start);
            out.u32(*count);
        }
        out.count(ns.encoded_spans.len());
        out.raw(&ns.encoded_spans);
    }
}

fn put_helpers(out: &mut Encoder, docs: &[Vec<(u16, u32, u16, u8)>]) {
    out.count(docs.len());
    for rows in docs {
        out.count(rows.len());
        for (field, pos, seg, kind) in rows {
            out.u16(*field);
            out.u32(*pos);
            out.u16(*seg);
            out.u8(*kind);
        }
    }
}

fn put_option_i64(out: &mut Encoder, value: Option<i64>) {
    match value {
        Some(value) => {
            out.u8(1);
            out.i64(value);
        }
        None => out.u8(0),
    }
}

fn put_option_u32(out: &mut Encoder, value: Option<u32>) {
    match value {
        Some(value) => {
            out.u8(1);
            out.u32(value);
        }
        None => out.u8(0),
    }
}

fn read_u64s(input: &mut Decoder<'_>) -> Result<Vec<u64>, &'static str> {
    let count = input.count()?;
    let mut values = input.vec(count)?;
    for _ in 0..count {
        values.push(input.u64()?);
    }
    Ok(values)
}

fn read_u32s(input: &mut Decoder<'_>) -> Result<Vec<u32>, &'static str> {
    let count = input.count()?;
    let mut values = input.vec(count)?;
    for _ in 0..count {
        values.push(input.u32()?);
    }
    Ok(values)
}

fn read_bools(input: &mut Decoder<'_>) -> Result<Vec<bool>, &'static str> {
    let count = input.count()?;
    let mut values = input.vec(count)?;
    for _ in 0..count {
        match input.u8()? {
            0 => values.push(false),
            1 => values.push(true),
            _ => return Err("boolean record is not canonical"),
        }
    }
    Ok(values)
}

fn read_dictionary(input: &mut Decoder<'_>) -> Result<Vec<(String, u32)>, &'static str> {
    let count = input.count()?;
    let mut values = input.vec(count)?;
    for _ in 0..count {
        values.push((input.string()?, input.u32()?));
    }
    Ok(values)
}

fn read_postings(input: &mut Decoder<'_>) -> Result<Vec<Vec<(u32, u32)>>, &'static str> {
    let count = input.count()?;
    let mut lists = input.vec(count)?;
    for _ in 0..count {
        let rows = input.count()?;
        let mut postings = input.vec(rows)?;
        for _ in 0..rows {
            postings.push((input.u32()?, input.u32()?));
        }
        lists.push(postings);
    }
    Ok(lists)
}

fn read_positions(input: &mut Decoder<'_>) -> Result<PosState, &'static str> {
    if input.u32()? as usize != NS_COUNT {
        return Err("GNRF v2 positional namespace count is unsupported");
    }
    input.charge::<PosNamespaceState>(NS_COUNT)?;
    let mut namespaces = Vec::new();
    namespaces
        .try_reserve_exact(NS_COUNT)
        .map_err(|_| "positional namespace allocation refused")?;
    for _ in 0..NS_COUNT {
        let offsets = read_u32s(input)?;
        let count = input.count()?;
        let mut directory = input.vec(count)?;
        for _ in 0..count {
            directory.push((input.u32()?, input.u32()?, input.u32()?));
        }
        let encoded_spans = input.bytes_vec()?;
        namespaces.push(PosNamespaceState {
            offsets,
            directory,
            encoded_spans,
        });
    }
    let namespaces = namespaces
        .try_into()
        .map_err(|_| "positional namespace count mismatch")?;
    Ok(PosState { namespaces })
}

fn read_helpers(input: &mut Decoder<'_>) -> Result<Vec<Vec<(u16, u32, u16, u8)>>, &'static str> {
    let docs = input.count()?;
    let mut result = input.vec(docs)?;
    for _ in 0..docs {
        let count = input.count()?;
        let mut rows = input.vec(count)?;
        for _ in 0..count {
            rows.push((input.u16()?, input.u32()?, input.u16()?, input.u8()?));
        }
        result.push(rows);
    }
    Ok(result)
}

fn read_option_i64(input: &mut Decoder<'_>) -> Result<Option<i64>, &'static str> {
    match input.u8()? {
        0 => Ok(None),
        1 => Ok(Some(input.i64()?)),
        _ => Err("invalid optional i64 tag"),
    }
}

fn read_option_u32(input: &mut Decoder<'_>) -> Result<Option<u32>, &'static str> {
    match input.u8()? {
        0 => Ok(None),
        1 => Ok(Some(input.u32()?)),
        _ => Err("invalid optional u32 tag"),
    }
}
