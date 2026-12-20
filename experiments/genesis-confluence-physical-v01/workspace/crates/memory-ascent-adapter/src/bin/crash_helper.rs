use std::env;
use std::path::PathBuf;

use genesis_core::{PhysicalFormat, PhysicalProfileId, SUPPORTED_CONFIGURATION_ID};
use memory_ascent_adapter::{
    ingest_source_population, prepare_generation, publish_generation_crash_before_commit,
    HostSourceDocument, PrepareGenerationRequest,
};
use memory_ascent_bc1::{Database, RevisionRef};

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() != 1 {
        eprintln!("usage: ma-crash-helper <db_path>");
        std::process::exit(2);
    }
    let db_path = PathBuf::from(&args[0]);
    let mut db = Database::open(&db_path).expect("open db");
    let docs = vec![HostSourceDocument {
        namespace: "crash".into(),
        resource_id: "src:crash-doc".into(),
        revision_id: "crash-r1".into(),
        doc_id: 1,
        numeric_revision_id: 1,
        title: "Crash resilience".into(),
        text: "Atomic transaction aborts leave Memory Ascent intact.".into(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }];
    let pop = RevisionRef::new("pop:crash", "pop-crash-r1");
    let (_, desc) = ingest_source_population(
        &mut db,
        pop.clone(),
        None,
        &docs,
        "commit-crash-ingest",
        "idem-crash-ingest",
    )
    .expect("ingest succeeds");

    let prep = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: RevisionRef::new("genesis.gen:crash", "gen-crash-r1"),
            expected_generation: None,
            representation: RevisionRef::new("genesis.repr:crash", "repr-crash-r1"),
            expected_representation: None,
            active_resource_id: "genesis.active:crash".into(),
            expected_active: None,
            population: pop,
            logical_generation_id: "crash-gen-01".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 64 * 1024 * 1024,
            doc_metadata: desc,
            supersedes_generation: None,
            commit_id: "commit-crash-pub".into(),
            idempotency_key: "idem-crash-pub".into(),
        },
    )
    .expect("prepare out-of-tx succeeds");

    // Aborts inside BEGIN IMMEDIATE transaction right before COMMIT.
    let _ = publish_generation_crash_before_commit(&mut db, &prep);
}
