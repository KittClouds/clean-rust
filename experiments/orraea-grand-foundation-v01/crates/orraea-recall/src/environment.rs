use orraea_foundation::{
    Database, DatabaseMemoryExt, PayloadRange, RecordInspection, RecordRef, RequestActor,
    RevisionRef, StoredMemoryRelation,
};

use crate::contract::{ContinuationToken, RecallError, RecallPacket, RecallRequest};
use crate::plug::PlugConnection;
use crate::{PharosBridgeConfig, execute_recall};

/// Bounded RLM-style Programmable Context Environment (Part II-D, Section 27).
/// Every handle operation stays strictly read-only, ACL-checked, and generation-scoped;
/// no unrestricted database mutation or arbitrary code execution exists here.
pub struct ContextEnvironment<'a> {
    pub db: &'a Database,
    pub actor: &'a RequestActor,
    pub domain_id: String,
    pub bridge_cfg: Option<&'a PharosBridgeConfig>,
}

impl<'a> ContextEnvironment<'a> {
    pub fn new(
        db: &'a Database,
        actor: &'a RequestActor,
        domain_id: impl Into<String>,
        bridge_cfg: Option<&'a PharosBridgeConfig>,
    ) -> Self {
        Self {
            db,
            actor,
            domain_id: domain_id.into(),
            bridge_cfg,
        }
    }

    pub fn search(
        &self,
        mut req: RecallRequest,
        plug: Option<&mut PlugConnection>,
    ) -> Result<RecallPacket, RecallError> {
        req.domain_id = self.domain_id.clone();
        execute_recall(self.db, self.actor, &req, plug, self.bridge_cfg)
    }

    pub fn continue_search(
        &self,
        mut req: RecallRequest,
        token: ContinuationToken,
        plug: Option<&mut PlugConnection>,
    ) -> Result<RecallPacket, RecallError> {
        if token.domain_id != self.domain_id {
            return Err(RecallError::InvalidRequest(
                "continuation token belongs to another domain".into(),
            ));
        }
        req.domain_id = self.domain_id.clone();
        req.continuation = Some(token);
        execute_recall(self.db, self.actor, &req, plug, self.bridge_cfg)
    }

    pub fn slice_bytes(
        &self,
        reference: &RecordRef,
        offset: u64,
        length: usize,
    ) -> Result<Vec<u8>, RecallError> {
        // Re-check ACL before reading payload slice!
        let _ = self.db.read_record(self.actor, reference)?;
        Ok(self.db.read_payload_range(
            &RevisionRef::new(reference.key.physical_id(), reference.revision_id.clone()),
            PayloadRange { offset, length },
        )?)
    }

    pub fn slice_utf8(
        &self,
        reference: &RecordRef,
        offset: u64,
        length: usize,
    ) -> Result<String, RecallError> {
        let _ = self.db.read_record(self.actor, reference)?;
        Ok(self.db.read_text_range(
            &RevisionRef::new(reference.key.physical_id(), reference.revision_id.clone()),
            PayloadRange { offset, length },
        )?)
    }

    pub fn inspect_record(&self, reference: &RecordRef) -> Result<RecordInspection, RecallError> {
        Ok(self.db.inspect_record(self.actor, reference)?)
    }

    pub fn traverse_outgoing(
        &self,
        from: &RecordRef,
    ) -> Result<Vec<StoredMemoryRelation>, RecallError> {
        Ok(self.db.relations_from_record(self.actor, from)?)
    }

    pub fn compare_revisions(
        &self,
        older: &RecordRef,
        newer: &RecordRef,
    ) -> Result<(RecordInspection, RecordInspection, bool), RecallError> {
        let old_i = self.db.inspect_record(self.actor, older)?;
        let new_i = self.db.inspect_record(self.actor, newer)?;
        let digest_changed = old_i.payload_digest != new_i.payload_digest;
        Ok((old_i, new_i, digest_changed))
    }
}
