use std::{any::Any, path::{Path, PathBuf}, pin::Pin};

use anyhow::{Context, Result, anyhow};
use khive_db::StorageBackend;
use khive_storage::{AtomicUnitOp, SqlStatement, SqlValue, StorageError};

use crate::model::{Edge, Record};

pub struct KhiveStore { pub backend: StorageBackend, pub path: PathBuf }

impl KhiveStore {
    pub async fn open(path: &Path, lock_dir: &Path) -> Result<Self> {
        let _ = lock_dir;
        let backend = StorageBackend::sqlite(path).context("open khive-db")?;
        let mut writer = backend.sql().writer().await?;
        writer.execute_script("CREATE TABLE IF NOT EXISTS artifacts(id TEXT PRIMARY KEY,family INTEGER NOT NULL,revision INTEGER NOT NULL,payload BLOB NOT NULL,sha256 TEXT NOT NULL);\
            CREATE TABLE IF NOT EXISTS edges(src TEXT NOT NULL,dst TEXT NOT NULL,kind TEXT NOT NULL,PRIMARY KEY(src,dst,kind),FOREIGN KEY(src) REFERENCES artifacts(id),FOREIGN KEY(dst) REFERENCES artifacts(id));\
            CREATE INDEX IF NOT EXISTS edge_dst ON edges(dst,kind);\
            CREATE TABLE IF NOT EXISTS heads(family INTEGER PRIMARY KEY,revision INTEGER NOT NULL);\
            CREATE VIRTUAL TABLE IF NOT EXISTS artifact_fts USING fts5(id UNINDEXED,body,tokenize='unicode61');".into()).await?;
        Ok(Self { backend, path: path.to_path_buf() })
    }

    pub async fn ingest(&self, rows: &[Record], edges: &[Edge]) -> Result<()> {
        let sql = self.backend.sql();
        for chunk in rows.chunks(64) {
            let mut statements = Vec::with_capacity(chunk.len() * 4);
            for r in chunk {
                statements.push(SqlStatement::new("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5) ON CONFLICT(id) DO UPDATE SET family=excluded.family,revision=excluded.revision,payload=excluded.payload,sha256=excluded.sha256",vec![t(&r.id),i(r.family as i64),i(r.revision as i64),b(r.payload.as_bytes()),t(&r.sha256)]));
                statements.push(SqlStatement::new("DELETE FROM artifact_fts WHERE id=?1",vec![t(&r.id)]));
                statements.push(SqlStatement::new("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)",vec![t(&r.id),t(&r.payload)]));
                statements.push(SqlStatement::new("INSERT INTO heads VALUES(?1,?2) ON CONFLICT(family) DO UPDATE SET revision=max(revision,excluded.revision)",vec![i(r.family as i64),i(r.revision as i64)]));
            }
            sql.writer().await?.execute_batch(statements).await?;
        }
        for chunk in edges.chunks(128) {
            let statements = chunk.iter().map(|e| SqlStatement::new("INSERT INTO edges VALUES(?1,?2,?3) ON CONFLICT DO NOTHING",vec![t(&e.src),t(&e.dst),t(e.kind)])).collect();
            sql.writer().await?.execute_batch(statements).await?;
        }
        Ok(())
    }

    pub async fn get(&self, id: &str) -> Result<Option<Vec<u8>>> {
        let mut reader = self.backend.sql().reader().await?;
        let row = reader.query_row(SqlStatement::new("SELECT payload FROM artifacts WHERE id=?1",vec![t(id)])).await?;
        Ok(row.and_then(|r| match r.get("payload") { Some(SqlValue::Blob(v)) => Some(v.clone()), _ => None }))
    }

    pub async fn search(&self, term: &str) -> Result<Vec<String>> {
        let mut reader = self.backend.sql().reader().await?;
        let rows = reader.query_all(SqlStatement::new("SELECT id FROM artifact_fts WHERE artifact_fts MATCH ?1 ORDER BY rank LIMIT 1000",vec![t(term)])).await?;
        rows.iter().map(|r| Ok::<String, anyhow::Error>(r.text("id")?.to_owned())).collect()
    }

