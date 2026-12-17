//! A durable intent precedes the two authority commits. Only native registration
//! may consume it. The outbox is never an authority for a successful readback.
use super::*;
use rusqlite::{Connection, OptionalExtension, params};
use sha2::{Digest, Sha256};
use std::path::Path;

pub struct Session {
    pub(crate) lexical: bool,
    pub(crate) r03: bool,
    engine: Option<Workspace>,
    config_path: PathBuf,
    queue: Option<PathBuf>,
    profile: String,
}
fn hash(data: &[u8]) -> String {
    format!("{:x}", Sha256::digest(data))
}

fn connect(path: &Path) -> Outcome<Connection> {
    let db = Connection::open(path)?;
    db.busy_timeout(std::time::Duration::from_secs(3))?;
    db.execute_batch(
        "PRAGMA synchronous=FULL;
        CREATE TABLE IF NOT EXISTS jobs(
          profile TEXT NOT NULL, op TEXT NOT NULL, digest TEXT NOT NULL,
          body TEXT, state TEXT NOT NULL, due INTEGER NOT NULL,
          attempts INTEGER NOT NULL DEFAULT 0, receipt TEXT,
          PRIMARY KEY(profile,op));
        CREATE INDEX IF NOT EXISTS due_jobs ON jobs(profile,state,due);",
    )?;
    Ok(db)
}

impl Session {
    pub fn open(path: &Path) -> Outcome<Self> {
        let bytes = std::fs::read(path)?;
        let cfg: HostConfig = serde_json::from_slice(&bytes)?;
        let profile = hash(&bytes);
        let marker = path.with_extension("outbox.pin");
        let queue = if marker.try_exists()? {
            if std::fs::read_to_string(marker)?.trim() != profile
                || !cfg.writable.contains("notebook")
                || !cfg.domains.contains("library")
            {
                return Err("outbox profile mismatch".into());
            }
            Some(path.with_extension("outbox.sqlite"))
        } else {
            None
        };
        let lexical = cfg.chrysalis.is_some();
        let r03 = cfg.r03_enabled;
        let engine = match Workspace::open(cfg) {
            Ok(w) => Some(w),
            Err(_) if queue.is_some() => None,
            Err(e) => return Err(e),
        };
        Ok(Self {
            engine,
            config_path: path.to_owned(),
            queue,
            profile,
            lexical,
            r03,
        })
    }

    pub(crate) fn call(&mut self, name: &str, args: &Value) -> Outcome<Value> {
        if self.engine.is_none() {
            let bytes = std::fs::read(&self.config_path)?;
            if hash(&bytes) != self.profile {
                return Err("profile changed".into());
            }
            self.engine = Workspace::open(serde_json::from_slice(&bytes)?).ok();
        }
        if name == "document_publish"
            && self.queue.is_some()
            && (args.get("library_registration").is_some()
                || (args["title"] == "Library registration"
                    && args["local_id"]
                        .as_str()
                        .is_some_and(|s| s.starts_with("library-request-"))))
        {
            return self.enqueue(args);
        }
        self.engine
            .as_mut()
            .ok_or("workspace offline")?
            .call(name, args)
    }

    fn enqueue(&mut self, args: &Value) -> Outcome<Value> {
        registration::validate(args)?;
        let mut normalized = args.clone();
        normalized["library_registration"] = json!(true);
        let body = serde_json::to_string(&normalized)?;
        let digest = hash(body.as_bytes());
        let op = arg::<String>(args, "operation_id")?;
        let mut db = connect(self.queue.as_ref().ok_or("no queue")?)?;
        let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let old: Option<(String, String)> = tx
            .query_row(
                "SELECT digest,state FROM jobs WHERE profile=? AND op=?",
                params![self.profile, op],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        match old {
            Some((prior, _)) if prior != digest => {
                return Err(DatabaseError::IdempotencyConflict(op).into());
            }
            Some((_, state)) if state == "verified" => {
                tx.commit()?;
                // Recheck access. Never return cached evidence after revocation.
                return self
                    .engine
                    .as_mut()
                    .ok_or("workspace offline")?
                    .call("document_publish", &normalized);
            }
            Some((_, state)) if state == "rejected" => {
                return Err("registration previously rejected".into());
            }
            _ => {
                let count: i64 =
                    tx.query_row("SELECT count(*) FROM jobs WHERE state='pending'", [], |r| {
                        r.get(0)
                    })?;
                if count >= 4096 && old.is_none() {
                    return Err("registration queue full".into());
                }
                tx.execute(
                    "INSERT INTO jobs(profile,op,digest,body,state,due)
                    VALUES(?,?,?,?,'pending',unixepoch()+90)
                    ON CONFLICT(profile,op) DO UPDATE SET due=unixepoch()+90",
                    params![self.profile, op, digest, body],
                )?;
            }
        }
        tx.commit()?;
        self.deliver(&db, &op, &normalized)
    }

    fn deliver(&mut self, db: &Connection, op: &str, args: &Value) -> Outcome<Value> {
        if let Some(engine) = &mut self.engine {
            match engine.call("document_publish", args) {
                Ok(v) if v["verified"] == true => {
                    db.execute("UPDATE jobs SET state='verified',body=NULL,receipt=? WHERE profile=? AND op=?",
                        params![v["commit_id"].as_str(),self.profile,op])?;
                    return Ok(v);
                }
                Err(e)
                    if !matches!(
                        e.downcast_ref::<DatabaseError>(),
                        Some(DatabaseError::Sqlite(_))
                    ) && e.downcast_ref::<rusqlite::Error>().is_none() =>
                {
                    db.execute("UPDATE jobs SET state='rejected',body=NULL WHERE profile=? AND op=? AND state='pending'",
                        params![self.profile,op])?;
                    return Err(e);
                }
                _ => {
                    self.engine = None;
                }
            }
        }
        db.execute(
            "UPDATE jobs SET attempts=attempts+1,due=unixepoch()+min(300,5 << min(attempts,6))
            WHERE profile=? AND op=? AND state='pending'",
            params![self.profile, op],
        )?;
        Ok(json!({"state":"queued","verified":false,"operation_id":op,"automatic_retry":true}))
    }

    pub fn drain(&mut self) -> Outcome<()> {
        let path = self.queue.as_ref().ok_or("profile not enrolled")?;
        if !path.is_file() {
            return Ok(());
        }
        let db = connect(path)?;
        for _ in 0..32 {
            let row: Option<(String, String, String)> = db
                .query_row(
                    "UPDATE jobs SET due=unixepoch()+90 WHERE rowid=(
                SELECT rowid FROM jobs WHERE profile=? AND state='pending' AND due<=unixepoch()
                ORDER BY due,rowid LIMIT 1) RETURNING op,body,digest",
                    [&self.profile],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?;
            let Some((op, body, digest)) = row else { break };
            let args: Value = serde_json::from_str(&body)?;
            if digest != hash(body.as_bytes())
                || args["operation_id"] != op
                || args["library_registration"] != true
            {
                return Err("invalid queue row".into());
            }
            registration::validate(&args)?;
            if self.deliver(&db, &op, &args).is_err() {
                let state: String = db.query_row(
                    "SELECT state FROM jobs WHERE profile=? AND op=?",
                    params![self.profile, op],
                    |r| r.get(0),
                )?;
                if state == "pending" {
                    return Err("queue update failed".into());
                }
            }
        }
        Ok(())
    }
}
