use std::time::Instant;

use hashbrown::HashSet;

use crate::{
    compensated_dot, exact_score, gamma, next_down, next_up, norm_upper, rank_by, row_codes,
    AdmittedData, QueryOutcome, TOP_K,
};

pub struct E1StageTimings {
    pub query_prepare_ns: u128,
    pub aperture_ns: u128,
    pub refinement_ns: u128,
    pub outcome: QueryOutcome,
}

pub fn run_e1_query(data: &AdmittedData, query_index: usize, query_name: &str) -> E1StageTimings {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();
    let codes = data.codes();
    let scales = data.scales();
    let centroids = data.codebook.centroids();

    let prep_start = Instant::now();
    let qrot = data.rotation.apply(q);
    let qnorm = norm_upper(q.iter().map(|x| f64::from(*x)));
    let qround = data.rotation.round_error(q);
    let query_prepare_ns = prep_start.elapsed().as_nanos();

    let mut centers = vec![0.0; rows];
    let mut radii = vec![0.0; rows];
    let mut row_z = vec![0.0; d];

    let aperture_start = Instant::now();
    for row in 0..rows {
        row_codes(
            row,
            codes,
            data.groups,
            data.lanes,
            d,
            centroids,
            scales[row],
            &mut row_z,
        );
        let (center, doterr, abs_sum) = compensated_dot(&qrot, &row_z);
        let z_norm = norm_upper(row_z.iter().copied());
        centers[row] = center;
        let center_error = next_up(qround * z_norm + doterr + gamma(6 * d + 4) * abs_sum);
        radii[row] = next_up(qnorm * data.residuals[row] + center_error);
    }
    let mut lows = vec![0.0; rows];
    let mut highs = vec![0.0; rows];
    for row in 0..rows {
        lows[row] = next_down(centers[row] - radii[row]);
        highs[row] = next_up(centers[row] + radii[row]);
    }
    let aperture_ns = aperture_start.elapsed().as_nanos();

    let ref_start = Instant::now();
    let mut exact_scores = vec![None::<(f64, f64)>; rows];
    let mut pages = HashSet::new();
    let mut logical_bytes = 0usize;
    let mut disposition = "UNRESOLVED".to_string();
    let mut final_order = Vec::new();
    for _round in 0..=rows {
        let lower_order = rank_by(&lows, &data.keys);
        let selected = &lower_order[..TOP_K.min(rows)];
        let kth = *selected.last().expect("empty ranking");
        let mut to_refine = Vec::new();
        for row in 0..rows {
            let may_enter = highs[row] > lows[kth]
                || (highs[row] == lows[kth] && data.keys[row] < data.keys[kth]);
            if may_enter && exact_scores[row].is_none() {
                to_refine.push(row);
            }
        }
        if to_refine.is_empty() {
            let ordered = rank_by(&lows, &data.keys);
            let chosen = &ordered[..TOP_K.min(rows)];
            let floor = lows[*chosen.last().unwrap()];
            let mut outside_ok = true;
            for &row in ordered.iter().skip(chosen.len()) {
                if highs[row] > floor
                    || (highs[row] == floor && data.keys[row] < data.keys[*chosen.last().unwrap()])
                {
                    outside_ok = false;
                    break;
                }
            }
            let adjacent_ok = chosen.windows(2).all(|w| {
                lows[w[0]] > highs[w[1]]
                    || (lows[w[0]] == highs[w[1]] && data.keys[w[0]] < data.keys[w[1]])
            });
            if outside_ok && adjacent_ok {
                disposition = if logical_bytes == exact.len() * 4 {
                    "CERTIFIED_DIRECT"
                } else {
                    "CERTIFIED_SELECTIVE"
                }
                .to_string();
                final_order = chosen.to_vec();
                break;
            }
            disposition = "UNRESOLVED_ARITHMETIC_MARGIN".to_string();
            final_order = ordered.into_iter().take(TOP_K).collect();
            break;
        }
        for row in to_refine {
            let start = row * d;
            let vector = &exact[start..start + d];
            let (score, err) = exact_score(q, vector);
            exact_scores[row] = Some((score, err));
            lows[row] = next_down(score - err);
            highs[row] = next_up(score + err);
            logical_bytes += d * 4;
            let byte_start = start * 4;
            let byte_end = (start + d) * 4 - 1;
            for page in byte_start / 4096..=byte_end / 4096 {
                pages.insert(page);
            }
        }
        if logical_bytes >= exact.len() * 4 {
            disposition = "DIRECT_SCAN_UNRESOLVED_OR_CERTIFIED".to_string();
        }
    }
    if disposition == "UNRESOLVED" {
        disposition = "DIRECT_SCAN_UNRESOLVED_OR_CERTIFIED".to_string();
    }
    let lower_order = rank_by(&lows, &data.keys);
    if final_order.is_empty() {
        final_order = lower_order.iter().take(TOP_K).copied().collect();
    }
    let refinement_ns = ref_start.elapsed().as_nanos();

    let refined_row_indices = exact_scores
        .iter()
        .enumerate()
        .filter_map(|(row, score)| score.as_ref().map(|_| row))
        .collect();

    let outcome = QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition,
        rows_refined: logical_bytes / (d * 4),
        refined_row_indices,
        exact_logical_bytes: logical_bytes,
        exact_page_footprint_bytes: pages.len() * 4096,
        certified_order: final_order.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns: query_prepare_ns + aperture_ns + refinement_ns,
    };

    E1StageTimings {
        query_prepare_ns,
        aperture_ns,
        refinement_ns,
        outcome,
    }
}