    pub async fn traverse(&self, id: &str) -> Result<Vec<String>> {
        let mut reader = self.backend.sql().reader().await?;
        let rows = reader.query_all(SqlStatement::new("WITH RECURSIVE reach(id,depth) AS (SELECT ?1,0 UNION ALL SELECT e.dst,depth+1 FROM edges e JOIN reach ON e.src=reach.id WHERE e.kind='SUPERSEDES' AND depth<3) SELECT DISTINCT id FROM reach",vec![t(id)])).await?;
        rows.iter().map(|r| Ok::<String, anyhow::Error>(r.text("id")?.to_owned())).collect()
    }

    pub async fn cas_update(&self, family: u32, expected: u8, row: &Record, prior: &str) -> Result<bool> {
        let r = row.clone(); let p = prior.to_owned();
        let op: AtomicUnitOp = Box::new(move |writer| -> Pin<Box<dyn std::future::Future<Output=khive_storage::StorageResult<Box<dyn Any+Send>>>+Send+'_>> {
            Box::pin(async move {
                let changed=writer.execute(SqlStatement::new("UPDATE heads SET revision=?1 WHERE family=?2 AND revision=?3",vec![i(r.revision as i64),i(family as i64),i(expected as i64)])).await?;
                if changed==0 { return Ok(Box::new(false) as Box<dyn Any+Send>); }
                writer.execute(SqlStatement::new("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5)",vec![t(&r.id),i(r.family as i64),i(r.revision as i64),b(r.payload.as_bytes()),t(&r.sha256)])).await?;
                writer.execute(SqlStatement::new("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)",vec![t(&r.id),t(&r.payload)])).await?;
                writer.execute(SqlStatement::new("INSERT INTO edges VALUES(?1,?2,'SUPERSEDES')",vec![t(&r.id),t(&p)])).await?;
                Ok(Box::new(true) as Box<dyn Any+Send>)
            })
        });
        let out=self.backend.sql().atomic_unit(op).await?;
        Ok(*out.downcast::<bool>().map_err(|_|anyhow!("atomic outcome type mismatch"))?)
    }

    pub async fn rollback_probe(&self, family:u32, expected:u8, row:&Record)->Result<bool>{
        let r=row.clone();
        let op:AtomicUnitOp=Box::new(move |writer| -> Pin<Box<dyn std::future::Future<Output=khive_storage::StorageResult<Box<dyn Any+Send>>>+Send+'_>>{
            Box::pin(async move{
                writer.execute(SqlStatement::new("UPDATE heads SET revision=?1 WHERE family=?2 AND revision=?3",vec![i(r.revision as i64),i(family as i64),i(expected as i64)])).await?;
                writer.execute(SqlStatement::new("INSERT INTO artifacts VALUES(?1,?2,?3,?4,?5)",vec![t(&r.id),i(r.family as i64),i(r.revision as i64),b(r.payload.as_bytes()),t(&r.sha256)])).await?;
                writer.execute(SqlStatement::new("INSERT INTO artifact_fts(id,body) VALUES(?1,?2)",vec![t(&r.id),t(&r.payload)])).await?;
                Err(StorageError::Internal("SUBSTRATE-00 deliberate rollback probe".into()))
            })
        });
        if self.backend.sql().atomic_unit(op).await.is_ok(){return Err(anyhow!("rollback injection unexpectedly succeeded"));}
        let mut reader=self.backend.sql().reader().await?;
        let index=reader.query_row(SqlStatement::new("SELECT count(*) AS n FROM artifact_fts WHERE id=?1",vec![t(&row.id)])).await?.ok_or_else(||anyhow!("fts count missing"))?.i64("n")?;
        let head=reader.query_row(SqlStatement::new("SELECT revision FROM heads WHERE family=?1",vec![i(family as i64)])).await?.ok_or_else(||anyhow!("head missing"))?.i64("revision")?;
        Ok(self.get(&row.id).await?.is_none() && index==0 && head==expected as i64)
    }

    pub async fn reopen(&mut self, lock_dir:&Path)->Result<()> {
        let path=self.path.clone();
        self.backend=StorageBackend::sqlite(&path).context("reopen khive-db")?;
        let _=lock_dir;
        Ok(())
    }

    pub fn size_bytes(&self)->u64{
        std::fs::metadata(&self.path).map(|m|m.len()).unwrap_or(0)+std::fs::metadata(format!("{}-wal",self.path.display())).map(|m|m.len()).unwrap_or(0)
    }
}

fn t(v:&str)->SqlValue{SqlValue::Text(v.to_owned())}
fn i(v:i64)->SqlValue{SqlValue::Integer(v)}
fn b(v:&[u8])->SqlValue{SqlValue::Blob(v.to_vec())}
