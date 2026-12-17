use std::{
    collections::HashMap,
    fs,
    path::{Path, PathBuf},
    time::Instant,
};

use eye_core::{
    atlas::{Fraction, exact_line_atlas},
    authority::{TranscriptRow, probe_is_view_constant, transcript_noninterfering},
    cooperative::{EyeBounds, intersect},
    fixture::NumericFixture,
    lifecycle::{MutationReceipt, repair_retained_all_scores},
    observer::{build_coordinate_envelope, query_selective},
    planner::{WorldFixture, solve_fixture},
    refinement::{ExactScoreSource, IntervalCandidate, Policy, ex_post_oracle, run_selector},
    score::{ScoredId, dot_i128, exact_permitted_top_k, permitted_candidates, top_k, witness_kind},
    synthesis::synthesize_min_cost,
    vertex_cover::{exhaustive_cover_cost, minimum_weighted_bipartite_cover},
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

fn main() {
    if let Err(e) = run() {
        eprintln!("DE01 runner refused/failed: {e}");
        std::process::exit(2);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut max_objects = 16_384usize;
    let mut suffix = String::from("V01");
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--max-objects" => {
                max_objects = args.next().ok_or("--max-objects value missing")?.parse()?
            }
            "--suffix" => suffix = args.next().ok_or("--suffix value missing")?,
            _ => return Err(format!("unknown runner argument: {arg}").into()),
        }
    }
    if max_objects == 0
        || max_objects > 16_384
        || !suffix
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-')
    {
        return Err("invalid scale or result suffix".into());
    }
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
    let frozen = root.join("data/frozen");
    let results = root.join("results");
    let manifest: Value = read_json(&frozen.join("DE01-POPULATION-MANIFEST-V01.json"))?;
    if manifest["freeze_status"] != "FROZEN_BEFORE_CANDIDATE_IMPLEMENTATION_OR_SELECTION" {
        return Err("population not in frozen-before-selection state".into());
    }
    let mut numeric = Vec::new();
    let mut source_files = Vec::new();
    let mut trace = Vec::new();
    for entry in manifest["numeric_files"]
        .as_array()
        .ok_or("numeric manifest missing")?
    {
        if entry["objects"].as_u64().unwrap_or(u64::MAX) as usize > max_objects {
            continue;
        }
        let rel = entry["path"].as_str().ok_or("manifest path missing")?;
        let path = root.join(rel);
        let bytes = fs::read(&path)?;
        let actual = sha(&bytes);
        if actual != entry["sha256"].as_str().ok_or("manifest hash missing")? {
            return Err(format!("frozen input hash mismatch: {rel}").into());
        }
        source_files.push(json!({"path":rel,"bytes":bytes.len(),"sha256":actual}));
        let f = NumericFixture::open(&path)?;
        let env_start = Instant::now();
        let envelopes: Vec<_> = (0..3)
            .map(|consumer| {
                let ids = permitted_candidates(&f, consumer);
                build_coordinate_envelope(&f, &ids).map_err(|e| e.to_string())
            })
            .collect::<Result<_, _>>()?;
        let envelope_build_ns: u128 = envelopes.iter().map(|e| e.build_ns).sum();
        let envelope_build_bytes: usize = envelopes.iter().map(|e| e.build_bytes).sum();
        let mut union_ids: Vec<u32> = (0..3)
            .flat_map(|consumer| permitted_candidates(&f, consumer))
            .collect();
        union_ids.sort_unstable();
        union_ids.dedup();
        let mut tasks = Vec::with_capacity(f.nq * 3);
        let mut b0_ns = 0u128;
        let mut b1_ns = 0u128;
        let mut exact_cache: HashMap<(usize, Vec<i16>), Vec<ScoredId>> = HashMap::new();
        let mut cache_hits = 0usize;
        let mut cache_payload_bytes = 0usize;
        for qid in 0..f.nq {
            let all_start = Instant::now();
            let q = f.query(qid).ok_or("query missing")?;
            let all: Vec<ScoredId> = union_ids
                .iter()
                .map(|&id| {
                    Ok(ScoredId {
                        id,
                        score: dot_i128(
                            f.vector(id as usize).ok_or("shared source ID missing")?,
                            q,
                        )
                        .map_err(|e| format!("shared reference error {e:?}"))?,
                    })
                })
                .collect::<Result<_, String>>()?;
            b1_ns += all_start.elapsed().as_nanos();
            for consumer in 0..3 {
                let direct_start = Instant::now();
                let direct = exact_permitted_top_k(&f, consumer, qid, 4)
                    .map_err(|e| format!("direct reference error {e:?}"))?;
                b0_ns += direct_start.elapsed().as_nanos();
                let shared_start = Instant::now();
                let allowed = permitted_candidates(&f, consumer);
                let allowed_set: std::collections::HashSet<u32> = allowed.iter().copied().collect();
                let shared = top_k(
                    all.iter()
                        .filter(|s| allowed_set.contains(&s.id))
                        .copied()
                        .collect(),
                    4,
                )
                .map_err(|e| format!("shared ranking error {e:?}"))?;
                b1_ns += shared_start.elapsed().as_nanos();
                let fixed = query_selective(&f, &envelopes[consumer], consumer, qid, 4, false)
                    .map_err(|e| format!("fixed selective refused: {e}"))?;
                let adaptive = query_selective(&f, &envelopes[consumer], consumer, qid, 4, true)
                    .map_err(|e| format!("adaptive selective refused: {e}"))?;
                let ids = |v: &[ScoredId]| v.iter().map(|s| s.id).collect::<Vec<_>>();
                let scores = |v: &[ScoredId]| v.iter().map(|s| s.score).collect::<Vec<_>>();
                let matched = ids(&direct) == ids(&shared)
                    && scores(&direct) == scores(&shared)
                    && ids(&direct) == fixed.ids
                    && scores(&direct) == fixed.scores
                    && ids(&direct) == adaptive.ids
                    && scores(&direct) == adaptive.scores;
                let evidence:Vec<Value>=direct.iter().map(|s|json!({"candidate_id":s.id,"relation_kind":witness_kind(&f,consumer,s.id)})).collect();
                if !matched || evidence.iter().any(|x| x["relation_kind"].is_null()) {
                    return Err(format!("integrated exact output/evidence mismatch at {} query {qid} consumer {consumer}",entry["generation"]).into());
                }
                let cache_key = (consumer, f.query(qid).unwrap().to_vec());
                let (cache_hit, b4) = if let Some(v) = exact_cache.get(&cache_key) {
                    cache_hits += 1;
                    (true, v.clone())
                } else {
                    cache_payload_bytes += direct.len() * 20 + f.d * 2;
                    exact_cache.insert(cache_key, direct.clone());
                    (false, direct.clone())
                };
                if ids(&b4) != ids(&direct) || scores(&b4) != scores(&direct) {
                    return Err("exact result cache parity failure".into());
                }
                tasks.push(json!({"task_id":format!("{}:q{qid}:c{consumer}",entry["generation"]),"query_id":qid,"consumer":consumer,"permitted_candidate_count":allowed.len(),"B0_logical_vector_bytes":allowed.len()*f.d*2,"B1_shared_union_vector_bytes_per_query":union_ids.len()*f.d*2,
                    "outputs":{"ordered_ids":ids(&direct),"exact_scores":scores(&direct),"typed_one_edge_witnesses":evidence},
                    "parity":{"B0_equals_B1":ids(&direct)==ids(&shared)&&scores(&direct)==scores(&shared),"B0_equals_B2_fixed":ids(&direct)==fixed.ids&&scores(&direct)==fixed.scores,"B0_equals_B3_adaptive":ids(&direct)==adaptive.ids&&scores(&direct)==adaptive.scores,"all_gates_pass":matched},
                    "B2_fixed":{"observed_dimensions":fixed.observed_dimensions,"logical_coordinate_values":fixed.coordinates_observed,"logical_observed_bytes":fixed.logical_observed_bytes,"interval_checks":fixed.interval_checks,"certificate_depth":fixed.certificate_depth,"cpu_ns":fixed.elapsed_ns},
                    "B3_adaptive":{"observed_dimensions":adaptive.observed_dimensions,"logical_coordinate_values":adaptive.coordinates_observed,"logical_observed_bytes":adaptive.logical_observed_bytes,"interval_checks":adaptive.interval_checks,"certificate_depth":adaptive.certificate_depth,"cpu_ns":adaptive.elapsed_ns},
                    "B4_exact_query_cache":{"identical_query_cache_hit":cache_hit,"cache_key_bound_to_generation_consumer_and_query":true,"retained_payload_bytes":cache_payload_bytes},
                    "B5_cooperation":{"shared_score_acquisition_generation_scoped":true,"private_scope_filter_applied":true,"delivery_ids":ids(&shared)},
                    "certificate_obligations":{"membership":true,"ordered_output":true,"exact_scores":true,"witnesses":true,"generation":entry["generation"],"candidate_coverage":"complete permitted edge set"}}));
                trace.push(json!({"task_id":format!("{}:q{qid}:c{consumer}",entry["generation"]),"source_id":"de01-frozen-synthetic-v01","source_generation":entry["generation"],"consumer":consumer,"scope":"declared typed root and relation-kind allowlist","selected_operation":"coordinate-block-observation","operation_admission":"synthetic scope admitted; typed relation checked before candidate score delivery","input_dependencies":["coordinate-envelope-v01","query-id","typed-root-edge-set"],"acquired_dimensions":adaptive.observed_dimensions,"certificate_result":"exact top-k membership certified before exact winner-score completion","exact_refinement":"full exact score for each selected winner","witness_delivery":"one permitted typed edge per winner","stopping_reason":"ordered IDs, exact scores, typed witnesses and complete generation bindings established","fallback_or_refusal":null,"resource":{"logical_observed_bytes":adaptive.logical_observed_bytes,"cpu_ns":adaptive.elapsed_ns},"public_transcript":false}));
            }
        }
        let tasks_parity = tasks
            .iter()
            .filter(|t| t["parity"]["all_gates_pass"] == true)
            .count();
        let envelope_build_bytes_u64 = envelope_build_bytes as u64;
        numeric.push(json!({"generation":entry["generation"],"role":entry["role"],"family":entry["family"],"objects":f.n,"dimension":f.d,"queries":f.nq,"edges":f.edge_count,"fixture_sha256":actual,"coordinate_envelope":{"scoped_build_bytes_sum":envelope_build_bytes,"scoped_build_ns_sum":envelope_build_ns,"stored_metadata_bytes":envelopes.iter().map(|e|e.min.len()*4).sum::<usize>()},"B0_direct":{"total_cpu_ns":b0_ns,"logical_source_bytes":tasks.iter().map(|t|t["B0_logical_vector_bytes"].as_u64().unwrap_or(0)).sum::<u64>()},"B1_shared_exact":{"total_cpu_ns":b1_ns,"score_passes_per_query":1,"authorized_union_candidate_count":union_ids.len(),"shared_source_vector_bytes_per_query":union_ids.len()*f.d*2,"consumer_scope_filter":"typed candidate IDs only; decoy excluded"},"B2_fixed":{"total_logical_source_bytes_including_index":envelope_build_bytes_u64+tasks.iter().map(|t|t["B2_fixed"]["logical_observed_bytes"].as_u64().unwrap_or(0)).sum::<u64>()},"B3_adaptive":{"total_logical_source_bytes_including_index":envelope_build_bytes_u64+tasks.iter().map(|t|t["B3_adaptive"]["logical_observed_bytes"].as_u64().unwrap_or(0)).sum::<u64>()},"B4_exact_query_cache":{"hit_count":cache_hits,"retained_payload_bytes":cache_payload_bytes,"generation_scoped":true},"task_count":tasks.len(),"parity_pass_count":tasks_parity,"tasks":tasks,"runner_elapsed_ns":env_start.elapsed().as_nanos()}));
    }
    let world_doc: Value = read_json(&frozen.join("reference-worlds-v01.json"))?;
    let mut planners = Vec::new();
    for v in world_doc["fixtures"]
        .as_array()
        .ok_or("world fixtures missing")?
    {
        let f: WorldFixture = serde_json::from_value(v.clone())?;
        planners.push(serde_json::to_value(
            solve_fixture(&f).map_err(|e| format!("planner refused: {e}"))?,
        )?);
    }
    let atlas = run_atlas(&frozen.join("atlas-controls-v01.json"))?;
    let mutation = run_mutations(&frozen.join("mutation-controls-v01.json"))?;
    let coop = run_cooperation(&frozen.join("cooperative-controls-v01.json"))?;
    let constructive = run_constructive(&frozen.join("constructive-controls-v01.json"))?;
    let authority = run_authority(&world_doc)?;
    let cover = run_cover()?;
    let refinement = run_refinement(&manifest, &root)?;
    let output = json!({"schema":"abyss.dynamic_eye.native_results.v1","campaign":"abyss-dynamic-eye-01-v01","scientific_qualification":"HOLD","max_objects":max_objects,"candidate_selection_after_frozen_manifest":true,"inputs":source_files,"numeric":numeric,"planners":planners,"atlas":atlas,"mutations":mutation,"cooperative":coop,"constructive":constructive,"authority":authority,"refinement_cut":cover,"executable_refinement":refinement,"observation_trace":trace,"physical_io":"unavailable; fixture was mmap-loaded and cache state not controlled","allocator_peak":"unavailable; working-set sampling belongs to external resource monitor","production_authority":"not modeled"});
    let text = serde_json::to_vec_pretty(&output)?;
    fs::write(
        results.join(format!("DE01-NATIVE-RESULTS-{suffix}.json")),
        &text,
    )?;
    println!(
        "DE01 native results: {} bytes; numeric fixtures {}; integrated tasks {}; all-parity {}; hash {}",
        text.len(),
        numeric.len(),
        numeric
            .iter()
            .map(|v| v["task_count"].as_u64().unwrap_or(0))
            .sum::<u64>(),
        numeric
            .iter()
            .map(|v| v["parity_pass_count"].as_u64().unwrap_or(0))
            .sum::<u64>(),
        sha(&text)
    );
    Ok(())
}

