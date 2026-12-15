use std::path::Path;

use anyhow::{Result, anyhow};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};

use crate::model::{Edge, Record};

pub struct SqliteStore { pub conn: Connection, pub path: std::path::PathBuf }

impl SqliteStore {
    pub fn open(path: &Path) -> Result<Self> {
        let conn = Connection::open(path)?;
        conn.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON;")?;
        conn.execute_batch("CREATE TABLE IF NOT EXISTS artifacts(id TEXT PRIMARY KEY,family INTEGER NOT NULL,revision INTEGER NOT NULL,payload BLOB NOT NULL,sha256 TEXT NOT NULL);\
          CREATE TABLE IF NOT EXISTS edges(src TEXT NOT NULL,dst TEXT NOT NULL,kind TEXT NOT NULL,PRIMARY KEY(src,dst,kind),FOREIGN KEY(src) REFERENCES artifacts(id),FOREIGN KEY(dst) REFERENCES artifacts(id));\
          CREATE INDEX IF NOT EXISTS edge_dst ON edges(dst,kind);\
          CREATE TABLE IF NOT EXISTS heads(family INTEGER PRIMARY KEY,revision INTEGER NOT NULL);\
          CREATE VIRTUAL TABLE IF NOT EXISTS artifact_fts USING fts5(id UNINDEXED,body,tokenize='unicode61');")?;
        Ok(Self { conn, path: path.to_path_buf() })
    }

    pub fn ingest(&mut self, rows: &[Record], edges: &[Edge]) -> Result<()> {
        let tx = self.conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        {
            let mut row = tx.prepare("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5) ON CONFLICT(id) DO UPDATE SET family=excluded.family,revision=excluded.revision,payload=excluded.payload,sha256=excluded.sha256")?;
            let mut fts_del = tx.prepare("DELETE FROM artifact_fts WHERE id=?1")?;
            let mut fts_add = tx.prepare("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)")?;
            for r in rows {
                row.execute(params![r.id, r.family, r.revision, r.payload.as_bytes(), r.sha256])?;
                fts_del.execute([&r.id])?;
                fts_add.execute(params![r.id, r.payload])?;
            }
            let mut edge = tx.prepare("INSERT INTO edges VALUES(?1,?2,?3) ON CONFLICT DO NOTHING")?;
            for e in edges { edge.execute(params![e.src, e.dst, e.kind])?; }
            let mut head = tx.prepare("INSERT INTO heads VALUES(?1,?2) ON CONFLICT(family) DO UPDATE SET revision=max(revision,excluded.revision)")?;
            for r in rows { head.execute(params![r.family, r.revision])?; }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn get(&self, id: &str) -> Result<Option<Vec<u8>>> {
        Ok(self.conn.query_row("SELECT payload FROM artifacts WHERE id=?1", [id], |r| r.get(0)).optional()?)
    }

    pub fn search(&self, term: &str) -> Result<Vec<String>> {
        let mut s = self.conn.prepare("SELECT id FROM artifact_fts WHERE artifact_fts MATCH ?1 ORDER BY rank LIMIT 1000")?;
        Ok(s.query_map([term], |r| r.get(0))?.collect::<rusqlite::Result<Vec<_>>>()?)
    }

    pub fn traverse(&self, id: &str) -> Result<Vec<String>> {
        let mut s = self.conn.prepare("WITH RECURSIVE reach(id,depth) AS (SELECT ?1,0 UNION ALL SELECT e.dst,depth+1 FROM edges e JOIN reach ON e.src=reach.id WHERE e.kind='SUPERSEDES' AND depth<3) SELECT DISTINCT id FROM reach")?;
        Ok(s.query_map([id], |r| r.get(0))?.collect::<rusqlite::Result<Vec<_>>>()?)
    }

    pub fn cas_update(&mut self, family: u32, expected: u8, row: &Record, prior: &str) -> Result<bool> {
        let tx = self.conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let changed = tx.execute("UPDATE heads SET revision=?1 WHERE family=?2 AND revision=?3", params![row.revision, family, expected])?;
        if changed == 0 { tx.rollback()?; return Ok(false); }
        tx.execute("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5)", params![row.id, row.family, row.revision, row.payload.as_bytes(), row.sha256])?;
        tx.execute("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)", params![row.id, row.payload])?;
        tx.execute("INSERT INTO edges VALUES(?1,?2,'SUPERSEDES')", params![row.id, prior])?;
        tx.commit()?;
        Ok(true)
    }

    pub fn rollback_probe(&mut self, family: u32, expected: u8, row: &Record) -> Result<bool> {
        let tx = self.conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        tx.execute("UPDATE heads SET revision=?1 WHERE family=?2 AND revision=?3", params![row.revision, family, expected])?;
        tx.execute("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5)", params![row.id, row.family, row.revision, row.payload.as_bytes(), row.sha256])?;
        tx.execute("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)", params![row.id, row.payload])?;
        let forced: Result<usize, _> = tx.execute("INSERT INTO heads VALUES(?1,?2)", params![family, row.revision]);
        if forced.is_ok() { return Err(anyhow!("rollback injection unexpectedly succeeded")); }
        tx.rollback()?;
        let indexed: i64 = self.conn.query_row("SELECT count(*) FROM artifact_fts WHERE id=?1", [&row.id], |r|r.get(0))?;
        let head: u8 = self.conn.query_row("SELECT revision FROM heads WHERE family=?1", [family], |r|r.get(0))?;
        Ok(self.get(&row.id)?.is_none() && indexed==0 && head==expected)
    }

    pub fn reopen(&mut self) -> Result<()> {
        self.conn.execute_batch("PRAGMA wal_checkpoint(FULL);")?;
        self.conn = Connection::open(&self.path)?;
        Ok(())
    }

    pub fn size_bytes(&self) -> u64 {
        std::fs::metadata(&self.path).map(|m| m.len()).unwrap_or(0)
            + std::fs::metadata(format!("{}-wal", self.path.display())).map(|m| m.len()).unwrap_or(0)
    }
}
