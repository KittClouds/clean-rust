mod graphqlite_store;
mod khive_store;
mod mentedb_store;
mod model;
mod sqlite_control;
mod store;

use std::{path::{Path,PathBuf},time::{Instant,SystemTime,UNIX_EPOCH}};

use anyhow::{Context,Result,ensure};
use model::{dataset,digest};
use serde::Serialize;
use store::{ResultRow,Store};

#[derive(Serialize)]
struct Report {
    study: &'static str,
    status: &'static str,
    run_id: String,
    machine: Machine,
    workload: Workload,
    candidates: Vec<ResultRow>,
    integrity_scope: Vec<String>,
    limitations: Vec<String>,
}

#[derive(Serialize)]
struct Machine { os: &'static str, arch: &'static str, rustc: &'static str, logical_threads: usize, processor: String }
#[derive(Serialize)]
struct Workload { construction_families:u32, source_records:usize, dependency_edges:usize, payload_bytes:usize, payload_sha256:String, name_holdout:bool, seed:u64 }

fn main()->Result<()> {
    let root=PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let runs=root.join("runs");std::fs::create_dir_all(&runs)?;
    let stamp=SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
    let run_id=format!("substrate00-{stamp}");
    let run_root=runs.join(&run_id);std::fs::create_dir(&run_root).context("new unique run folder")?;
    let lock_root=run_root.join("khive-volume-locks");std::fs::create_dir_all(&lock_root)?;
    // SAFETY: this executes on the initial thread before the Tokio runtime or any worker thread exists.
    unsafe { std::env::set_var("KHIVE_VOLUME_LOCK_DIR",&lock_root); }
    let rt=tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
    rt.block_on(run_all(run_root,run_id))
}

async fn run_all(run_root:PathBuf,run_id:String)->Result<()> {
    let families=64;
    let (rows,edges)=dataset(families);
    let payload_bytes=rows.iter().map(|r|r.payload.len()).sum::<usize>();
    let dataset_bytes=rows.iter().flat_map(|r|r.payload.as_bytes()).copied().collect::<Vec<_>>();
    let workload=Workload{construction_families:families,source_records:rows.len(),dependency_edges:edges.len(),payload_bytes,payload_sha256:digest(&dataset_bytes),name_holdout:false,seed:20261204};
    let mut candidates=Vec::new();
    for kind in ["sqlite","khive","graphqlite","mentedb"] {
        println!("starting {kind}");
        let case_dir=run_root.join(kind);std::fs::create_dir(&case_dir)?;
        let (mut result,counts_before)=run_candidate(kind,&case_dir,&rows,&edges).await?;
        let restore=run_root.join(format!("{kind}-backup-restore"));
        copy_tree(&case_dir,&restore)?;
        let restored=verify_restore(kind,&restore,&rows).await?;
        result.reopen_recovery=if restored {format!("PASS {}/{} exact payloads after copied-backup restore",rows.len(),rows.len())} else {"FAIL".into()};
        result.notes.push(format!("pre-cutover census: records={}, edges={}, search_rows={}, heads={}",counts_before.records,counts_before.edges,counts_before.fts_rows,counts_before.heads));
        candidates.push(result);
    }
    let processor=std::env::var("PROCESSOR_IDENTIFIER").unwrap_or_else(|_|"not reported".into());
    let machine=Machine{os:std::env::consts::OS,arch:std::env::consts::ARCH,rustc:"1.96.0",logical_threads:std::thread::available_parallelism().map(|n|n.get()).unwrap_or(1),processor};
    let report=Report{
        study:"SUBSTRATE-00 · The Economics of Persistence",
        status:"BOUNDED SYNTHETIC DEVELOPMENT PROBE; NOT PRODUCT QUALIFICATION",
        run_id:run_id.clone(),machine,workload,candidates,
        integrity_scope:vec![
            "UTF-8 payload bytes and SHA-256 round-trip after reopen and copied backup restore".into(),
            "Repeated import preserves record/edge/index counts and two distinct IDs with identical content".into(),
            "Revision compare-and-swap, stale write rejection, and injected rollback tested where native transaction APIs exist".into(),
            "No process-kill/power-loss fault injection, concurrent-writer race, authorization, or live MCP transport test".into(),
        ],
        limitations:vec![
            "Synthetic fixed-shape workload; one measured run per engine. Latencies are warm in-process observations, not confidence intervals.".into(),
            "Khive and GraphQLite use SQLite; MenteDB uses its native file/index/graph persistence. SQLite control and custom adapter schemas are benchmark-owned.".into(),
            "SQLite, Khive, and GraphQLite use equivalent FTS5 term queries. MenteDB's matched all-history search uses its paginated content-substring listing; its native BM25 hybrid recall is separately reported and hides superseded revisions.".into(),
            "No app/library/production database, credentials, source documents, or existing Phoenix artifacts were read or written.".into(),
        ],
    };
    let json=serde_json::to_string_pretty(&report)?;
    std::fs::write(run_root.join("report.json"),&json)?;
    let md=render_markdown(&report);
    std::fs::write(run_root.join("REPORT.md"),md)?;
    std::fs::write(run_root.join("report.sha256"),format!("{}  report.json\n",digest(json.as_bytes())))?;
    println!("RESULT_DIR={}",run_root.display());
    println!("REPORT_SHA256={}",digest(json.as_bytes()));
    println!("{}",serde_json::to_string_pretty(&report)?);
    Ok(())
}

async fn run_candidate(kind:&str,dir:&Path,rows:&[model::Record],edges:&[model::Edge])->Result<(ResultRow,store::Counts)>{
    let (mut db,open_ms)=Store::open(kind,dir).await?;
    let start=Instant::now();db.ingest(rows,edges).await?;let ingest_ms=start.elapsed().as_secs_f64()*1000.0;
    let before=db.counts().await?;
    let start=Instant::now();db.reingest(rows,edges).await?;let reingest_ms=start.elapsed().as_secs_f64()*1000.0;
    let after=db.counts().await?;
    let idempotent=before==after && before.records==rows.len() && before.edges==edges.len();
    let mut exact=0usize;
    for r in rows {if db.get(&r.id).await?.as_deref()==Some(r.payload.as_bytes()){exact+=1;}}
    let duplicate=db.get(&rows[0].id).await?==db.get("independent-copy-of-first-payload").await?;
    let mut lookup_us=Vec::with_capacity(rows.len()*2);
    for pass in 0..2 {for i in 0..rows.len(){let r=&rows[(i*73+pass*19)%rows.len()];let t=Instant::now();let got=db.get(&r.id).await?;lookup_us.push(t.elapsed().as_secs_f64()*1e6);ensure!(got.as_deref()==Some(r.payload.as_bytes()),"lookup payload mismatch: {}",r.id);}}
    let search_term="orchard0001";let mut search_us=Vec::with_capacity(21);let mut hits=Vec::new();
    for _ in 0..21 {let t=Instant::now();hits=db.search(search_term).await?;search_us.push(t.elapsed().as_secs_f64()*1e6);}
    let mut native_search_p50_us=None;let mut native_search_hits=None;
    if kind=="mentedb" {
        let mut v=Vec::with_capacity(21);let mut native=Vec::new();
        for _ in 0..21 {let t=Instant::now();native=db.native_search(search_term)?;v.push(t.elapsed().as_secs_f64()*1e6);}
        native_search_p50_us=Some(median(v));native_search_hits=Some(native.len());
    }
    let mut traversal_us=Vec::with_capacity(21);let mut traversal_nodes=Vec::new();
    for _ in 0..21 {let t=Instant::now();traversal_nodes=db.traverse("f0000/r3").await?;traversal_us.push(t.elapsed().as_secs_f64()*1e6);}
    let mut mcp_us=None;
    if kind=="khive" {
        db.mcp_initialize_and_list().await?;
        let mut v=Vec::with_capacity(51);
        for _ in 0..51 {let t=Instant::now();let got=db.mcp_get(&rows[1].id).await?;v.push(t.elapsed().as_secs_f64()*1e6);ensure!(got==rows[1].payload.as_bytes());}
        mcp_us=Some(median(v));
    }
    let cutover=store::family_head(0,4,"# Deliberate synthetic cutover\r\nCurrent state: accepted\r\n");
    let atomic=db.cas_update(0,3,&cutover,"f0000/r3").await?;
    let atomic_label=match atomic {Some(true)=>"PASS".into(),Some(false)=>"FAIL no compare-and-swap".into(),None=>"UNSUPPORTED native multi-record transaction".into()};
    let stale=store::family_head(0,5,"# Stale synthetic writer\r\n");
    let stale_ok=db.cas_update(0,3,&stale,"f0000/r4").await?;
    let stale_label=match stale_ok {Some(false)=>"PASS rejected stale expected revision".into(),Some(true)=>"FAIL stale writer committed".into(),None=>"UNSUPPORTED native conditional revision update".into()};
    let rollback=store::family_head(0,5,"# Rollback injection\r\n");
    let rolled=db.rollback_probe(0,4,&rollback).await?;
    let rollback_label=match rolled {Some(true)=>"PASS injected transaction abort removed staged row".into(),Some(false)=>"FAIL staged row survived abort".into(),None=>"UNSUPPORTED native atomic rollback".into()};
    let mut notes=Vec::new();
    if hits.len()!=4 {notes.push(format!("search expected 4 family-1 revision hits; observed {}",hits.len()));}
    if traversal_nodes.len()!=4 {notes.push(format!("bounded directed supersession traversal expected 4 nodes; observed {}",traversal_nodes.len()));}
    if kind=="mentedb" {notes.push("MenteDB's native API has no compare-and-swap or transaction spanning node, edge, and current-head state; kept as an explicit limitation.".into());}
    if kind=="graphqlite" {notes.push("Bulk node and bulk edge import are separate transactions; adapter-managed FTS/head updates use a separate transaction.".into());}
    if !idempotent {notes.push(format!("idempotence count mismatch before={before:?} after={after:?}"));}
    let after_update=db.counts().await?;
    if atomic==Some(true) {
        ensure!(after_update.records==before.records+1 && after_update.edges==before.edges+1 && after_update.fts_rows==before.fts_rows+1 && after_update.heads==before.heads,"{} cutover census failed",kind);
    }
    if stale_ok==Some(false) {
        ensure!(db.get(&stale.id).await?.is_none() && db.counts().await?==after_update,"{} stale write left partial state",kind);
    }
    let start=Instant::now();db.reopen(dir).await?;let reopen_ms=start.elapsed().as_secs_f64()*1000.0;
    let recovered=if atomic.is_none(){true}else{db.get(&cutover.id).await?.as_deref()==Some(cutover.payload.as_bytes()) && db.get(&rollback.id).await?.is_none()};
    let mut reopened_exact=0;
    for r in rows {if db.get(&r.id).await?.as_deref()==Some(r.payload.as_bytes()){reopened_exact+=1;}}
    let counts_after_reopen=db.counts().await?;
    ensure!(recovered,"{} revision/rollback state failed after reopen",kind);
    if reopened_exact!=rows.len(){notes.push(format!("reopen exact recovery {reopened_exact}/{}",rows.len()));}
    if counts_after_reopen.records!=after_update.records || counts_after_reopen.edges!=after_update.edges {notes.push("record/edge census changed over reopen".into());}
    let db_bytes=db.size_bytes();
    drop(db);
    let result=ResultRow{
        engine:kind.into(),open_ms,ingest_ms,reingest_ms,lookup_p50_us:quantile(&lookup_us,0.50),lookup_p95_us:quantile(&lookup_us,0.95),search_p50_us:median(search_us),search_hits:hits.len(),search_mode:if kind=="mentedb"{"full-list substring scan (all revisions)".into()}else{"FTS5 exact token query".into()},native_search_p50_us,native_search_hits,traversal_p50_us:median(traversal_us),traversal_nodes:traversal_nodes.len(),exact_recovery:format!("{exact}/{} before close; {reopened_exact}/{} after reopen",rows.len(),rows.len()),idempotent,distinct_identical_observations:duplicate,atomic_cutover:atomic_label,stale_write:stale_label,rollback_probe:rollback_label,reopen_recovery:format!("reopen {reopen_ms:.2} ms"),db_bytes,mcp_call_p50_us:mcp_us,notes,
    };
    Ok((result,before))
}

async fn verify_restore(kind:&str,dir:&Path,rows:&[model::Record])->Result<bool>{
    let (db,_)=Store::open(kind,dir).await?;
    let counts=db.counts().await?;let mut exact=0;
    for r in rows {if db.get(&r.id).await?.as_deref()==Some(r.payload.as_bytes()){exact+=1;}}
    Ok(exact==rows.len() && counts.records>=rows.len())
}

fn copy_tree(source:&Path,target:&Path)->Result<()>{
    std::fs::create_dir(target)?;
    for item in std::fs::read_dir(source)? {
        let item=item?;let name=item.file_name();
        if name=="locks" {continue;}
        let from=item.path();let to=target.join(name);
        if from.is_dir(){copy_tree(&from,&to)?;}else{std::fs::copy(from,to)?;}
    }
    Ok(())
}

fn quantile(v:&[f64],q:f64)->f64{let mut s=v.to_vec();s.sort_by(f64::total_cmp);s[((s.len()-1) as f64*q).round() as usize]}
fn median(v:Vec<f64>)->f64{quantile(&v,0.5)}

fn render_markdown(r:&Report)->String{
    let mut out=format!("# {}\n\n**Status:** {}  \n**Run:** {}  \n**Workload:** {} families, {} exact UTF-8 records, {} typed edges, {} payload bytes.\n\n",r.study,r.status,r.run_id,r.workload.construction_families,r.workload.source_records,r.workload.dependency_edges,r.workload.payload_bytes);
    out.push_str("| Engine | Open ms | Ingest ms | Reingest ms | Lookup p50 / p95 µs | Search p50 µs / hits | Native hybrid search p50 µs / hits | 3-hop p50 µs / nodes | Disk bytes | Exact | Idempotent | Atomic change | Stale write | Rollback | MCP tool p50 µs |\n|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---|---:|\n");
    for x in &r.candidates{out.push_str(&format!("| {} | {:.2} | {:.2} | {:.2} | {:.2} / {:.2} | {:.2} / {} | {} / {} | {:.2} / {} | {} | {} | {} | {} | {} | {} | {} |\n",x.engine,x.open_ms,x.ingest_ms,x.reingest_ms,x.lookup_p50_us,x.lookup_p95_us,x.search_p50_us,x.search_hits,x.native_search_p50_us.map(|v|format!("{v:.2}")).unwrap_or_else(||"—".into()),x.native_search_hits.map(|v|v.to_string()).unwrap_or_else(||"—".into()),x.traversal_p50_us,x.traversal_nodes,x.db_bytes,x.exact_recovery,x.idempotent,x.atomic_cutover,x.stale_write,x.rollback_probe,x.mcp_call_p50_us.map(|v|format!("{v:.2}")).unwrap_or_else(||"—".into())));}
    out.push_str("\n## Notes and limitations\n\n");
    for x in &r.candidates{for n in &x.notes{out.push_str(&format!("- **{}:** {}\n",x.engine,n));}}
    for x in &r.limitations{out.push_str(&format!("- {}\n",x));}
    out.push_str("\n**Isolation:** all inputs are generated synthetic records. No Phoenix, Kammi Library, live MenteDB, production database, credentials, source documents, or existing artifact trees were used as benchmark targets.\n");
    out
}
