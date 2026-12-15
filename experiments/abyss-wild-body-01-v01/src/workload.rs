use std::hint::black_box;
use std::time::Instant;

use serde::Serialize;

use crate::auth::{MerkleTree, verify_selected, whole_payload_hash};
use crate::blocks::{ByteRange, block_footprint, coalesce_exact};
use crate::conditional::{conditional_demo_worlds, solve_three_observation_worlds};
use crate::lifecycle::{LifecycleSummary, synthetic_replacement};
use crate::model::{FrozenPopulation, PackedImage, RecordIndex, TaskAnswer, hex};

#[derive(Clone, Debug, Serialize)]
pub struct TimingSummary {
    pub samples: usize,
    pub median_ns_per_task: u64,
    pub p90_ns_per_task: u64,
    pub min_ns_per_task: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct AuthenticationSummary {
    pub generation: String,
    pub root_sha256: String,
    pub leaves: usize,
    pub proof_bytes_total: usize,
    pub selected_verifications: usize,
    pub selected_failures: usize,
    pub controls: Vec<ControlResult>,
    pub proofs: Vec<ProofWitness>,
    pub whole_payload_sha256: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ProofWitness {
    pub local_id: String,
    pub revision_id: String,
    pub payload_sha256: String,
    pub proof: crate::auth::MerkleProof,
}

#[derive(Clone, Debug, Serialize)]
pub struct ControlResult {
    pub case: String,
    pub expected: bool,
    pub observed: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct RunReport {
    pub schema: String,
    pub campaign: String,
    pub status: String,
    pub population_count: usize,
    pub population_payload_bytes: usize,
    pub task_count: usize,
    pub parity: ParitySummary,
    pub pack: PackSummary,
    pub lookup_timing: LookupTiming,
    pub block_frontier: Vec<BlockRow>,
    pub gap_frontier: Vec<GapRow>,
    pub authentication: AuthenticationSummary,
    pub lifecycle: LifecycleSummary,
    pub task_answers: Vec<TaskAnswer>,
    pub conditional_demo: Vec<crate::conditional::ConditionalResult>,
    pub boundaries: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ParitySummary {
    pub exact_tasks: usize,
    pub matches: usize,
    pub mismatches: usize,
    pub logical_payload_bytes_referenced: u64,
}
#[derive(Clone, Debug, Serialize)]
pub struct PackSummary {
    pub pack_bytes: usize,
    pub payload_bytes: usize,
    pub framing_bytes: usize,
    pub estimated_index_bytes: usize,
    pub pack_sha256: String,
}
#[derive(Clone, Debug, Serialize)]
pub struct LookupTiming {
    pub direct_warm_mapped: TimingSummary,
    pub indexed_warm_mapped: TimingSummary,
    pub index_build_ns: u64,
    pub timing_scope: String,
}
#[derive(Clone, Debug, Serialize)]
pub struct BlockRow {
    pub block_size: u64,
    pub distinct_blocks: usize,
    pub requested_unique_payload_bytes: u64,
    pub materialized_bytes: u64,
}
#[derive(Clone, Debug, Serialize)]
pub struct GapRow {
    pub setup_equivalent_bytes: u64,
    pub acquisitions: usize,
    pub requested_payload_bytes: u64,
    pub materialized_bytes: u64,
    pub added_gap_bytes: u64,
    pub unauthorized_gap_merges: usize,
}

pub fn run(root: &std::path::Path) -> Result<RunReport, Box<dyn std::error::Error>> {
    let population = FrozenPopulation::load(root)?;
    let pack_path = root.join("data/physical-mirror-v01.pack");
    let packed = population.write_pack(&pack_path)?;
    crate::model::validate_pack(&pack_path, &packed)?;
    let index_start = Instant::now();
    let index = RecordIndex::build(&packed.entries);
    let index_build_ns = index_start.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let mut matches = 0;
    let mut mismatch_ids = Vec::new();
    let mut logical_payload_bytes_referenced = 0_u64;
    let mut answers = Vec::with_capacity(population.tasks.len());
    for task in &population.tasks {
        let direct = packed.direct_lookup(task);
        let indexed = index.lookup(task, &packed);
        if direct == indexed && direct.is_some() {
            let ans = direct.unwrap();
            logical_payload_bytes_referenced =
                logical_payload_bytes_referenced.saturating_add(ans.payload_bytes as u64);
            matches += 1;
            answers.push(ans);
        } else {
            mismatch_ids.push(task.task_id.clone());
        }
    }
    if !mismatch_ids.is_empty() {
        return Err(format!("identity parity failed: {mismatch_ids:?}").into());
    }

    let timing = benchmark_lookup(&population, &packed, &index, index_build_ns);
    let total_payload = population
        .specs
        .iter()
        .map(|r| r.payload_bytes)
        .sum::<usize>();
    let ranges = population
        .specs
        .iter()
        .map(|spec| {
            let e = packed
                .entries
                .iter()
                .find(|e| e.spec.local_id == spec.local_id)
                .expect("entry");
            ByteRange::new(
                e.payload_offset,
                e.payload_offset + spec.payload_bytes as u64,
            )
            .expect("nonempty admitted record")
        })
        .collect::<Vec<_>>();
    let requested_unique = ranges.iter().map(|r| r.len()).sum::<u64>();
    let block_frontier = [512_u64, 4096, 16384]
        .into_iter()
        .map(|size| {
            let f = block_footprint(&ranges, size).expect("valid admitted ranges");
            BlockRow {
                block_size: size,
                distinct_blocks: f.distinct_blocks.len(),
                requested_unique_payload_bytes: f.requested_bytes,
                materialized_bytes: f.materialized_block_bytes,
            }
        })
        .collect();
    let gap_frontier = [0_u64, 128, 4096, 16384]
        .into_iter()
        .map(|setup| {
            let exact =
                coalesce_exact(&ranges, setup, true).expect("sorted disjoint mirror ranges");
            let denied = coalesce_exact(&ranges, setup, false).expect("authorized ranges only");
            GapRow {
                setup_equivalent_bytes: setup,
                acquisitions: exact.setup_count,
                requested_payload_bytes: requested_unique,
                materialized_bytes: exact.acquired_bytes,
                added_gap_bytes: exact.gap_bytes,
                unauthorized_gap_merges: usize::from(denied.acquired_bytes != requested_unique),
            }
        })
        .collect();

    let generation = "wb-00-r02-snapshot-20261213-v01";
    let tree = MerkleTree::build(&packed.entries, generation)?;
    let commitment = tree.commitment();
    let lifecycle = synthetic_replacement(root, &packed, &tree, generation)?;
    let proofs = packed
        .entries
        .iter()
        .enumerate()
        .map(|(i, entry)| ProofWitness {
            local_id: entry.spec.local_id.clone(),
            revision_id: entry.spec.revision_id.clone(),
            payload_sha256: entry.spec.payload_sha256.clone(),
            proof: tree.proof(i).expect("valid leaf index"),
        })
        .collect();
    let mut verified = 0;
    let mut failures = 0;
    for ans in &answers {
        let i = packed
            .entries
            .iter()
            .position(|e| e.spec.local_id == ans.local_id)
            .expect("identity");
        let proof = tree.proof(i).expect("proof");
        let start = ans.payload_offset as usize;
        let end = start
            .checked_add(ans.payload_bytes)
            .ok_or("payload range overflow")?;
        let payload = &packed.image[start..end];
        if verify_selected(
            generation,
            &commitment.root_sha256,
            &proof,
            &ans.local_id,
            &ans.revision_id,
            &ans.payload_sha256,
            payload,
        ) {
            verified += 1;
        } else {
            failures += 1;
        }
    }
    let first = &answers[0];
    let first_i = packed
        .entries
        .iter()
        .position(|e| e.spec.local_id == first.local_id)
        .unwrap();
    let first_proof = tree.proof(first_i).unwrap();
    let a0 = first.payload_offset as usize;
    let selected = &packed.image[a0..a0 + first.payload_bytes];
    let changed_generation = verify_selected(
        "stale-generation",
        &commitment.root_sha256,
        &first_proof,
        &first.local_id,
        &first.revision_id,
        &first.payload_sha256,
        selected,
    );
    let wrong_id = verify_selected(
        generation,
        &commitment.root_sha256,
        &first_proof,
        "wrong-id",
        &first.revision_id,
        &first.payload_sha256,
        selected,
    );
    let wrong_root = verify_selected(
        generation,
        &"00".repeat(32),
        &first_proof,
        &first.local_id,
        &first.revision_id,
        &first.payload_sha256,
        selected,
    );
    let wrong_revision = verify_selected(
        generation,
        &commitment.root_sha256,
        &first_proof,
        &first.local_id,
        "wrong-revision",
        &first.payload_sha256,
        selected,
    );
    let mut missing_proof = first_proof.clone();
    missing_proof.siblings.clear();
    let missing_proof_valid = verify_selected(
        generation,
        &commitment.root_sha256,
        &missing_proof,
        &first.local_id,
        &first.revision_id,
        &first.payload_sha256,
        selected,
    );
    let mut corrupted = selected.to_vec();
    corrupted[0] ^= 1;
    let selected_corrupt = verify_selected(
        generation,
        &commitment.root_sha256,
        &first_proof,
        &first.local_id,
        &first.revision_id,
        &first.payload_sha256,
        &corrupted,
    );
    let mut unrelated = packed.image.to_vec();
    let other = (first_i + 1) % packed.entries.len();
    let other_offset = packed.entries[other].payload_offset as usize;
    unrelated[other_offset] ^= 1;
    let unrelated_corruption_selected_auth = verify_selected(
        generation,
        &commitment.root_sha256,
        &first_proof,
        &first.local_id,
        &first.revision_id,
        &first.payload_sha256,
        selected,
    );
    let unrelated_corruption_global =
        hex(&crate::model::sha256(&unrelated)) == whole_payload_hash(&packed);
    let controls = vec![
        ControlResult {
            case: "selected valid record".into(),
            expected: true,
            observed: verify_selected(
                generation,
                &commitment.root_sha256,
                &first_proof,
                &first.local_id,
                &first.revision_id,
                &first.payload_sha256,
                selected,
            ),
        },
        ControlResult {
            case: "stale generation".into(),
            expected: false,
            observed: changed_generation,
        },
        ControlResult {
            case: "wrong identity".into(),
            expected: false,
            observed: wrong_id,
        },
        ControlResult {
            case: "wrong root".into(),
            expected: false,
            observed: wrong_root,
        },
        ControlResult {
            case: "wrong revision".into(),
            expected: false,
            observed: wrong_revision,
        },
        ControlResult {
            case: "missing proof siblings".into(),
            expected: false,
            observed: missing_proof_valid,
        },
        ControlResult {
            case: "selected corruption".into(),
            expected: false,
            observed: selected_corrupt,
        },
        ControlResult {
            case: "unrelated corruption leaves selected authentication valid".into(),
            expected: true,
            observed: unrelated_corruption_selected_auth,
        },
        ControlResult {
            case: "unrelated corruption leaves global image hash valid".into(),
            expected: false,
            observed: unrelated_corruption_global,
        },
    ];
    let conditional_demo = [
        solve_three_observation_worlds(&conditional_demo_worlds(), [0, 0, 1], [1, 1])?,
        solve_three_observation_worlds(&conditional_demo_worlds(), [0, 1, 1], [1, 1])?,
        solve_three_observation_worlds(
            &((0..8)
                .map(|x| {
                    let b = [(x & 1) as u8, ((x >> 1) & 1) as u8, ((x >> 2) & 1) as u8];
                    crate::conditional::World {
                        values: b,
                        answer: b[0] ^ b[1] ^ b[2],
                        weight: 1,
                    }
                })
                .collect::<Vec<_>>()),
            [0, 0, 1],
            [1, 1],
        )?,
    ];
    let pack_bytes = packed.image.len();
    let report = RunReport {
        schema:"abyss.wild_body.native_run.v1".into(),campaign:"abyss-wild-body-01-v01".into(),status:"partial_bounded_native_evidence".into(),
        population_count:population.specs.len(),population_payload_bytes:total_payload,task_count:population.tasks.len(),
        parity:ParitySummary{exact_tasks:population.tasks.len(),matches,mismatches:population.tasks.len()-matches,logical_payload_bytes_referenced},
        pack:PackSummary{pack_bytes,payload_bytes:total_payload,framing_bytes:pack_bytes-total_payload,estimated_index_bytes:index.bytes,pack_sha256:hex(&crate::model::sha256(&packed.image))},
        lookup_timing:timing,
        block_frontier,gap_frontier,
        authentication:AuthenticationSummary{generation:generation.into(),root_sha256:commitment.root_sha256,leaves:commitment.leaves,proof_bytes_total:commitment.proof_bytes_total,
            selected_verifications:verified,selected_failures:failures,controls,proofs,whole_payload_sha256:whole_payload_hash(&packed)},
        lifecycle,
        task_answers: answers,
        conditional_demo: conditional_demo.to_vec(),
        boundaries:vec![
            "W2 tasks are scientist-designed exact identity/title retrieval over 24 domain-shared Notebook notes; no organic traces or semantic relevance task.".into(),
            "The packed file is an experimental local mirror with deterministic framing, not the physical ORRÆNIX Notebook layout.".into(),
            "Timing is warm memory-mapped host timing; cache state, physical I/O traffic, energy, and cold acquisition are unavailable.".into(),
            "Selected-record Merkle proofs establish only membership and bytes against this locally constructed trusted root; they do not establish authority, freshness beyond generation binding, or whole-payload integrity.".into(),
            "All machine and cost conclusions are specific to this host, corpus, task contract and synthetic setup-equivalent-byte assumptions.".into(),
        ],
    };
    Ok(report)
}

fn benchmark_lookup(
    population: &FrozenPopulation,
    packed: &PackedImage,
    index: &RecordIndex,
    build_ns: u64,
) -> LookupTiming {
    let repetitions = 128_usize;
    let mut direct = Vec::with_capacity(31);
    let mut indexed = Vec::with_capacity(31);
    for round in 0..31 {
        let t0 = Instant::now();
        if round % 2 == 0 {
            for _ in 0..repetitions {
                for task in &population.tasks {
                    black_box(packed.direct_lookup_index(black_box(task)));
                }
            }
        } else {
            for _ in 0..repetitions {
                for task in population.tasks.iter().rev() {
                    black_box(packed.direct_lookup_index(black_box(task)));
                }
            }
        }
        direct.push(
            t0.elapsed().as_nanos().min(u64::MAX as u128) as u64
                / (repetitions * population.tasks.len()) as u64,
        );
        let t1 = Instant::now();
        if round % 2 == 0 {
            for _ in 0..repetitions {
                for task in &population.tasks {
                    black_box(index.lookup_index(black_box(task)));
                }
            }
        } else {
            for _ in 0..repetitions {
                for task in population.tasks.iter().rev() {
                    black_box(index.lookup_index(black_box(task)));
                }
            }
        }
        indexed.push(
            t1.elapsed().as_nanos().min(u64::MAX as u128) as u64
                / (repetitions * population.tasks.len()) as u64,
        );
    }
    LookupTiming { direct_warm_mapped:summarize(direct),indexed_warm_mapped:summarize(indexed),index_build_ns:build_ns,
        timing_scope:"31 counterbalanced warm mapped samples; 128 x 48 queries/sample; includes header scan or hash lookup only; excludes cold storage traffic, SHA verification, pack construction and result materialization".into() }
}

fn summarize(mut ns: Vec<u64>) -> TimingSummary {
    ns.sort_unstable();
    let n = ns.len();
    TimingSummary {
        samples: n,
        median_ns_per_task: ns[n / 2],
        p90_ns_per_task: ns[(n * 9 / 10).min(n - 1)],
        min_ns_per_task: ns[0],
    }
}

#[allow(dead_code)]
fn _answer_type(_: &TaskAnswer) {}
