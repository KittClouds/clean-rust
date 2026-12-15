use orraea_foundation::{Database, RequestActor};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut db = Database::open(std::path::PathBuf::from(
        std::env::args_os().nth(1).unwrap(),
    ))?;
    let actor = RequestActor {
        domain_id: "foxglove".into(),
        principal_id: "orraenix-local-owner".into(),
    };
    let stats = orraea_recall::build_domain_representations(
        &mut db,
        &actor,
        &std::env::args()
            .nth(2)
            .ok_or("generation suffix required")?,
        None,
        false,
    )?;
    println!("{stats:?}");
    Ok(())
}