fn run_atlas(path: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    let doc: Value = read_json(path)?;
    let mut out = Vec::new();
    for f in doc["fixtures"].as_array().ok_or("atlas fixtures missing")? {
        let vectors: Vec<Vec<i64>> = serde_json::from_value(f["vectors"].clone())?;
        let q0: Vec<i64> = serde_json::from_value(f["query_line"]["q0"].clone())?;
        let dir: Vec<i64> = serde_json::from_value(f["query_line"]["direction"].clone())?;
        let min = Fraction::new(
            f["query_line"]["t_min"]
                .as_str()
                .ok_or("atlas min missing")?
                .parse()?,
            1,
        )?;
        let max = Fraction::new(
            f["query_line"]["t_max"]
                .as_str()
                .ok_or("atlas max missing")?
                .parse()?,
            1,
        )?;
        let cells = exact_line_atlas(
            &vectors,
            &q0,
            &dir,
            min,
            max,
            f["k"].as_u64().ok_or("atlas k missing")? as usize,
        )?;
        out.push(json!({"id":f["id"],"cells":cells,"critical_point_count":(cells.len()+1)/2,"interior_critical_points":(cells.len()+1)/2-2,"boundary_points":cells.iter().filter(|x|x.cell_kind.starts_with("boundary")).count(),"domain_closed_at_endpoints":true}));
    }
    Ok(json!(out))
}

