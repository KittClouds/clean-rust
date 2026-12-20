use std::{env, path::PathBuf, process::ExitCode};

use memory_ascent_bc1_03::{AuthorizationPolicy, Database, WriteScope, run_stdio};

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("bc1-03-gateway: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut database = None::<PathBuf>;
    let mut policy = AuthorizationPolicy::ReadOnly;
    let mut scope_id = String::new();
    let mut resource_prefix = String::new();
    let mut args = env::args_os().skip(1);
    while let Some(argument) = args.next() {
        let name = argument.to_string_lossy();
        match name.as_ref() {
            "--database" => {
                database = Some(PathBuf::from(
                    args.next().ok_or("--database requires a path")?,
                ))
            }
            "--policy" => {
                let value = args.next().ok_or("--policy requires read-only or writer")?;
                policy = match value.to_string_lossy().as_ref() {
                    "read-only" => AuthorizationPolicy::ReadOnly,
                    "writer" => AuthorizationPolicy::Writer,
                    _ => return Err("--policy must be read-only or writer".into()),
                };
            }
            "--write-scope-id" => {
                scope_id = args
                    .next()
                    .ok_or("--write-scope-id requires a value")?
                    .to_string_lossy()
                    .into_owned()
            }
            "--write-resource-prefix" => {
                resource_prefix = args
                    .next()
                    .ok_or("--write-resource-prefix requires a value")?
                    .to_string_lossy()
                    .into_owned()
            }
            "--help" | "-h" => {
                println!(
                    "Usage: bc1-03-gateway --database <path> [--policy read-only|writer] [--write-scope-id ID --write-resource-prefix PREFIX]\nProtocol: newline-delimited MCP JSON-RPC over stdin/stdout; diagnostics go to stderr."
                );
                return Ok(());
            }
            _ => return Err(format!("unknown argument: {name}")),
        }
    }
    let path = database.ok_or("--database is required")?;
    if policy == AuthorizationPolicy::Writer && (scope_id.is_empty() || resource_prefix.is_empty())
    {
        return Err("writer policy requires both launch-bound scope ID and resource prefix".into());
    }
    if policy == AuthorizationPolicy::ReadOnly
        && (!scope_id.is_empty() || !resource_prefix.is_empty())
    {
        return Err("write scope arguments are not accepted under read-only policy".into());
    }
    let db = Database::open(path).map_err(|error| error.to_string())?;
    run_stdio(
        db,
        policy,
        WriteScope {
            scope_id,
            resource_prefix,
        },
    )
    .map_err(|error| error.to_string())
}
