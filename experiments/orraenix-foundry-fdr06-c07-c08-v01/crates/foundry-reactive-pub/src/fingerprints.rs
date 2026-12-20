use std::collections::BTreeMap;

use foundry_contract::Digest;
use foundry_resolution::ResolvedFileUnit;
use serde::{Deserialize, Serialize};

/// Camp 08-C: Eight independent computational fingerprints for fine-grained reuse decisions.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileFingerprintBundle {
    pub declaration_fp: Digest,
    pub signature_fp: Digest,
    pub body_fp: Digest,
    pub import_fp: Digest,
    pub export_fp: Digest,
    pub env_fp: Digest,
    pub resolution_dep_fp: Digest,
    pub evidence_fp: Digest,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FileChangeTier {
    NoOp,
    WhitespaceOrOffsetOnly,
    BodyLocalOnly,
    InternalSignatureOrImport,
    ExportedSurfaceChanged,
    EnvironmentChanged,
}

impl FileFingerprintBundle {
    pub fn compute(unit: &ResolvedFileUnit) -> Self {
        let mut h_decl = blake3::Hasher::new();
        h_decl.update(b"decl-v1\0");
        let mut h_sig = blake3::Hasher::new();
        h_sig.update(b"sig-v1\0");
        let mut h_exp = blake3::Hasher::new();
        h_exp.update(b"exp-v1\0");

        for n in &unit.nodes {
            h_decl.update(&(n.kind as u16).to_le_bytes());
            h_decl.update(n.qualified_name.as_bytes());
            h_decl.update(b"\0");

            h_sig.update(&(n.kind as u16).to_le_bytes());
            h_sig.update(n.qualified_name.as_bytes());
            h_sig.update(b"|");
            h_sig.update(n.signature.as_bytes());
            h_sig.update(&[u8::from(n.is_public), u8::from(n.is_test)]);
            if let Some(tr) = &n.implemented_trait {
                h_sig.update(tr.as_bytes());
            }
            h_sig.update(b"\0");

            if n.is_public || matches!(n.kind, foundry_resolution::CodeNodeKind::Impl | foundry_resolution::CodeNodeKind::Trait) {
                h_exp.update(&(n.kind as u16).to_le_bytes());
                h_exp.update(n.qualified_name.as_bytes());
                h_exp.update(b"|");
                h_exp.update(n.signature.as_bytes());
                if let Some(tr) = &n.implemented_trait {
                    h_exp.update(tr.as_bytes());
                }
                h_exp.update(b"\0");
            }
        }

        let mut h_imp = blake3::Hasher::new();
        h_imp.update(b"imp-v1\0");
        let sorted_imps: BTreeMap<&String, &String> = unit.imports.iter().collect();
        for (k, v) in sorted_imps {
            h_imp.update(k.as_bytes());
            h_imp.update(b"=");
            h_imp.update(v.as_bytes());
            h_imp.update(b"\0");
        }

        // Body & resolution dependency fingerprints omit raw byte offsets so whitespace shifts don't invalidate calls
        let mut h_body = blake3::Hasher::new();
        h_body.update(b"body-v1\0");
        let mut h_rdep = blake3::Hasher::new();
        h_rdep.update(b"rdep-v1\0");
        let mut h_ev = blake3::Hasher::new();
        h_ev.update(b"ev-v1\0");

        for n in &unit.nodes {
            h_ev.update(&n.start_byte.to_le_bytes());
            h_ev.update(&n.end_byte.to_le_bytes());
        }
        for rf in &unit.refs {
            h_body.update(&(rf.edge_kind as u16).to_le_bytes());
            h_body.update(rf.target_name.as_bytes());
            h_body.update(b"\0");

            h_rdep.update(&(rf.edge_kind as u16).to_le_bytes());
            h_rdep.update(rf.target_name.as_bytes());
            if let Some(re) = &rf.receiver_expr {
                h_rdep.update(b"|");
                h_rdep.update(re.as_bytes());
            }
            if let Some(rt) = &rf.receiver_type_hint {
                h_rdep.update(b"|");
                h_rdep.update(rt.as_bytes());
            }
            h_rdep.update(b"\0");

            h_ev.update(&rf.start_byte.to_le_bytes());
            h_ev.update(&rf.end_byte.to_le_bytes());
            h_ev.update(&rf.occurrence_ord.to_le_bytes());
        }
        for c in &unit.cross_lang_cues {
            h_rdep.update(c.target_name.as_bytes());
            h_ev.update(&c.start_byte.to_le_bytes());
            h_ev.update(&c.end_byte.to_le_bytes());
        }

        Self {
            declaration_fp: Digest(*h_decl.finalize().as_bytes()),
            signature_fp: Digest(*h_sig.finalize().as_bytes()),
            body_fp: Digest(*h_body.finalize().as_bytes()),
            import_fp: Digest(*h_imp.finalize().as_bytes()),
            export_fp: Digest(*h_exp.finalize().as_bytes()),
            env_fp: unit.env_digest,
            resolution_dep_fp: Digest(*h_rdep.finalize().as_bytes()),
            evidence_fp: Digest(*h_ev.finalize().as_bytes()),
        }
    }

    pub fn classify_change(&self, next: &Self) -> FileChangeTier {
        if self == next {
            return FileChangeTier::NoOp;
        }
        if self.env_fp != next.env_fp {
            return FileChangeTier::EnvironmentChanged;
        }
        if self.export_fp != next.export_fp || self.declaration_fp != next.declaration_fp {
            return FileChangeTier::ExportedSurfaceChanged;
        }
        if self.signature_fp != next.signature_fp || self.import_fp != next.import_fp {
            return FileChangeTier::InternalSignatureOrImport;
        }
        if self.body_fp != next.body_fp || self.resolution_dep_fp != next.resolution_dep_fp {
            return FileChangeTier::BodyLocalOnly;
        }
        FileChangeTier::WhitespaceOrOffsetOnly
    }
}
