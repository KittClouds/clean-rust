use std::{env, path::PathBuf, process};

use orraea_foundation::{
    Database, DatabaseMemoryExt, DomainDefinition, DomainKind, IsolationMode, MemberRole,
    MembershipChange, PrincipalKind, RequestActor,
};

const PRINCIPAL: &str = "orraenix-gemini-agent";
const OWNER: &str = "orraenix-local-owner";

fn main() {
    if let Err(error) = run() {
        eprintln!("provisioner refused: {error}");
        process::exit(2);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args().skip(1);
    let mut apply = false;
    let mut fixture = false;
    let mut database = None;
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--apply" => apply = true,
            "--fixture" => fixture = true,
            "--database" => database = args.next().map(PathBuf::from),
            _ => return Err(format!("unknown argument: {arg}").into()),
        }
    }
    let database = database.ok_or("--database is required")?;
    let mut db = Database::open(&database)?;
    if fixture {
        let domains = [
            ("library", DomainKind::ScientificLibrary, "Synthetic Library"),
            ("notebook", DomainKind::ScientistNotebook, "Synthetic Notebook"),
            ("foxglove", DomainKind::Foxglove, "Synthetic Foxglove"),
            ("agent", DomainKind::AgentMemory, "Synthetic Agent Memory"),
        ];
        for (id, kind, name) in domains {
            db.create_domain(&DomainDefinition {
                domain_id: id.into(),
                kind,
                display_name: name.into(),
                isolation: IsolationMode::SharedDatabase,
                policy_version: 1,
                owner_principal_id: OWNER.into(),
                owner_kind: PrincipalKind::Human,
                idempotency_key: format!("fixture:create-domain:{id}"),
                commit_id: format!("fixture:domain-commit:{id}"),
            })?;
        }
        apply = true;
    }
    let grants = [
        ("library", MemberRole::Reader, vec!["library:read"]),
        ("notebook", MemberRole::Editor, vec!["notebook:read", "notebook:write"]),
        ("foxglove", MemberRole::Reader, vec!["foxglove:read"]),
        ("agent", MemberRole::Reader, vec!["agent:read"]),
    ];
    if !apply {
        println!("DRY RUN: would grant {PRINCIPAL} read access to Library, Foxglove, and Agent Memory; Notebook read/write only.");
        println!("No authority or functional-execution scope is included.");
        return Ok(());
    }
    for (domain, role, scopes) in grants {
        let actor = RequestActor { principal_id: OWNER.into(), domain_id: domain.into() };
        let change = MembershipChange {
            event_id: format!("gemini-r01:{domain}:membership-v1"),
            domain_id: domain.into(),
            principal_id: PRINCIPAL.into(),
            principal_kind: PrincipalKind::Agent,
            role,
            scopes: scopes.into_iter().map(str::to_owned).collect(),
            active: true,
            idempotency_key: format!("gemini-r01:{domain}:grant-v1"),
            commit_id: format!("gemini-r01:{domain}:commit-v1"),
        };
        let replayed = db.change_membership(&actor, &change)?;
        println!("{domain}: {}", if replayed { "existing idempotent grant" } else { "grant committed" });
    }
    Ok(())
}