fn run_mutations(path: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    #[derive(serde::Deserialize)]
    struct Change {
        id: u32,
        new_vector: Vec<i16>,
    }
    let doc: Value = read_json(path)?;
    let mut out = Vec::new();
    for f in doc["fixtures"]
        .as_array()
        .ok_or("mutation fixtures missing")?
    {
        let old: Vec<Vec<i16>> = serde_json::from_value(f["old_vectors"].clone())?;
        let changes: Vec<Change> = serde_json::from_value(f["changes"].clone())?;
        let k = f["k"].as_u64().ok_or("mutation k missing")? as usize;
        if f["receipt_complete"] == false {
            let receipt = MutationReceipt {
                source: "src",
                old_generation: "g0",
                new_generation: "g1",
                changed_ids: &[],
                population_size: 0,
                complete: false,
            };
            let refused = repair_retained_all_scores(&receipt, &[], &[], &[], k).is_err();
            out.push(json!({"id":f["id"],"status":if refused{"REFUSED_INCOMPLETE_RECEIPT"}else{"ERROR"},"refused":refused,"reconstruction":"required"}));
            continue;
        }
        let q = [3i16, -2];
        let mut retained: Vec<ScoredId> = old
            .iter()
            .enumerate()
            .map(|(id, row)| ScoredId {
                id: id as u32,
                score: i128::from(row[0]) * i128::from(q[0])
                    + i128::from(row[1]) * i128::from(q[1]),
            })
            .collect();
        retained.sort_unstable_by(rank_order);
        let changed_ids: Vec<u32> = changes.iter().map(|c| c.id).collect();
        let change_rows: Vec<(u32, &[i16])> = changes
            .iter()
            .map(|c| (c.id, c.new_vector.as_slice()))
            .collect();
        let receipt = MutationReceipt {
            source: "synthetic-mutation-controls",
            old_generation: "g0",
            new_generation: "g1",
            changed_ids: &changed_ids,
            population_size: old.len(),
            complete: true,
        };
        let repaired = repair_retained_all_scores(&receipt, &retained, &change_rows, &q, k)
            .map_err(|e| format!("mutation repair {e}"))?;
        let mut next = old.clone();
        for c in &changes {
            next[c.id as usize] = c.new_vector.clone();
        }
        let exact: Vec<ScoredId> = next
            .iter()
            .enumerate()
            .map(|(id, row)| ScoredId {
                id: id as u32,
                score: i128::from(row[0]) * i128::from(q[0])
                    + i128::from(row[1]) * i128::from(q[1]),
            })
            .collect();
        let exact = top_k(exact, k).map_err(|_| "mutation topk invalid")?;
        out.push(json!({"id":f["id"],"status":"COMPLETE_DELTA_REPAIR","changed_ids":changed_ids,"changed_pair_obligation_formula":"a(n-k)+b(k-a)","retained_score_entries":retained.len(),"exact_reconstruction_needed":false,"parity":repaired.iter().map(|x|x.id).collect::<Vec<_>>()==exact.iter().map(|x|x.id).collect::<Vec<_>>()&&repaired.iter().map(|x|x.score).collect::<Vec<_>>()==exact.iter().map(|x|x.score).collect::<Vec<_>>(),"repaired_ids":repaired.iter().map(|x|x.id).collect::<Vec<_>>(),"full_reconstruction_ids":exact.iter().map(|x|x.id).collect::<Vec<_>>() }));
    }
    Ok(json!(out))
}

