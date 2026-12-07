use std::{
    env,
    ffi::OsString,
    io::{self, BufReader, BufWriter},
    path::PathBuf,
    process::ExitCode,
};

use bc1_03_numerical_gateway::{
    CompositeServer, JOB_MEMORY_LIMIT_BYTES, SUCCESSOR_SERVER_NAME, SUCCESSOR_SERVER_VERSION,
    enforce_memory_ceiling, serve,
};
use memory_ascent_bc1_03::{AuthorizationPolicy, Database, WriteScope};
use memory_ascent_vector::NativeVectorOrgan;
use serde_json::json;

struct Options {
    database: Option<PathBuf>,
    policy: AuthorizationPolicy,
    scope_id: String,
    resource_prefix: String,
    numerical_store: Option<PathBuf>,
    job_self_test: bool,
    help: bool,
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("{SUCCESSOR_SERVER_NAME}: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let options = parse_args(env::args_os().skip(1))?;
    if options.help {
        println!(
            "Usage: bc1-03-numerical-gateway --database <path> [--policy read-only|writer] [--write-scope-id ID --write-resource-prefix PREFIX] [--numerical-store <path>]\n\
             Also: --job-self-test prints the Job-object ceiling receipt and exits.\n\
             Protocol: newline-delimited MCP JSON-RPC over stdin/stdout; diagnostics go to stderr."
        );
        return Ok(());
    }

    // Fail closed: the memory ceiling is applied before any store is opened or any frame is read.
    let (_job, receipt) = enforce_memory_ceiling(JOB_MEMORY_LIMIT_BYTES)
        .map_err(|error| format!("fail closed: {error}"))?;
    if options.job_self_test {
        let report = json!({
            "receipt": "BC1-03-NUMERICAL-GATEWAY-JOB-SELF-TEST",
            "server": SUCCESSOR_SERVER_NAME,
            "version": SUCCESSOR_SERVER_VERSION,
            "job_memory_limit_bytes": receipt.limit_bytes,
            "process_in_job": receipt.process_in_job,
            "limit_read_back_bytes": receipt.limit_read_back_bytes,
            "small_commit_bytes": receipt.small_commit_bytes,
            "small_commit_succeeded": receipt.small_commit_succeeded,
            "over_limit_commit_bytes": receipt.over_limit_commit_bytes,
            "over_limit_commit_refused": receipt.over_limit_commit_refused,
            "over_limit_win32_error": receipt.over_limit_win32_error,
        });
        println!("{report}");
        return Ok(());
    }
    eprintln!(
        "job-memory-ceiling: limit_bytes={} process_in_job={} over_limit_refused={}",
        receipt.limit_bytes, receipt.process_in_job, receipt.over_limit_commit_refused
    );

    let path = options.database.ok_or("--database is required")?;
    if options.policy == AuthorizationPolicy::Writer
        && (options.scope_id.is_empty() || options.resource_prefix.is_empty())
    {
        return Err("writer policy requires both launch-bound scope ID and resource prefix".into());
    }
    if options.policy == AuthorizationPolicy::ReadOnly
        && (!options.scope_id.is_empty() || !options.resource_prefix.is_empty())
    {
        return Err("write scope arguments are not accepted under read-only policy".into());
    }
    let db = Database::open(path).map_err(|error| error.to_string())?;

    let numerical = match options.numerical_store {
        Some(store) => {
            if !store.exists() {
                return Err(
                    "numerical store must already exist; the gateway never creates one".into(),
                );
            }
            Some(
                NativeVectorOrgan::open(&store)
                    .map_err(|error| format!("numerical store: {error}"))?,
            )
        }
        None => None,
    };

    let mut server = CompositeServer::new(
        db,
        options.policy,
        WriteScope {
            scope_id: options.scope_id,
            resource_prefix: options.resource_prefix,
        },
        numerical,
    );
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut input = BufReader::new(stdin.lock());
    let mut output = BufWriter::new(stdout.lock());
    serve(&mut server, &mut input, &mut output).map_err(|error| error.to_string())
}

fn parse_args(args: impl Iterator<Item = OsString>) -> Result<Options, String> {
    let mut options = Options {
        database: None,
        policy: AuthorizationPolicy::ReadOnly,
        scope_id: String::new(),
        resource_prefix: String::new(),
        numerical_store: None,
        job_self_test: false,
        help: false,
    };
    let mut args = args;
    while let Some(argument) = args.next() {
        let name = argument.to_string_lossy().into_owned();
        match name.as_str() {
            "--database" => {
                options.database = Some(PathBuf::from(next_value(&mut args, "--database")?))
            }
            "--policy" => {
                let value = next_text(&mut args, "--policy")?;
                options.policy = match value.as_str() {
                    "read-only" => AuthorizationPolicy::ReadOnly,
                    "writer" => AuthorizationPolicy::Writer,
                    _ => return Err("--policy must be read-only or writer".into()),
                };
            }
            "--write-scope-id" => options.scope_id = next_text(&mut args, "--write-scope-id")?,
            "--write-resource-prefix" => {
                options.resource_prefix = next_text(&mut args, "--write-resource-prefix")?
            }
            "--numerical-store" => {
                options.numerical_store =
                    Some(PathBuf::from(next_value(&mut args, "--numerical-store")?))
            }
            "--job-self-test" => options.job_self_test = true,
            "--help" | "-h" => options.help = true,
            _ => return Err(format!("unknown argument: {name}")),
        }
    }
    Ok(options)
}

fn next_value(args: &mut impl Iterator<Item = OsString>, flag: &str) -> Result<OsString, String> {
    args.next()
        .ok_or_else(|| format!("{flag} requires a value"))
}

fn next_text(args: &mut impl Iterator<Item = OsString>, flag: &str) -> Result<String, String> {
    next_value(args, flag).map(|value| value.to_string_lossy().into_owned())
}
