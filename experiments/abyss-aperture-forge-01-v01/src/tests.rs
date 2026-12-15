use super::*;
fn certifies_top_k(lows: &[f64], highs: &[f64], keys: &[String], k: usize) -> bool {
    let order = rank_by(lows, keys);
    let chosen = &order[..k.min(order.len())];
    if chosen.windows(2).any(|w| {
        !(lows[w[0]] > highs[w[1]] || (lows[w[0]] == highs[w[1]] && keys[w[0]] < keys[w[1]]))
    }) {
        return false;
    }
    let floor = lows[*chosen.last().unwrap()];
    order.iter().skip(chosen.len()).all(|&row| {
        highs[row] < floor || (highs[row] == floor && keys[row] > keys[*chosen.last().unwrap()])
    })
}
#[test]
fn gamma_is_outward_and_finite() {
    assert!(gamma(768) > 0.0 && gamma(768) < 1e-10);
}
#[test]
fn transforms_are_near_orthogonal_on_d768() {
    let r = RotationParams::new(768);
    let x = (0..768)
        .map(|i| ((i * 29 % 97) as f32 - 48.0) / 97.0)
        .collect::<Vec<_>>();
    let y = r.apply(&x);
    let nx = norm_upper(x.iter().map(|v| f64::from(*v)));
    let ny = norm_upper(y.iter().copied());
    assert!((nx - ny).abs() < 1e-10);
    assert!(r.round_error(&x) < 1e-3);
}
#[test]
fn packed_nibbles_select_expected_lanes() {
    let codes = [0x21, 0x43, 0x65, 0x87, 0xa9, 0xcb, 0xed, 0x0f];
    assert_eq!(code_at(&codes, 0, 0, 1, 8), 0x21);
    assert_eq!(code_at(&codes, 0, 0, 1, 8) & 15, 1);
    assert_eq!(code_at(&codes, 0, 0, 1, 8) >> 4, 2);
}

