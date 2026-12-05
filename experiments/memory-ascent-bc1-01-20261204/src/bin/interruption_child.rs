use std::path::PathBuf;

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput};

fn change() -> ChangeSet {
    ChangeSet {
        commit_id: "interrupted-commit".into(),
        idempotency_key: "interrupted-idempotency-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "interrupted-resource".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "interrupted-revision".into(),
                format_id: "application/octet-stream".into(),
                schema_id: "raw/v1".into(),
                payload: vec![0, 255, 1, 0, 42],
            },
        }],
        relations: vec![],
    }
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let stage = args
        .next()
        .and_then(|value| value.into_string().ok())
        .unwrap_or_default();
    let path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| std::process::exit(2));
    let mut database = Database::open(path).unwrap_or_else(|_| std::process::exit(3));
    match stage.as_str() {
        "before-commit" => {
            let _ = database.apply_change_crash_before_commit(&change());
        }
        "after-commit-before-ack" => {
            database
                .apply_change(&change())
                .unwrap_or_else(|_| std::process::exit(4));
            std::process::abort();
        }
        _ => std::process::exit(2),
    }
}
