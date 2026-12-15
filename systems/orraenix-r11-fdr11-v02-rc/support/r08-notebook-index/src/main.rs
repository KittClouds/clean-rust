use orraea_foundation::{Database, DatabaseMemoryExt, RequestActor};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos();
    let mut db = Database::open(std::path::PathBuf::from(
        "D:/orraenix-workbench-r02/orraenix.sqlite",
    ))?;
    let actor = RequestActor {
        domain_id: "notebook".into(),
        principal_id: "orraenix-local-owner".into(),
    };
    let rows = db.list_records(&actor, "notebook", None, None, 10_000)?;
    if rows.is_empty() || rows.len() >= 10_000 {
        return Err("incomplete notebook census".into());
    }
    let stats = orraea_recall::build_domain_representations(
        &mut db,
        &actor,
        &format!("r08-{nonce}"),
        None,
        false,
    )?;
    println!("{stats:?}");
    Ok(())
}

