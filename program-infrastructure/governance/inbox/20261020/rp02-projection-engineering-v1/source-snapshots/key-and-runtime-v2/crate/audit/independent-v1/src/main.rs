//! Authoring only until separately registered execution. Local transport is not authority.
mod core;
mod evidence;
mod fixture;
use serde::{Deserialize,Serialize};
use std::{fs::{self,OpenOptions},io::Write,path::{Path,PathBuf}};

const CASES:[&str;36]=[
    "A1","A2","A3","A4","A5","A6","B1","B2","B3","B4","B5","B6",
    "C1","C2","C3","C4","C5","C6","D1","D2","D3","D4","D5","D6",
    "E1","E2","E3","E4","E5","E6","F1","F2","F3","F4","F5","F6",
];
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Scope {
    schema:String,
    synthetic_only:bool,
    // A transport check only. The calling Chief must first validate the real
    // Library grant/lease. This program cannot mint or approve that authority.
    authority_grant_id:String,
    audit_source_closure_id:String,
    implementation_source_closure_id:String,
    runtime_closure_id:String,
    pure_core_execution_authorized:bool,
    evidence_inspection_authorized:bool,
    evidence_root:PathBuf,
    new_output:PathBuf,
    source_files:Vec<SourceFile>,
    evidence_files:Vec<evidence::ScopedEvidence>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SourceFile { absolute_path:PathBuf,identity:String,max_bytes:usize }
#[derive(Serialize)]
struct Row {
    case_id:&'static str,
    pure_core_probe:&'static str,
    original_evidence:&'static str,
    status:&'static str,
}
#[derive(Serialize)]
struct Receipt {
    schema:&'static str,
    scope_transport_id:String,
    authority_grant_id:String,
    audit_source_closure_id:String,
    implementation_source_closure_id:String,
    runtime_closure_id:String,
    authoring_host_is_trusted:bool,
    consumer_role_actions_performed:bool,
    historical_access_performed:bool,
    declared_families:usize,
    pure_core_passed:usize,
    failed:usize,
    incomplete:usize,
    security_certification_issued:bool,
    rows:Vec<Row>,
    evidence:Vec<evidence::EvidenceFact>,
}
fn valid_id(v:&str)->bool{kammi_jcs::Sha256Id::parse(v).is_ok()}
fn read(path:&Path,max:usize)->Result<Vec<u8>,()> {
    if !evidence::plain_chain(path){return Err(());}
    let m=fs::metadata(path).map_err(|_|())?;
    if !m.is_file() || m.len()>max as u64{return Err(());}
    let raw=fs::read(path).map_err(|_|())?;
    if raw.len()>max || raw.len() as u64!=m.len(){return Err(());}Ok(raw)
}
fn source_gate(scope:&Scope)->Result<(),()> {
    // Synthetic prototype and JCS source ONLY. Never accept manifests pointing
    // into governance histories, private CAS, user profiles or signing slots.
    let roots=[Path::new(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-projection-v1"),
        Path::new(r"C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\crates\kammi-jcs")];
    if scope.source_files.is_empty() || scope.source_files.len()>128{return Err(());}
    let mut seen=std::collections::BTreeSet::new();
    for f in &scope.source_files {
        if !roots.iter().any(|root|f.absolute_path.starts_with(root))
            || !seen.insert(f.absolute_path.clone()) || !valid_id(&f.identity)
            || !(1..=2*1024*1024).contains(&f.max_bytes){return Err(());}
        let extension=f.absolute_path.extension().and_then(|s|s.to_str());
        if !matches!(extension,Some("rs"|"toml"|"lock"|"md")){return Err(());}
        let raw=read(&f.absolute_path,f.max_bytes)?;
        if kammi_jcs::raw_id(&raw).to_string()!=f.identity{return Err(());}
    }Ok(())
}
fn operation()->Result<i32,()> {
    let args:Vec<_>=std::env::args_os().skip(1).take(3).collect();
    if args.len()!=2{return Err(());}
    let scope_path=PathBuf::from(&args[0]);let expected=args[1].to_str().ok_or(())?;
    if !valid_id(expected){return Err(());}
    let raw=read(&scope_path,262144)?;
    if kammi_jcs::raw_id(&raw).to_string()!=expected{return Err(());}
    let value=kammi_jcs::strict_json(&raw).map_err(|_|())?;
    let scope:Scope=serde_json::from_value(value).map_err(|_|())?;
    if scope.schema!="RP02_INDEPENDENT_AUDIT_TRANSPORT_V1" || !scope.synthetic_only
        || !scope.pure_core_execution_authorized
        || ![&scope.authority_grant_id,&scope.audit_source_closure_id,&scope.implementation_source_closure_id,&scope.runtime_closure_id]
            .iter().all(|id|valid_id(id)) {return Err(());}
    source_gate(&scope)?;
    if !scope.new_output.is_absolute() || scope.new_output.exists()
        || !scope.new_output.starts_with(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\independent-audit-v1")
        || !evidence::plain_chain(scope.new_output.parent().ok_or(())?) {return Err(());}
    if scope.evidence_files.len()>128 || (!scope.evidence_inspection_authorized && !scope.evidence_files.is_empty()) {return Err(());}
    if scope.evidence_inspection_authorized && (!scope.evidence_root.is_absolute()
        || !scope.evidence_root.starts_with(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\independent-audit-v1")
        || !evidence::plain_chain(&scope.evidence_root)){return Err(());}
    if scope.evidence_files.iter().any(|f|!CASES.contains(&f.case_id.as_str())){return Err(());}
    // Create-only receipt directory. No retries can silently overwrite failures.
    fs::create_dir(&scope.new_output).map_err(|_|())?;
    let evidence=if scope.evidence_inspection_authorized {
        evidence::read(&scope.evidence_root,&scope.evidence_files)
    }else{Vec::new()};
    let mut rows=Vec::with_capacity(36);let mut passed=0;let mut failed=0;let mut incomplete=0;
    for case in CASES {
        let probe=std::panic::catch_unwind(||core::run(case));
        let core=match probe {Ok(Some(true))=>{passed+=1;"PASS"},Ok(None)=>"NOT_PERFORMED",_=>"FAIL"};
        let facts:Vec<_>=evidence.iter().filter(|f|f.case_id==case).collect();
        let bad=facts.iter().any(|f|f.status!="ORIGINAL_BYTES_BOUND_REVIEW_REQUIRED");
        let original=if facts.is_empty(){"MISSING"}else if bad{"INVALID"}else{"BOUND_REVIEW_REQUIRED"};
        let status=if core=="FAIL" || bad{failed+=1;"FAIL"}
            else if evidence::needs_originals(case) || core=="NOT_PERFORMED"{incomplete+=1;"INCOMPLETE"}
            else{"PASS_CORE_ONLY"};
        rows.push(Row{case_id:case,pure_core_probe:core,original_evidence:original,status});
    }
    let receipt=Receipt {
        schema:"RP02_INDEPENDENT_AUDIT_DRIVER_RECEIPT_V1",scope_transport_id:expected.into(),
        authority_grant_id:scope.authority_grant_id,audit_source_closure_id:scope.audit_source_closure_id,
        implementation_source_closure_id:scope.implementation_source_closure_id,runtime_closure_id:scope.runtime_closure_id,
        authoring_host_is_trusted:true,consumer_role_actions_performed:false,historical_access_performed:false,
        declared_families:36,pure_core_passed:passed,failed,incomplete,security_certification_issued:false,rows,evidence,
    };
    let value=serde_json::to_value(&receipt).map_err(|_|())?;
    let bytes=kammi_jcs::canonical(&value).map_err(|_|())?;
    let mut file=OpenOptions::new().create_new(true).write(true).open(scope.new_output.join("driver-receipt.json")).map_err(|_|())?;
    file.write_all(&bytes).and_then(|_|file.sync_all()).map_err(|_|())?;
    Ok(if failed>0{2}else if incomplete>0{3}else{0})
}
fn main(){
    std::panic::set_hook(Box::new(|_|{}));
    let result=std::panic::catch_unwind(operation);
    let exit=match result{Ok(Ok(exit))=>exit,_=>{eprintln!("AUDIT_SCOPE_OR_RUNTIME_REFUSAL");2}};
    if exit!=0{std::process::exit(exit);}
}
