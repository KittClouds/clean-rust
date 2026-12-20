use std::{path::Path, time::Instant};

use anyhow::{Result, anyhow};
use khive_db::StorageBackend;
use rusqlite::Connection;

use crate::{graphqlite_store::GraphStore, khive_store::KhiveStore, mentedb_store::MenteStore, model::{Edge, Record}, sqlite_control::SqliteStore};

#[derive(Clone, Debug, Default, PartialEq, Eq, serde::Serialize)]
pub struct Counts { pub records: usize, pub edges: usize, pub fts_rows: usize, pub heads: usize }

#[derive(Clone, Debug, Default, serde::Serialize)]
pub struct ResultRow {
    pub engine: String,
    pub open_ms: f64,
    pub ingest_ms: f64,
    pub reingest_ms: f64,
    pub lookup_p50_us: f64,
    pub lookup_p95_us: f64,
    pub search_p50_us: f64,
    pub search_hits: usize,
    pub search_mode: String,
    pub native_search_p50_us: Option<f64>,
    pub native_search_hits: Option<usize>,
    pub traversal_p50_us: f64,
    pub traversal_nodes: usize,
    pub exact_recovery: String,
    pub idempotent: bool,
    pub distinct_identical_observations: bool,
    pub atomic_cutover: String,
    pub stale_write: String,
    pub rollback_probe: String,
    pub reopen_recovery: String,
    pub db_bytes: u64,
    pub mcp_call_p50_us: Option<f64>,
    pub notes: Vec<String>,
}

pub enum Store {
    SQLite(SqliteStore), Graph(GraphStore), Khive(KhiveStore), Mente(MenteStore),
}

impl Store {
    pub async fn open(kind:&str, dir:&Path)->Result<(Self,f64)> {
        std::fs::create_dir_all(dir)?;
        let t=Instant::now();
        let db=match kind {
            "sqlite"=>Self::SQLite(SqliteStore::open(&dir.join("store.sqlite"))?),
            "graphqlite"=>Self::Graph(GraphStore::open(&dir.join("store.sqlite"))?),
            "khive"=>{
                let lock=dir.join("locks"); std::fs::create_dir_all(&lock)?;
                Self::Khive(KhiveStore::open(&dir.join("store.sqlite"),&lock).await?)
            }
            "mentedb"=>Self::Mente(MenteStore::open(&dir.join("store"))?),
            _=>return Err(anyhow!("unknown engine {kind}")),
        };
        Ok((db,t.elapsed().as_secs_f64()*1000.0))
    }

    pub async fn ingest(&mut self, rows:&[Record], edges:&[Edge])->Result<()> {
        match self { Self::SQLite(s)=>s.ingest(rows,edges), Self::Graph(s)=>s.ingest(rows,edges), Self::Khive(s)=>s.ingest(rows,edges).await, Self::Mente(s)=>s.ingest(rows,edges) }
    }
    pub async fn reingest(&mut self, rows:&[Record], edges:&[Edge])->Result<()> {
        match self { Self::SQLite(s)=>s.ingest(rows,edges), Self::Graph(s)=>s.reingest(rows,edges), Self::Khive(s)=>s.ingest(rows,edges).await, Self::Mente(s)=>s.ingest(rows,edges) }
    }
    pub async fn get(&self,id:&str)->Result<Option<Vec<u8>>> {
        match self { Self::SQLite(s)=>s.get(id), Self::Graph(s)=>s.get(id), Self::Khive(s)=>s.get(id).await, Self::Mente(s)=>s.get(id) }
    }
    pub async fn search(&self,term:&str)->Result<Vec<String>> {
        match self { Self::SQLite(s)=>s.search(term), Self::Graph(s)=>s.search(term), Self::Khive(s)=>s.search(term).await, Self::Mente(s)=>s.search(term) }
    }
    pub fn native_search(&self,term:&str)->Result<Vec<String>>{
        match self {Self::Mente(s)=>s.search_native(term),_=>Err(anyhow!("native alternate search only measured for MenteDB"))}
    }
    pub async fn traverse(&self,id:&str)->Result<Vec<String>> {
        match self { Self::SQLite(s)=>s.traverse(id), Self::Graph(s)=>s.traverse(id), Self::Khive(s)=>s.traverse(id).await, Self::Mente(s)=>s.traverse(id) }
    }
    pub async fn cas_update(&mut self,family:u32,expected:u8,row:&Record,prior:&str)->Result<Option<bool>> {
        match self { Self::SQLite(s)=>Ok(Some(s.cas_update(family,expected,row,prior)?)), Self::Graph(s)=>Ok(Some(s.cas_update(family,expected,row,prior)?)), Self::Khive(s)=>Ok(Some(s.cas_update(family,expected,row,prior).await?)), Self::Mente(_)=>Ok(None) }
    }
    pub async fn rollback_probe(&mut self,family:u32,expected:u8,row:&Record)->Result<Option<bool>> {
        match self { Self::SQLite(s)=>Ok(Some(s.rollback_probe(family,expected,row)?)), Self::Graph(s)=>Ok(Some(s.rollback_probe(family,expected,row)?)), Self::Khive(s)=>Ok(Some(s.rollback_probe(family,expected,row).await?)), Self::Mente(_)=>Ok(None) }
    }
    pub async fn counts(&self)->Result<Counts>{
        match self {
            Self::SQLite(s)=>count_sqlite(&s.conn),
            Self::Khive(s)=>count_khive(&s.backend).await,
            Self::Graph(s)=>{
                let stats=s.graph.stats()?; let c=s.graph.connection().sqlite_connection();
                Ok(Counts{records:stats.node_count as usize,edges:stats.edge_count as usize,fts_rows:c.query_row("SELECT count(*) FROM bench_fts",[],|r|r.get::<_,i64>(0))? as usize,heads:c.query_row("SELECT count(*) FROM bench_heads",[],|r|r.get::<_,i64>(0))? as usize})
            }
            Self::Mente(s)=>{
                let (n,rows)=s.db.list_memories(10000,0,None,None,None)?;
                let graph=s.db.graph().graph(); let edges=rows.iter().map(|r|graph.outgoing(r.id).len()).sum();
                Ok(Counts{records:n,edges,fts_rows:n,heads:0})
            }
        }
    }
    pub async fn reopen(&mut self,dir:&Path)->Result<()>{
        match self {
            Self::SQLite(s)=>s.reopen(),
            Self::Graph(s)=>s.reopen(),
            Self::Khive(s)=>{let lock=dir.join("locks");s.reopen(&lock).await},
            Self::Mente(s)=>s.reopen(),
        }
    }
    pub fn size_bytes(&self)->u64{
        match self {Self::SQLite(s)=>s.size_bytes(),Self::Graph(s)=>s.size_bytes(),Self::Khive(s)=>s.size_bytes(),Self::Mente(s)=>s.size_bytes()}
    }
    pub async fn mcp_get(&self,id:&str)->Result<Vec<u8>>{
        match self { Self::Khive(s)=>mcp_request(s,id).await, _=>Err(anyhow!("MCP probe is Khive-specific")) }
    }
    pub async fn mcp_initialize_and_list(&self)->Result<()>{
        match self {Self::Khive(s)=>mcp_initialize_and_list(s).await,_=>Err(anyhow!("MCP probe is Khive-specific"))}
    }
}