fn run_cooperation(path: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    let doc: Value = read_json(path)?;
    let mut out = Vec::new();
    for f in doc["fixtures"]
        .as_array()
        .ok_or("cooperative fixtures missing")?
    {
        let ids: Vec<u32> = serde_json::from_value(f["candidate_ids"].clone())?;
        let k = f["k"].as_u64().ok_or("cooperative k missing")? as usize;
        let mut eyes = Vec::new();
        for e in f["eyes"].as_array().ok_or("eyes missing")? {
            let bounds: Vec<(i128, i128)> = serde_json::from_value(e["bounds"].clone())?;
            eyes.push(EyeBounds {
                eye_id: e["id"].as_str().unwrap_or("eye").into(),
                source: e["source"]
                    .as_str()
                    .or(f["source"].as_str())
                    .unwrap_or("source")
                    .into(),
                generation: e["generation"]
                    .as_str()
                    .or(f["generation"].as_str())
                    .unwrap_or("g0")
                    .into(),
                scope: e["scope"].as_str().unwrap_or("scope-A").into(),
                arithmetic: "i128 exact dot v1".into(),
                query_id: "fixture-query-v1".into(),
                candidate_ids: ids.clone(),
                k,
                intervals: bounds,
            });
        }
        let result = intersect(&eyes);
        let exact: Option<Vec<i128>> = f
            .get("exact_scores")
            .and_then(|v| serde_json::from_value(v.clone()).ok());
        let valid = if result.certifies_ordered_top_k {
            exact
                .as_ref()
                .map(|s| {
                    let mut rank: Vec<usize> = (0..s.len()).collect();
                    rank.sort_unstable_by(|&a, &b| {
                        s[b].cmp(&s[a]).then_with(|| ids[a].cmp(&ids[b]))
                    });
                    rank[..k].iter().map(|&i| ids[i]).collect::<Vec<_>>() == result.top_k
                })
                .unwrap_or(false)
        } else {
            true
        };
        if !valid {
            return Err(format!(
                "cooperative certificate disagrees with exact reference: {}",
                f["id"]
            )
            .into());
        }
        out.push(json!({"id":f["id"],"result":result,"against_exact_reference":valid,"single_eye_certificates":eyes.iter().map(|e|json!({"eye_id":e.eye_id,"status":"INTERVALS_RECEIVED_NO_INTERSECTION_ASSUMED"})).collect::<Vec<_>>() }));
    }
    Ok(json!(out))
}