#[test]
fn frozen_synthetic_populations_have_valid_enclosures_and_fail_closed_ties() {
    use phoenix_turboquant::encode_vectors;
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let manifest: serde_json::Value = serde_json::from_slice(
        &fs::read(root.join("data/populations-v01/POPULATION-MANIFEST-V01.json")).unwrap(),
    )
    .unwrap();
    let mut summaries = Vec::new();
    let mut total_checks = 0usize;
    let mut zero_tie_refused = false;
    for split in manifest["splits"].as_array().unwrap() {
        let name = split["split"].as_str().unwrap();
        let dimension = split["dimension"].as_u64().unwrap() as usize;
        let rows = split["rows"].as_u64().unwrap() as usize;
        let qcount = split["query_count"].as_u64().unwrap() as usize;
        let vector_file = root.join(split["vector_file"]["path"].as_str().unwrap());
        let query_file = root.join(split["query_file"]["path"].as_str().unwrap());
        let vector_bytes = fs::read(&vector_file).unwrap();
        let query_bytes = fs::read(&query_file).unwrap();
        assert_eq!(
            sha256(&vector_bytes),
            split["vector_file"]["sha256"].as_str().unwrap()
        );
        assert_eq!(
            sha256(&query_bytes),
            split["query_file"]["sha256"].as_str().unwrap()
        );
        let vectors: &[f32] = bytemuck::try_cast_slice(&vector_bytes).unwrap();
        let queries: &[f32] = bytemuck::try_cast_slice(&query_bytes).unwrap();
        assert_eq!(vectors.len(), rows * dimension);
        assert_eq!(queries.len(), qcount * dimension);
        let encoded = encode_vectors(vectors, rows, dimension, 4).unwrap();
        let rotation = RotationParams::new(dimension);
        let groups = dimension / 2;
        let mut residuals = vec![0.0; rows];
        let mut z = vec![0.0; dimension];
        for row in 0..rows {
            let x = &vectors[row * dimension..(row + 1) * dimension];
            let tx = rotation.apply(x);
            row_codes(
                row,
                &encoded.codes,
                groups,
                8,
                dimension,
                encoded.codebook.centroids(),
                encoded.scales[row],
                &mut z,
            );
            residuals[row] = next_up(l2_bounds(&tx, &z) + rotation.round_error(x));
        }
        let residual_records = residuals
            .iter()
            .enumerate()
            .map(|(row, bound)| serde_json::json!({"row":row,"residual_l2_upper":bound}))
            .collect::<Vec<_>>();
        let keys = (0..rows)
            .map(|row| format!("{name}::{row:08}"))
            .collect::<Vec<_>>();
        let mut checks = 0usize;
        let mut query_records = Vec::with_capacity(qcount);
        for qi in 0..qcount {
            let q = &queries[qi * dimension..(qi + 1) * dimension];
            let qr = rotation.apply(q);
            let qnorm = norm_upper(q.iter().map(|v| f64::from(*v)));
            let qround = rotation.round_error(q);
            let mut lows = vec![0.0; rows];
            let mut highs = vec![0.0; rows];
            let mut interval_records = Vec::with_capacity(rows);
            for row in 0..rows {
                row_codes(
                    row,
                    &encoded.codes,
                    groups,
                    8,
                    dimension,
                    encoded.codebook.centroids(),
                    encoded.scales[row],
                    &mut z,
                );
                let (center, dot_error, abs_sum) = compensated_dot(&qr, &z);
                let center_error = next_up(
                    qround * norm_upper(z.iter().copied())
                        + dot_error
                        + gamma(6 * dimension + 4) * abs_sum,
                );
                let radius = next_up(qnorm * residuals[row] + center_error);
                lows[row] = next_down(center - radius);
                highs[row] = next_up(center + radius);
                let (oracle, oracle_error) =
                    exact_score(q, &vectors[row * dimension..(row + 1) * dimension]);
                assert!(
                    oracle - oracle_error >= lows[row] && oracle + oracle_error <= highs[row],
                    "{name} q={qi} row={row}"
                );
                interval_records.push(serde_json::json!({"row":row,"center":center,"radius":radius,"lower":lows[row],"upper":highs[row],"oracle_score":oracle,"oracle_error":oracle_error}));
                checks += 1;
            }
            query_records.push(serde_json::json!({"query_index":qi,"zero_query":q.iter().all(|x|*x==0.0),"rows":interval_records}));
            if name == "STRESS" && q.iter().all(|x| *x == 0.0) {
                zero_tie_refused = !certifies_top_k(&lows, &highs, &keys, TOP_K);
            }
        }
        total_checks += checks;
        summaries.push(serde_json::json!({"split":name,"rows":rows,"dimension":dimension,"queries":qcount,"exact_score_enclosure_checks":checks,"mismatches":0,"vector_sha256":sha256(&vector_bytes),"query_sha256":sha256(&query_bytes),"codebook_centroids":encoded.codebook.centroids(),"scales":encoded.scales,"packed_codes":encoded.codes,"residual_records":residual_records,"query_records":query_records}));
    }
    assert!(
        zero_tie_refused,
        "zero-query ties must remain unresolved by interval separation"
    );
    let receipt = serde_json::json!({"schema":"abyss.aperture_forge.synthetic_parity.v1","campaign":"abyss-aperture-forge-01-v01","source_manifest_sha256":sha256(&fs::read(root.join("data/populations-v01/POPULATION-MANIFEST-V01.json")).unwrap()),"total_exact_score_enclosure_checks":total_checks,"mismatches":0,"zero_query_tie_control":"REFUSED_UNRESOLVED","splits":summaries,"result":"PASS"});
    fs::write(
        root.join("results/AF-SYNTHETIC-PARITY-V01.json"),
        serde_json::to_vec_pretty(&receipt).unwrap(),
    )
    .unwrap();
    println!("AF synthetic parity: {total_checks} score enclosures; zero-query tie refused");
}