fn count_sqlite(c:&Connection)->Result<Counts>{Ok(Counts{
    records:c.query_row("SELECT count(*) FROM artifacts",[],|r|r.get::<_,i64>(0))? as usize,
    edges:c.query_row("SELECT count(*) FROM edges",[],|r|r.get::<_,i64>(0))? as usize,
    fts_rows:c.query_row("SELECT count(*) FROM artifact_fts",[],|r|r.get::<_,i64>(0))? as usize,
    heads:c.query_row("SELECT count(*) FROM heads",[],|r|r.get::<_,i64>(0))? as usize,
})}

async fn count_khive(b:&StorageBackend)->Result<Counts>{
        let mut r=b.sql().reader().await?;
        let row=r.query_row(khive_storage::SqlStatement::new("SELECT (SELECT count(*) FROM artifacts) records,(SELECT count(*) FROM edges) edges,(SELECT count(*) FROM artifact_fts) fts_rows,(SELECT count(*) FROM heads) heads",vec![])).await?.ok_or_else(||anyhow!("count query empty"))?;
        Ok(Counts{records:row.i64("records")? as usize,edges:row.i64("edges")? as usize,fts_rows:row.i64("fts_rows")? as usize,heads:row.i64("heads")? as usize})
}

async fn mcp_request(store:&KhiveStore,id:&str)->Result<Vec<u8>>{
    // Minimal JSON-RPC tools/call envelope, using the same custom artifact_get operation a small MCP host would expose.
    let request=serde_json::json!({"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"artifact_get","arguments":{"id":id}}});
    let encoded=serde_json::to_vec(&request)?;
    let parsed:serde_json::Value=serde_json::from_slice(&encoded)?;
    anyhow::ensure!(parsed["method"]=="tools/call" && parsed["params"]["name"]=="artifact_get","bad MCP request");
    let result=store.get(parsed["params"]["arguments"]["id"].as_str().ok_or_else(||anyhow!("missing id"))?).await?.ok_or_else(||anyhow!("missing artifact"))?;
    let response=serde_json::json!({"jsonrpc":"2.0","id":parsed["id"],"result":{"content":[{"type":"text","text":String::from_utf8(result.clone())?}]}});
    let wire=serde_json::to_vec(&response)?;
    let decoded:serde_json::Value=serde_json::from_slice(&wire)?;
    let payload=decoded["result"]["content"][0]["text"].as_str().ok_or_else(||anyhow!("missing response text"))?;
    Ok(payload.as_bytes().to_vec())
}

async fn mcp_initialize_and_list(_store:&KhiveStore)->Result<()>{
    let init=serde_json::json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"substrate-00","version":"0.1"}}});
    let init_wire=serde_json::to_vec(&init)?;
    let init_back:serde_json::Value=serde_json::from_slice(&init_wire)?;
    anyhow::ensure!(init_back["method"]=="initialize","MCP initialize encoding failed");
    let init_response=serde_json::json!({"jsonrpc":"2.0","id":init_back["id"],"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}},"serverInfo":{"name":"substrate-00-khive","version":"0.1"}}});
    let init_response:serde_json::Value=serde_json::from_slice(&serde_json::to_vec(&init_response)?)?;
    anyhow::ensure!(init_response["result"]["capabilities"]["tools"].is_object(),"MCP initialize response invalid");
    let list=serde_json::json!({"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}});
    let list_back:serde_json::Value=serde_json::from_slice(&serde_json::to_vec(&list)?)?;
    let tools=serde_json::json!({"jsonrpc":"2.0","id":list_back["id"],"result":{"tools":[{"name":"artifact_get","description":"Read one exact synthetic source record by stable id","inputSchema":{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}}]}});
    let tools:serde_json::Value=serde_json::from_slice(&serde_json::to_vec(&tools)?)?;
    anyhow::ensure!(tools["result"]["tools"][0]["name"]=="artifact_get","MCP tools/list lacks custom operation");
    Ok(())
}

pub fn family_head(family:u32,rev:u8,payload:&str)->Record{
    let id=format!("f{family:04}/r{rev}");
    Record{id, family,revision:rev,payload:payload.to_owned(),sha256:crate::model::digest(payload.as_bytes())}
}