fn run_constructive(path: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    let doc: Value = read_json(path)?;
    let mut out = Vec::new();
    for f in doc["fixtures"]
        .as_array()
        .ok_or("constructive fixtures missing")?
    {
        let d = f["dimension"].as_u64().ok_or("dimension missing")? as usize;
        let obs: Vec<Vec<u16>> = serde_json::from_value(f["observed_rows"].clone())?;
        let target: Vec<Vec<u16>> = serde_json::from_value(f["target_rows"].clone())?;
        let candidates: Vec<Vec<u16>> = serde_json::from_value(f["admitted_source_rows"].clone())?;
        let costs: Vec<u64> = f
            .get("operation_costs")
            .and_then(|v| serde_json::from_value(v.clone()).ok())
            .unwrap_or_else(|| vec![1; candidates.len()]);
        let result = synthesize_min_cost(101, d, &obs, &target, &candidates, &costs, 100_000)?;
        out.push(json!({"id":f["id"],"result":result,"source_reads":"only selected admitted candidate rows; no raw-world access"}));
    }
    Ok(json!(out))
}

fn run_authority(world_doc: &Value) -> Result<Value, Box<dyn std::error::Error>> {
    let mut probes = Vec::new();
    for f in world_doc["fixtures"]
        .as_array()
        .ok_or("authority world fixtures missing")?
    {
        for op in f["observations"]
            .as_array()
            .ok_or("world observations missing")?
        {
            let views =
                vec![vec![0i64]; op["outcomes"].as_array().ok_or("outcomes missing")?.len()];
            let outcomes: Vec<i64> = serde_json::from_value(op["outcomes"].clone())?;
            probes.push(json!({"fixture":f["id"],"operation":op["id"],"all_worlds_share_one_view_control":true,"view_constant":probe_is_view_constant(&views,&outcomes),"execution_authority":"not present in truth-table fixture; informational test only"}));
        }
    }
    let leak = [
        TranscriptRow {
            permitted_view: vec![0],
            operation_id: "secret-dependent-A".into(),
            public_outcome: 0,
            stop_or_refusal: "continue".into(),
        },
        TranscriptRow {
            permitted_view: vec![0],
            operation_id: "secret-dependent-B".into(),
            public_outcome: 0,
            stop_or_refusal: "continue".into(),
        },
    ];
    let safe = [
        TranscriptRow {
            permitted_view: vec![0],
            operation_id: "public-op".into(),
            public_outcome: 0,
            stop_or_refusal: "continue".into(),
        },
        TranscriptRow {
            permitted_view: vec![0],
            operation_id: "public-op".into(),
            public_outcome: 0,
            stop_or_refusal: "continue".into(),
        },
    ];
    Ok(
        json!({"probes":probes,"negative_control":{"same_constant_payload_different_operation_id_rejected":!transcript_noninterfering(&leak),"identical_public_transcript_accepted":transcript_noninterfering(&safe)},"historical_conditional_aperture":{"globally_filtered_planner_cost_units":10,"conditionally_admitted_planner_cost_units":2,"classification":"stipulated historical result, not replayed native measurement"},"scope":"finite deterministic model only; no physical timing, ACL, transport or production security claim"}),
    )
}

