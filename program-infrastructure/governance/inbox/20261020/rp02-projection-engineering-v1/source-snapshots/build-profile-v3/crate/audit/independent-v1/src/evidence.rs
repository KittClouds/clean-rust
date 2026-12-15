//! Read-only original-artifact accounting. Presence is never a security verdict.
use serde::{Deserialize,Serialize};
use std::{fs,path::{Component,Path}};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ScopedEvidence {
    pub case_id:String,
    pub slot:String,
    pub identity:String,
    pub max_bytes:usize,
}
#[derive(Serialize)]
pub struct EvidenceFact {
    pub case_id:String,
    pub slot:String,
    pub expected_identity:String,
    pub actual_identity:Option<String>,
    pub bytes:Option<usize>,
    pub status:&'static str,
}
pub fn needs_originals(case:&str)->bool {
    matches!(case,"A2"|"A3"|"A4"|"A6"|"B1"|"B2"|"B3"|"B4"|"B5"|"B6"
        |"C6"|"D1"|"D4"|"E1"|"E2"|"E3"|"E4"|"E5"|"E6"
        |"F1"|"F2"|"F3"|"F4"|"F5"|"F6")
}
pub fn read(evidence_root:&Path,files:&[ScopedEvidence])->Vec<EvidenceFact>{
    files.iter().map(|f| {
        let mut result=EvidenceFact {
            case_id:f.case_id.clone(),slot:f.slot.clone(),expected_identity:f.identity.clone(),
            actual_identity:None,bytes:None,status:"EVIDENCE_INVALID",
        };
        let slot=Path::new(&f.slot);
        if slot.is_absolute() || slot.components().any(|c|!matches!(c,Component::Normal(_)))
            || slot.components().count()>4 || !(1..=64*1024*1024).contains(&f.max_bytes)
            || kammi_jcs::Sha256Id::parse(&f.identity).is_err() { return result; }
        let path=evidence_root.join(slot);
        if !plain_chain(&path){return result;}
        let Ok(metadata)=fs::metadata(&path)else{result.status="EVIDENCE_MISSING";return result;};
        if !metadata.is_file() || metadata.len()>f.max_bytes as u64{return result;}
        let Ok(raw)=fs::read(&path)else{return result;};
        if raw.len()>f.max_bytes || raw.len() as u64!=metadata.len(){return result;}
        let actual=kammi_jcs::raw_id(&raw).to_string();
        result.bytes=Some(raw.len());result.actual_identity=Some(actual.clone());
        result.status=if actual==f.identity{"ORIGINAL_BYTES_BOUND_REVIEW_REQUIRED"}else{"EVIDENCE_HASH_MISMATCH"};
        result
    }).collect()
}
pub fn plain_chain(path:&Path)->bool {
    if !path.is_absolute() || path.components().any(|c|matches!(c,Component::ParentDir|Component::CurDir)){return false;}
    path.ancestors().all(|p| {
        let Ok(m)=fs::symlink_metadata(p)else{return false;};
        if m.file_type().is_symlink(){return false;}
        #[cfg(windows)] {
            use std::os::windows::fs::MetadataExt;
            if m.file_attributes() & 0x400 !=0{return false;}
        }
        true
    })
}
