use orraea_foundation::{
    Database, DatabaseMemoryExt, DomainDefinition, DomainKind, IsolationMode, MemberRole,
    MembershipChange, PrincipalKind, RequestActor,
};
use serde_json::json;
use std::{env, fs, path::PathBuf};

const OWNER: &str = "orraenix-local-owner";
const WEB_AGENT: &str = "orraenix-website-agent";
const DOMAINS: &[(&str, DomainKind, &str)] = &[
    ("library", DomainKind::ScientificLibrary, "Library"),
    (
        "notebook",
        DomainKind::ScientistNotebook,
        "Scientist Notebook",
    ),
    ("foxglove", DomainKind::Foxglove, "Foxglove"),
    ("agent", DomainKind::AgentMemory, "Agent Memory"),
];

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args_os().skip(1);
    let root = PathBuf::from(
        args.next()
            .ok_or("pass the path to a new workspace directory")?,
    );
    if args.next().is_some() || !root.is_absolute() {
        return Err("supply one absolute path to a new workspace directory".into());
    }
    fs::create_dir(&root)?;
    let db_path = root.canonicalize()?.join("orraenix.sqlite");
    let mut db = Database::open(&db_path)?;
    for &(domain, kind, name) in DOMAINS {
        db.create_domain(&DomainDefinition {
            domain_id: domain.into(),
            kind,
            display_name: name.into(),
            isolation: IsolationMode::SharedDatabase,
            policy_version: 1,
            owner_principal_id: OWNER.into(),
            owner_kind: PrincipalKind::Human,
            idempotency_key: format!("workbench-r02-domain-{domain}"),
            commit_id: format!("c-workbench-r02-domain-{domain}"),
        })?;
        let mut scopes = vec![format!("{domain}:read")];
        let role = if domain == "notebook" {
            scopes.push("notebook:write".into());
            MemberRole::Editor
        } else {
            MemberRole::Reader
        };
        db.change_membership(
            &RequestActor {
                domain_id: domain.into(),
                principal_id: OWNER.into(),
            },
            &MembershipChange {
                event_id: format!("workbench-r02-agent-{domain}"),
                domain_id: domain.into(),
                principal_id: WEB_AGENT.into(),
                principal_kind: PrincipalKind::Agent,
                role,
                scopes,
                active: true,
                idempotency_key: format!("workbench-r02-agent-{domain}"),
                commit_id: format!("c-workbench-r02-agent-{domain}"),
            },
        )?;
    }
    let domains: Vec<_> = DOMAINS.iter().map(|entry| entry.0).collect();
    let profiles = [
        ("local-owner.json", OWNER, domains.clone()),
        ("website-agent.json", WEB_AGENT, vec!["notebook"]),
    ];
    for (file, principal, writable) in profiles {
        let host = json!({"database": db_path, "principal": principal, "domains": domains,
                         "writable": writable, "allow_functional_execution": false});
        fs::write(root.join(file), serde_json::to_vec_pretty(&host)?)?;
    }
    println!(
        "{}",
        json!({"database": db_path, "domains": domains, "website_write_domains": ["notebook"],
                         "website_principal": WEB_AGENT, "fixture_imported": false})
    );
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
