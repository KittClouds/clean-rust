use std::path::{Path, PathBuf};

use anyhow::{Context, Result, anyhow};
use graphqlite::{Graph, Value};
use rusqlite::params;

use crate::model::{Edge, Record};

pub struct GraphStore { pub graph: Graph, pub path: PathBuf }

impl GraphStore {
    pub fn open(path: &Path) -> Result<Self> {
        let graph = Graph::open(path).context("open GraphQLite")?;
        let sql = graph.connection().sqlite_connection();
        sql.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON;\
            CREATE TABLE IF NOT EXISTS bench_heads(family INTEGER PRIMARY KEY,revision INTEGER NOT NULL);\
            CREATE VIRTUAL TABLE IF NOT EXISTS bench_fts USING fts5(id UNINDEXED,body,tokenize='unicode61');")?;
        Ok(Self { graph, path: path.to_path_buf() })
    }

    pub fn ingest(&mut self, rows: &[Record], edges: &[Edge]) -> Result<()> {
        let nodes = rows.iter().map(|r| (
            r.id.clone(),
            vec![
                ("payload".to_owned(), r.payload.clone()),
                ("sha256".to_owned(), r.sha256.clone()),
                ("family".to_owned(), r.family.to_string()),
                ("revision".to_owned(), r.revision.to_string()),
            ],
            "ArtifactRevision".to_owned(),
        ));
        let id_map = self.graph.insert_nodes_bulk(nodes).context("bulk insert graph nodes")?;
        let graph_edges = edges.iter().map(|e| (
            e.src.as_str(), e.dst.as_str(), vec![("kind", e.kind)], e.kind,
        ));
        self.graph.insert_edges_bulk(graph_edges, &id_map).context("bulk insert graph edges")?;
        let sql = self.graph.connection().sqlite_connection();
        let tx = sql.unchecked_transaction()?;
        {
            let mut fts = tx.prepare("INSERT INTO bench_fts(id,body) VALUES(?1,?2)")?;
            let mut head = tx.prepare("INSERT INTO bench_heads VALUES(?1,?2) ON CONFLICT(family) DO UPDATE SET revision=max(revision,excluded.revision)")?;
            for r in rows { fts.execute(params![r.id,r.payload])?; head.execute(params![r.family,r.revision])?; }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn reingest(&mut self, rows: &[Record], edges: &[Edge]) -> Result<()> {
        self.graph.upsert_nodes_batch(rows.iter().map(|r| (
            r.id.clone(),
            vec![
                ("payload".to_owned(), r.payload.clone()),
                ("sha256".to_owned(), r.sha256.clone()),
                ("family".to_owned(), r.family.to_string()),
                ("revision".to_owned(), r.revision.to_string()),
            ],
            "ArtifactRevision".to_owned(),
        )))?;
        self.graph.upsert_edges_batch(edges.iter().map(|e| (
            e.src.as_str(), e.dst.as_str(), vec![("kind", e.kind)], e.kind,
        )))?;
        let sql = self.graph.connection().sqlite_connection();
        let tx = sql.unchecked_transaction()?;
        {
            let mut fts_del = tx.prepare("DELETE FROM bench_fts WHERE id=?1")?;
            let mut fts_add = tx.prepare("INSERT INTO bench_fts(id,body) VALUES(?1,?2)")?;
            let mut head = tx.prepare("INSERT INTO bench_heads VALUES(?1,?2) ON CONFLICT(family) DO UPDATE SET revision=max(revision,excluded.revision)")?;
            for r in rows { fts_del.execute([&r.id])?; fts_add.execute(params![r.id,r.payload])?; head.execute(params![r.family,r.revision])?; }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn get(&self, id: &str) -> Result<Option<Vec<u8>>> {
        let Some(Value::Object(node)) = self.graph.get_node(id)? else { return Ok(None) };
        let Some(Value::Object(properties)) = node.get("properties") else { return Err(anyhow!("node missing properties object: {id}; returned {node:?}")) };
        let Some(Value::String(body)) = properties.get("payload") else { return Err(anyhow!("node missing string payload: {id}; returned {properties:?}")) };
        Ok(Some(body.as_bytes().to_vec()))
    }

    pub fn search(&self, term: &str) -> Result<Vec<String>> {
        let conn = self.graph.connection().sqlite_connection();
        let mut q = conn.prepare("SELECT id FROM bench_fts WHERE bench_fts MATCH ?1 ORDER BY rank LIMIT 1000")?;
        Ok(q.query_map([term], |r| r.get(0))?.collect::<rusqlite::Result<Vec<_>>>()?)
    }

    pub fn traverse(&self, id: &str) -> Result<Vec<String>> {
        let mut seen = vec![id.to_owned()];
        let mut frontier = vec![id.to_owned()];
        for _ in 0..3 {
            let mut next = Vec::new();
            for src in &frontier {
                for row in self.graph.get_edges_by_type(src, "SUPERSEDES")?.iter() {
                    if let Ok(target) = row.get::<String>("target") {
                        if !seen.contains(&target) { seen.push(target.clone()); next.push(target); }
                    }
                }
            }
            frontier = next;
        }
        Ok(seen)
    }

    pub fn cas_update(&mut self, family: u32, expected: u8, row: &Record, prior: &str) -> Result<bool> {
        let conn = self.graph.connection().sqlite_connection();
        let tx = conn.unchecked_transaction()?;
        let changed = tx.execute("UPDATE bench_heads SET revision=?1 WHERE family=?2 AND revision=?3", params![row.revision,family,expected])?;
        if changed == 0 { tx.rollback()?; return Ok(false); }
        self.graph.upsert_node(&row.id, vec![
            ("payload".to_owned(), row.payload.clone()), ("sha256".to_owned(), row.sha256.clone()),
            ("family".to_owned(), row.family.to_string()), ("revision".to_owned(), row.revision.to_string()),
        ], "ArtifactRevision")?;
        self.graph.upsert_edge(&row.id, prior, vec![("kind", "SUPERSEDES")], "SUPERSEDES")?;
        tx.execute("INSERT INTO bench_fts(id,body) VALUES(?1,?2)", params![row.id,row.payload])?;
        tx.commit()?;
        Ok(true)
    }

    pub fn rollback_probe(&mut self, family: u32, expected: u8, row: &Record) -> Result<bool> {
        let conn = self.graph.connection().sqlite_connection();
        let tx = conn.unchecked_transaction()?;
        tx.execute("UPDATE bench_heads SET revision=?1 WHERE family=?2 AND revision=?3", params![row.revision,family,expected])?;
        self.graph.upsert_node(&row.id, vec![
            ("payload".to_owned(), row.payload.clone()), ("sha256".to_owned(), row.sha256.clone()),
            ("family".to_owned(), row.family.to_string()), ("revision".to_owned(), row.revision.to_string()),
        ], "ArtifactRevision")?;
        tx.execute("INSERT INTO bench_fts(id,body) VALUES(?1,?2)", params![row.id,row.payload])?;
        let injected: rusqlite::Result<usize> = tx.execute("INSERT INTO bench_heads VALUES(?1,?2)", params![family,row.revision]);
        if injected.is_ok() { return Err(anyhow!("rollback injection unexpectedly succeeded")); }
        tx.rollback()?;
        let indexed:i64=conn.query_row("SELECT count(*) FROM bench_fts WHERE id=?1",[&row.id],|r|r.get(0))?;
        let head:u8=conn.query_row("SELECT revision FROM bench_heads WHERE family=?1",[family],|r|r.get(0))?;
        Ok(self.graph.get_node(&row.id)?.is_none() && indexed==0 && head==expected)
    }

    pub fn reopen(&mut self) -> Result<()> {
        self.graph.connection().sqlite_connection().execute_batch("PRAGMA wal_checkpoint(FULL)")?;
        self.graph = Graph::open(&self.path)?;
        Ok(())
    }

    pub fn size_bytes(&self) -> u64 {
        std::fs::metadata(&self.path).map(|m|m.len()).unwrap_or(0)+std::fs::metadata(format!("{}-wal",self.path.display())).map(|m|m.len()).unwrap_or(0)
    }
}
