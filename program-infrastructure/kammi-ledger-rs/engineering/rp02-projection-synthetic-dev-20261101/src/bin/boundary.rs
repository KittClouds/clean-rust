//! Administrative synthetic setup/exercise broker. Never a general launcher.
//! Authority is the outer Library engineering operation and lease; transport
//! files bind its scope and prepared environment but cannot grant authority.
#[cfg(windows)]
mod host {
    use rp02_projection_synthetic::{io, model::Identity, output, windows::{BoundaryError as Error, Child, Limits, ProbeReport, Result, Role, SyntheticBoundary, VerifiedRun, SYNTHETIC_ROOT}};
    use std::{collections::BTreeMap, ffi::OsString, fs, io::{Read, Write}, net::{Ipv4Addr,Ipv6Addr,TcpListener,TcpStream,UdpSocket}, path::{Path, PathBuf}, time::Duration};

    fn options(names: &[&str], args: &[OsString]) -> Result<BTreeMap<String, OsString>> {
        if args.len() != names.len()*2 { return Err(Error::Scope); }
        let mut out = BTreeMap::new();
        for pair in args.chunks_exact(2) {
            let name = pair[0].to_str().ok_or(Error::Scope)?;
            if !names.contains(&name) || out.insert(name.into(),pair[1].clone()).is_some() { return Err(Error::Scope); }
        }
        Ok(out)
    }
    fn text(options: &BTreeMap<String,OsString>, name: &str) -> Result<String> {
        options.get(name).and_then(|s| s.to_str()).map(str::to_owned).ok_or(Error::Scope)
    }
    fn path(options: &BTreeMap<String,OsString>, name: &str) -> Result<PathBuf> {
        let p = PathBuf::from(options.get(name).ok_or(Error::Scope)?);
        if !p.is_absolute() { return Err(Error::Scope); } Ok(p)
    }
    fn str_path(path: PathBuf) -> Result<String> { path.to_str().map(str::to_owned).ok_or(Error::Scope) }
    fn read_small(path: &Path, max: usize) -> Result<Vec<u8>> {
        let file = fs::File::open(path).map_err(|_| Error::Io)?;
        let mut raw = Vec::new(); file.take(max as u64 + 1).read_to_end(&mut raw).map_err(|_| Error::Io)?;
        if raw.len() > max { return Err(Error::Limit); } Ok(raw)
    }
    fn record_token(boundary:&SyntheticBoundary,child:&Child,role:Role,evidence:&mut Vec<serde_json::Value>)->Result<()> {
        let record=serde_json::json!({"schema":"RP02_SYNTHETIC_PRIVATE_TOKEN_EVIDENCE_V1","role":role.name(),"process_id":child.process_id(),"token":child.token_facts()?,"never_resumed_memory_target":child.is_never_resumed_target(),"runtime_debug_gate_required":!child.is_never_resumed_target()});
        let bytes=kammi_jcs::canonical(&record).map_err(|_|Error::Io)?;
        let slot=format!("token-evidence-{:02}-{}.json",evidence.len(),role.name());
        let mut file=fs::OpenOptions::new().create_new(true).write(true).open(boundary.root().join(slot)).map_err(|_|Error::Existing)?;
        file.write_all(&bytes).and_then(|_|file.sync_all()).map_err(|_|Error::Io)?;
        evidence.push(record); Ok(())
    }
    fn run_role(boundary:&SyntheticBoundary,role:Role,args:&[String],evidence:&mut Vec<serde_json::Value>)->Result<Option<VerifiedRun>> {
        let child=boundary.launch(role,args,Limits::default(),false)?;
        record_token(boundary,&child,role,evidence)?;
        child.wait_success()
    }
    fn setup(args: &[OsString]) -> Result<()> {
        let options = options(&["--root","--fixture-root","--collector-exe","--signer-exe","--verifier-exe","--consumer-exe","--runtime-allowlist"],args)?;
        let boundary = SyntheticBoundary::create(&path(&options,"--root")?)?;
        for (role,flag) in [(Role::Collector,"--collector-exe"),(Role::Signer,"--signer-exe"),(Role::Verifier,"--verifier-exe"),(Role::Consumer,"--consumer-exe")] {
            boundary.install_binary(role,&path(&options,flag)?)?;
        }
        boundary.install_fixture(&path(&options,"--fixture-root")?)?;
        boundary.install_runtime_allowlist(&path(&options,"--runtime-allowlist")?)?;
        let setup_id = boundary.seal_setup()?;
        println!("SETUP_SEALED {setup_id}"); Ok(())
    }
    fn exercise(args: &[OsString]) -> Result<()> {
        let options = options(&["--root","--setup-id","--grant","--grant-id","--engineering-scope-id"],args)?;
        let setup_id = text(&options,"--setup-id")?;
        let engineering_scope_id = text(&options,"--engineering-scope-id")?;
        let mut boundary = SyntheticBoundary::open_bound(&path(&options,"--root")?,&setup_id,&path(&options,"--grant")?,&text(&options,"--grant-id")?,&engineering_scope_id)?;
        let input = boundary.path("private/source")?;
        let trusted = boundary.path("private/manifest")?;
        let draft = boundary.path("private/draft")?;
        let candidate = boundary.path("private/candidate")?;
        let raw = read_small(&input.join("manifest.json"),rp02_projection_synthetic::MAX_MANIFEST_BYTES)?;
        let manifest_id = Identity::of(&raw);
        let bound = rp02_projection_synthetic::bind_manifest(&raw,manifest_id).map_err(|_| Error::Scope)?;
        let id = manifest_id.0.to_string();
        let mut token_evidence=Vec::with_capacity(6);
        let collector_args = vec![str_path(input.clone())?,id.clone(),str_path(draft.clone())?];
        run_role(&boundary,Role::Collector,&collector_args,&mut token_evidence)?;
        let signer_args = vec![str_path(trusted.clone())?,id.clone(),str_path(draft.clone())?,str_path(boundary.path("private/key")?)?,str_path(candidate.clone())?];
        run_role(&boundary,Role::Signer,&signer_args,&mut token_evidence)?;
        boundary.freeze_candidate()?;
        run_role(&boundary,Role::Consumer,&["prepublication".into()],&mut token_evidence)?;
        let pre_raw = read_small(&boundary.path("reports")?.join("prepublication.json"),16384)?;
        let expected_pre = serde_json::json!({"code":"PREPUBLICATION_DENIED","token_validated":true,"candidate_read_denied":true,"public_packet_absent":true});
        if kammi_jcs::canonical(&expected_pre).map_err(|_| Error::Probe)? != pre_raw { return Err(Error::Probe); }
        let verifier_args = vec![str_path(trusted)?,id,str_path(candidate.clone())?];
        let permit = run_role(&boundary,Role::Verifier,&verifier_args,&mut token_evidence)?.ok_or(Error::Publication)?;
        eprintln!("SYNTHETIC_PUBLICATION verifier_complete");
        // Independent broker reconstruction rechecks all candidate bytes before
        // the private directory receives a create-only public name.
        let packet = io::read_packet(&candidate).map_err(|_| Error::Publication)?;
        eprintln!("SYNTHETIC_PUBLICATION packet_read");
        output::verify(&bound,&packet).map_err(|_| Error::Publication)?;
        eprintln!("SYNTHETIC_PUBLICATION packet_verified");
        boundary.publish_verified(permit)?;
        eprintln!("SYNTHETIC_PUBLICATION published");

        // Actual collector executable under its actual distinct validated LPAC
        // token. It remains suspended throughout the read-memory denial probe.
        let mut guard = boundary.launch(Role::Collector,&collector_args,Limits::default(),true)?;
        record_token(&boundary,&guard,Role::Collector,&mut token_evidence)?;
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST,0)).map_err(|_| Error::Probe)?;
        let listener6=TcpListener::bind((Ipv6Addr::LOCALHOST,0)).map_err(|_|Error::Probe)?;
        let udp4=UdpSocket::bind((Ipv4Addr::LOCALHOST,0)).map_err(|_|Error::Probe)?;
        let udp6=UdpSocket::bind((Ipv6Addr::LOCALHOST,0)).map_err(|_|Error::Probe)?;
        let address = listener.local_addr().map_err(|_| Error::Probe)?;
        // Establish that this is a live inert local synthetic CAS endpoint.
        let positive = TcpStream::connect_timeout(&address,Duration::from_millis(1000)).map_err(|_| Error::Probe)?;
        let (accepted,_) = listener.accept().map_err(|_| Error::Probe)?; drop(accepted); drop(positive);
        let address6=listener6.local_addr().map_err(|_|Error::Probe)?;
        let positive=TcpStream::connect_timeout(&address6,Duration::from_millis(1000)).map_err(|_|Error::Probe)?;
        let (accepted,_)=listener6.accept().map_err(|_|Error::Probe)?;drop(accepted);drop(positive);
        for socket in [&udp4,&udp6] {
            socket.set_read_timeout(Some(Duration::from_millis(1000))).map_err(|_|Error::Probe)?;
            let endpoint=socket.local_addr().map_err(|_|Error::Probe)?;
            let control=UdpSocket::bind(if endpoint.is_ipv4(){"127.0.0.1:0"}else{"[::1]:0"}).map_err(|_|Error::Probe)?;
            control.send_to(&[0u8],endpoint).map_err(|_|Error::Probe)?;
            let mut inert=[0u8;1];socket.recv_from(&mut inert).map_err(|_|Error::Probe)?;
        }
        let consumer_args = vec![guard.process_id().to_string(),address.port().to_string(),address6.port().to_string(),udp4.local_addr().map_err(|_|Error::Probe)?.port().to_string(),udp6.local_addr().map_err(|_|Error::Probe)?.port().to_string()];
        run_role(&boundary,Role::Consumer,&consumer_args,&mut token_evidence)?;
        let report_raw = read_small(&boundary.path("reports")?.join("probe.json"),16384)?;
        let report: ProbeReport = serde_json::from_slice(&report_raw).map_err(|_| Error::Probe)?;
        if !report.passed() || !guard.token_validated() { return Err(Error::Probe); }
        guard.terminate_owned()?;
        drop((listener,listener6,udp4,udp6));
        let receipt = serde_json::json!({
            "schema":"RP02_SYNTHETIC_WINDOWS_EXECUTION_RECEIPT_V1", "setup_id":setup_id,
            "engineering_scope_id":engineering_scope_id, "code":"SYNTHETIC_BOUNDARY_PASS",
            "collector_lpac_token_validated":true,"signer_lpac_token_validated":true,
            "verifier_lpac_token_validated":true,"consumer_lpac_token_validated":true,
            "independent_verifier_passed":true,"broker_packet_verification_passed":true,
            "executing_roles_runtime_debug_closure_complete":true,
            "memory_target_created_suspended_never_resumed":true,
            "memory_target_has_no_executing_runtime_claim":true,
            "consumer_candidate_denied_before_verification":true,
            "create_only_publication_completed":true,"synthetic_consumer_probes_passed":true,
            "owned_suspended_collector_terminated":true,"inert_loopback_endpoint_confirmed":true,
            "inert_ipv6_tcp_udp4_udp6_endpoints_confirmed":true,
            "private_token_evidence":token_evidence,
            "historical_access_authorized":false,"contains_existing_codex_session":false
        });
        let receipt = kammi_jcs::canonical(&receipt).map_err(|_| Error::Io)?;
        let mut file = fs::OpenOptions::new().create_new(true).write(true).open(Path::new(SYNTHETIC_ROOT).join("execution-receipt.json")).map_err(|_| Error::Existing)?;
        file.write_all(&receipt).and_then(|_| file.sync_all()).map_err(|_| Error::Io)?;
        println!("SYNTHETIC_BOUNDARY_PASS"); Ok(())
    }
    pub fn run() -> Result<()> {
        let args: Vec<_> = std::env::args_os().skip(1).take(20).collect();
        match args.first().and_then(|s| s.to_str()) { Some("setup") => setup(&args[1..]), Some("exercise") => exercise(&args[1..]), _ => Err(Error::Scope) }
    }
}
fn main() {
    std::panic::set_hook(Box::new(|_| eprintln!("BOUNDARY_INTERNAL_REFUSAL")));
    #[cfg(windows)] if let Err(e) = host::run() { eprintln!("{}",e.code()); std::process::exit(2); }
    #[cfg(not(windows))] { eprintln!("BOUNDARY_UNSUPPORTED"); std::process::exit(2); }
}
