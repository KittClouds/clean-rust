use std::path::PathBuf;

use memory_ascent_bc1_03::{
    ChangeSet, Database, ResourceHeadExpectation, ResourceMutation, RevisionInput,
};

fn change() -> ChangeSet {
    ChangeSet {
        commit_id: "gateway-interrupted-commit".into(),
        idempotency_key: "gateway-interrupted-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "interrupted:resource".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "interrupted:revision-1".into(),
                format_id: "application/octet-stream".into(),
                schema_id: "bc1-03-interruption/v1".into(),
                payload: vec![0, 255, 1, 0, 42],
            },
        }],
        relations: vec![],
    }
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let mode = args
        .next()
        .and_then(|value| value.into_string().ok())
        .unwrap_or_default();
    let path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| std::process::exit(2));
    let mut db = Database::open(path).unwrap_or_else(|_| std::process::exit(3));
    let mutation = change();
    let expected_heads = [ResourceHeadExpectation::new(
        "interrupted:resource",
        None::<String>,
    )];
    match mode.as_str() {
        "before-commit" => {
            let _ = db.apply_change_with_read_set_crash_before_commit(&mutation, &expected_heads);
        }
        "after-commit-before-ack" => {
            db.apply_change_with_read_set(&mutation, &expected_heads)
                .unwrap_or_else(|_| std::process::exit(4));
            std::process::abort();
        }
        _ => std::process::exit(2),
    }
}
