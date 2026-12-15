use std::time::Instant;

use crate::{exact_score, rank_by, AdmittedData, QueryOutcome, TOP_K};

pub fn run_e0_query(data: &AdmittedData, query_index: usize, query_name: &str) -> QueryOutcome {
    let q = &data.query_values()[query_index * data.dimension..(query_index + 1) * data.dimension];
    let exact = data.exact();
    let rows = data.rows;
    let d = data.dimension;

    let start = Instant::now();
    let scores = (0..rows)
        .map(|row| exact_score(q, &exact[row * d..(row + 1) * d]).0)
        .collect::<Vec<_>>();
    let order = rank_by(&scores, &data.keys);
    let chosen = &order[..TOP_K.min(rows)];
    std::hint::black_box(chosen);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: "DIRECT_EXACT_REFERENCE".to_string(),
        rows_refined: rows,
        refined_row_indices: (0..rows).collect(),
        exact_logical_bytes: rows * d * 4,
        exact_page_footprint_bytes: (rows * d * 4).div_ceil(4096) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}