fn run_cover() -> Result<Value, Box<dyn std::error::Error>> {
    let mut cases = Vec::new();
    for seed in 0..24usize {
        let lw: Vec<u64> = (0..4)
            .map(|i| ((seed * 7 + i * 3) % 9 + 1) as u64)
            .collect();
        let rw: Vec<u64> = (0..4)
            .map(|j| ((seed * 5 + j * 4 + 2) % 9 + 1) as u64)
            .collect();
        let mut e = Vec::new();
        for i in 0..4 {
            for j in 0..4 {
                if (seed * 13 + i * 7 + j * 11) % 5 <= 1 {
                    e.push((i, j));
                }
            }
        }
        let cut = minimum_weighted_bipartite_cover(&lw, &rw, &e)?;
        let exhaustive = exhaustive_cover_cost(&lw, &rw, &e)?;
        cases.push(json!({"seed":seed,"left_weights":lw,"right_weights":rw,"conflicts":e,"min_cut_cost":cut.cost,"exhaustive_cost":exhaustive,"match":cut.cost==exhaustive,"selected_left":cut.left,"selected_right":cut.right}));
    }
    let count = cases.iter().filter(|x| x["match"] == true).count();
    Ok(json!({"cases":cases,"match_count":count}))
}

fn run_refinement(manifest: &Value, root: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    struct Source<'a> {
        fixture: &'a NumericFixture,
        query: &'a [i16],
        permitted: std::collections::HashSet<u32>,
        acquired: Vec<u32>,
    }
    impl ExactScoreSource for Source<'_> {
        fn acquire(&mut self, id: u32) -> Result<i128, &'static str> {
            if !self.permitted.contains(&id) {
                return Err("refinement attempted an unauthorized candidate read");
            }
            if self.acquired.contains(&id) {
                return Err("refinement source repeated an exact read");
            }
            let row = self
                .fixture
                .vector(id as usize)
                .ok_or("refinement candidate missing")?;
            let value = dot_i128(row, self.query).map_err(|_| "refinement exact score failed")?;
            self.acquired.push(id);
            Ok(value)
        }
    }

    let mut cases = Vec::new();
    for entry in manifest["numeric_files"]
        .as_array()
        .ok_or("refinement manifest missing")?
    {
        if entry["family"] != "isotropic" {
            continue;
        }
        let path = root.join(
            entry["path"]
                .as_str()
                .ok_or("refinement fixture path missing")?,
        );
        let fixture = NumericFixture::open(path)?;
        let scope = permitted_candidates(&fixture, 0);
        let query = fixture.query(0).ok_or("refinement query missing")?;
        let mut exact = HashMap::<u32, i128>::with_capacity(scope.len());
        let mut intervals = Vec::with_capacity(scope.len());
        for &id in &scope {
            let score = dot_i128(
                fixture
                    .vector(id as usize)
                    .ok_or("refinement source vector missing")?,
                query,
            )
            .map_err(|e| format!("refinement oracle score error {e:?}"))?;
            exact.insert(id, score);
            let radius = 7i128 + i128::from((u64::from(id) * 17 + fixture.n as u64) % 127);
            intervals.push(IntervalCandidate {
                id,
                lower: score.checked_sub(radius).ok_or("interval lower overflow")?,
                upper: score.checked_add(radius).ok_or("interval upper overflow")?,
                cost: 1 + (u64::from(id) * 11 % 17),
            });
        }
        let oracle = ex_post_oracle(&intervals, &exact, 4)?;
        let full_exact_cost: u128 = intervals.iter().map(|x| u128::from(x.cost)).sum();
        let initial_intervals:Vec<Value>=intervals.iter().map(|x|json!({"candidate_id":x.id,"lower":x.lower,"upper":x.upper,"acquisition_cost":x.cost})).collect();
        let mut policies = Vec::new();
        for policy in [
            Policy::FixedId,
            Policy::Widest,
            Policy::UnresolvedPerCost,
            Policy::AmbiguousPerCost,
            Policy::SetupAware,
        ] {
            let mut source = Source {
                fixture: &fixture,
                query,
                permitted: scope.iter().copied().collect(),
                acquired: Vec::new(),
            };
            let policy_start=Instant::now();
            let result = run_selector(&intervals, 4, policy, 3, &mut source)?;
            let policy_elapsed_ns=policy_start.elapsed().as_nanos();
            let regret = result
                .cost
                .checked_sub(oracle.min_cost)
                .ok_or("selector beat ex-post minimum; oracle invariant failed")?;
            let parity = result.output_ids
                == oracle.realized_winners.iter().copied().collect::<Vec<_>>()
                && result.exact_scores
                    == result
                        .output_ids
                        .iter()
                        .map(|id| exact[id])
                        .collect::<Vec<_>>();
            if !parity {
                return Err(format!(
                    "refinement selector parity failed for {}",
                    entry["generation"]
                )
                .into());
            }
            policies.push(json!({"result":result,"actual_source_read_order":source.acquired,"source_reads":source.acquired.len(),"logical_source_bytes":source.acquired.len()*fixture.d*2,"cpu_ns":policy_elapsed_ns,"regret_vs_ex_post_lower_bound":regret,"exact_ordered_output_parity":parity}));
        }
        cases.push(json!({
            "generation":entry["generation"],"role":entry["role"],"family":entry["family"],"consumer":0,"query_id":0,
            "candidate_count":scope.len(),"k":4,"interval_radius_rule":"7 + ((candidate_id * 17 + population_size) mod 127)",
            "initial_intervals":initial_intervals,
            "oracle":{"realized_winner_ids":oracle.realized_winners,"mandatory_refinement_ids":oracle.mandatory_ids,"either_endpoint_edges":oracle.either_endpoint_edges,"weighted_vertex_cover":oracle.cover,"minimum_cost":oracle.min_cost,"unresolved_comparisons":oracle.interval_obligations,"source":"ex-post exact scores; not passed to selectors"},
            "full_exact_cost":full_exact_cost,"policies":policies,"cost_model":"integer acquisition units; setup fee 3 applies only to setup-aware selector; min-cut oracle excludes setup and is a lower bound",
            "identity_and_scope":"same frozen generation, complete permitted relation-derived candidate IDs, exact signed integer dot"
        }));
    }
    Ok(
        json!({"schema":"abyss.dynamic_eye.executable_refinement.v1","cases":cases,"policy_count":5,"all_output_parity":true,"oracle_is_ex_post_only":true}),
    )
}

fn rank_order(a: &ScoredId, b: &ScoredId) -> std::cmp::Ordering {
    b.score.cmp(&a.score).then_with(|| a.id.cmp(&b.id))
}
fn read_json(path: &Path) -> Result<Value, Box<dyn std::error::Error>> {
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}
fn sha(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}
