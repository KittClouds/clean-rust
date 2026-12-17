use std::fs::File;
use std::io::Write;
use std::time::Instant;

use memmap2::MmapOptions;
use serde::Serialize;
use serde_json::Value;

use crate::auth::{MerkleTree, verify_selected};
use crate::model::{PackEntry, PackedImage, hex, sha256};

#[derive(Clone, Debug, Serialize)]
pub struct LifecycleSummary {
    pub predecessor_generation: String,
    pub successor_generation: String,
    pub predecessor_sha256: String,
    pub successor_sha256: String,
    pub successor_authentication_root: String,
    pub changed_records: usize,
    pub changed_payload_bytes: usize,
    pub rewritten_pack_bytes: usize,
    pub overlapping_generation_bytes: u64,
    pub construction_wall_ns: u64,
    pub predecessor_retained_and_unchanged: bool,
    pub successor_selected_verifications: usize,
    pub successor_verification_failures: usize,
    pub successor_proofs: Vec<MutationProofWitness>,
    pub predecessor_witness_valid_for_predecessor: bool,
    pub predecessor_witness_valid_for_successor: bool,
    pub limitations: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct MutationProofWitness {
    pub local_id: String,
    pub revision_id: String,
    pub payload_sha256: String,
    pub proof: crate::auth::MerkleProof,
}

pub fn synthetic_replacement(
    root: &std::path::Path,
    predecessor: &PackedImage,
    predecessor_tree: &MerkleTree,
    predecessor_generation: &str,
) -> Result<LifecycleSummary, Box<dyn std::error::Error>> {
    let mut image = predecessor.image.to_vec();
    let mut entries = predecessor.entries.clone();
    let changed = 0_usize;
    let entry = &mut entries[changed];
    let hstart = entry.header_offset as usize;
    let hend = image[hstart..]
        .iter()
        .position(|&b| b == b'\n')
        .ok_or("missing header newline")?
        + hstart;
    let mut header: Value = serde_json::from_slice(&image[hstart..hend])?;
    let old_revision = header["revision_id"]
        .as_str()
        .ok_or("missing revision")?
        .to_owned();
    let mut revision = old_revision.into_bytes();
    let last = revision.last_mut().ok_or("empty revision")?;
    *last = if *last == b'f' { b'0' } else { b'f' };
    let new_revision = String::from_utf8(revision)?;
    let start = entry.payload_offset as usize;
    let end = start
        .checked_add(entry.spec.payload_bytes)
        .ok_or("payload end overflow")?;
    if end > image.len() || start == end {
        return Err("invalid synthetic record range".into());
    }
    image[start] ^= 1;
    let new_digest = hex(&sha256(&image[start..end]));
    header["revision_id"] = Value::String(new_revision.clone());
    header["payload_sha256"] = Value::String(new_digest.clone());
    let mut new_header = serde_json::to_vec(&header)?;
    new_header.push(b'\n');
    if new_header.len() != hend + 1 - hstart {
        return Err("fixed-width header replacement changed framing".into());
    }
    image[hstart..hend + 1].copy_from_slice(&new_header);
    entry.spec.revision_id = new_revision;
    entry.spec.payload_sha256 = new_digest;

    let successor_generation = format!("{predecessor_generation}-synthetic-update-01");
    let tree = MerkleTree::build(&entries, &successor_generation)?;
    let successor_authentication_root = hex(&tree.root());
    let successor_proofs = entries
        .iter()
        .enumerate()
        .map(|(i, e)| MutationProofWitness {
            local_id: e.spec.local_id.clone(),
            revision_id: e.spec.revision_id.clone(),
            payload_sha256: e.spec.payload_sha256.clone(),
            proof: tree.proof(i).expect("valid leaf index"),
        })
        .collect::<Vec<_>>();
    let path = root.join("data/physical-mirror-generation-02-synthetic.pack");
    let started = Instant::now();
    {
        let mut file = File::create(&path)?;
        file.write_all(&image)?;
        file.sync_all()?;
    }
    let construction_wall_ns = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
    let file = File::open(&path)?;
    // SAFETY: generation two is written and synced before the read-only map.
    let mapped = unsafe { MmapOptions::new().map(&file)? };
    if mapped.as_ref() != image.as_slice() {
        return Err("successor readback differs from constructed bytes".into());
    }
    let successor = PackedImage {
        image: mapped,
        entries,
    };
    let predecessor_sha = hex(&sha256(&predecessor.image));
    let successor_sha = hex(&sha256(&successor.image));
    let old_proof = predecessor_tree
        .proof(changed)
        .ok_or("missing predecessor proof")?;
    let old_entry = &predecessor.entries[changed];
    let old_payload = &predecessor.image[start..end];
    let predecessor_valid = verify_selected(
        predecessor_generation,
        &hex(&predecessor_tree.root()),
        &old_proof,
        &old_entry.spec.local_id,
        &old_entry.spec.revision_id,
        &old_entry.spec.payload_sha256,
        old_payload,
    );
    let predecessor_on_successor = verify_selected(
        &successor_generation,
        &hex(&tree.root()),
        &old_proof,
        &old_entry.spec.local_id,
        &old_entry.spec.revision_id,
        &old_entry.spec.payload_sha256,
        old_payload,
    );
    let mut verified = 0;
    for (i, e) in successor.entries.iter().enumerate() {
        let proof = tree.proof(i).ok_or("missing successor proof")?;
        let a = e.payload_offset as usize;
        let b = a
            .checked_add(e.spec.payload_bytes)
            .ok_or("payload range overflow")?;
        if verify_selected(
            &successor_generation,
            &hex(&tree.root()),
            &proof,
            &e.spec.local_id,
            &e.spec.revision_id,
            &e.spec.payload_sha256,
            &successor.image[a..b],
        ) {
            verified += 1;
        }
    }
    if hex(&sha256(&predecessor.image)) != predecessor_sha {
        return Err("predecessor changed during successor publication".into());
    }
    let total = predecessor.image.len() as u64 + successor.image.len() as u64;
    Ok(LifecycleSummary {
        predecessor_generation: predecessor_generation.to_owned(), successor_generation,
        predecessor_sha256: predecessor_sha, successor_sha256: successor_sha, successor_authentication_root, changed_records: 1,
        changed_payload_bytes: 1, rewritten_pack_bytes: successor.image.len(), overlapping_generation_bytes: total,
        construction_wall_ns, predecessor_retained_and_unchanged: true,
        successor_selected_verifications: verified, successor_verification_failures: successor.entries.len() - verified,
        successor_proofs,
        predecessor_witness_valid_for_predecessor: predecessor_valid,
        predecessor_witness_valid_for_successor: predecessor_on_successor,
        limitations: vec![
            "W3 synthetic one-byte mutation of a local mirror; no Notebook record, authority, or production generation was changed.".into(),
            "The whole successor pack is rewritten and retained with its predecessor; no reclamation, concurrent publisher, interrupted write, recovery, or race test was performed.".into(),
            "Elapsed time includes local file write and sync but is one host observation, not a distribution or physical-device guarantee.".into(),
        ],
    })
}

#[allow(dead_code)]
fn _entry_type(_: &PackEntry) {}
