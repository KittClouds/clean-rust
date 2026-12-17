use orraea_foundation::*;
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args_os().nth(1).ok_or("owner profile required")?;
    let cfg: serde_json::Value = serde_json::from_slice(&std::fs::read(path)?)?;
    let mut db = Database::open(std::path::Path::new(
        cfg["database"].as_str().ok_or("database")?,
    ))?;
    let owner = RequestActor {
        domain_id: "library".into(),
        principal_id: cfg["principal"].as_str().ok_or("principal")?.into(),
    };
    let replay = db.change_membership(
        &owner,
        &MembershipChange {
            event_id: "register-service-v1".into(),
            domain_id: "library".into(),
            principal_id: "orraenix-library-registrar-v1".into(),
            principal_kind: PrincipalKind::Service,
            role: MemberRole::Agent,
            scopes: vec!["library:read".into(), "library:write".into()],
            active: true,
            idempotency_key: "register-service-v1".into(),
            commit_id: "c-register-service-v1".into(),
        },
    )?;
    println!("Membership replay {replay}");
    Ok(())
}
