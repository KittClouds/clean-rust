use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::model::{PackEntry, PackedImage, hex};

#[derive(Clone, Debug, Serialize)]
pub struct MerkleProof {
    pub generation: String,
    pub index: usize,
    pub leaf_count: usize,
    pub siblings: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct MerkleCommitment {
    pub generation: String,
    pub root_sha256: String,
    pub leaves: usize,
    pub proof_bytes_total: usize,
}

pub struct MerkleTree {
    levels: Vec<Vec<[u8; 32]>>,
    generation: String,
}

impl MerkleTree {
    pub fn build(entries: &[PackEntry], generation: &str) -> Result<Self, &'static str> {
        if entries.is_empty() {
            return Err("cannot commit an empty generation");
        }
        let mut level = Vec::with_capacity(entries.len());
        for (index, entry) in entries.iter().enumerate() {
            level.push(leaf_hash(
                generation,
                index,
                &entry.spec.local_id,
                &entry.spec.revision_id,
                &entry.spec.payload_sha256,
            )?);
        }
        let mut levels = vec![level];
        while levels.last().is_some_and(|x| x.len() > 1) {
            let prev = levels.last().expect("level exists");
            let mut next = Vec::with_capacity(prev.len().div_ceil(2));
            for pair in prev.chunks(2) {
                let rhs = pair.get(1).unwrap_or(&pair[0]);
                next.push(parent_hash(&pair[0], rhs));
            }
            levels.push(next);
        }
        Ok(Self {
            levels,
            generation: generation.to_owned(),
        })
    }

    pub fn root(&self) -> [u8; 32] {
        self.levels.last().expect("nonempty tree")[0]
    }

    pub fn proof(&self, index: usize) -> Option<MerkleProof> {
        if index >= self.levels.first()?.len() {
            return None;
        }
        let mut siblings = Vec::with_capacity(self.levels.len().saturating_sub(1));
        let mut at = index;
        for level in self.levels.iter().take(self.levels.len().saturating_sub(1)) {
            let sibling = if at % 2 == 0 {
                (at + 1).min(level.len() - 1)
            } else {
                at - 1
            };
            siblings.push(hex(&level[sibling]));
            at /= 2;
        }
        Some(MerkleProof {
            generation: self.generation.clone(),
            index,
            leaf_count: self.levels[0].len(),
            siblings,
        })
    }

    pub fn commitment(&self) -> MerkleCommitment {
        let proof_bytes_total = (0..self.levels[0].len())
            .map(|i| self.proof(i).map_or(0, |p| p.siblings.len() * 32))
            .sum();
        MerkleCommitment {
            generation: self.generation.clone(),
            root_sha256: hex(&self.root()),
            leaves: self.levels[0].len(),
            proof_bytes_total,
        }
    }
}

fn leaf_hash(
    generation: &str,
    index: usize,
    id: &str,
    revision: &str,
    payload_hash: &str,
) -> Result<[u8; 32], &'static str> {
    let mut h = Sha256::new();
    h.update([0x00]);
    h.update(generation.as_bytes());
    h.update((index as u64).to_le_bytes());
    for field in [id, revision, payload_hash] {
        h.update((field.len() as u64).to_le_bytes());
        h.update(field.as_bytes());
    }
    Ok(h.finalize().into())
}

fn parent_hash(left: &[u8; 32], right: &[u8; 32]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update([0x01]);
    h.update(left);
    h.update(right);
    h.finalize().into()
}

/// Independent proof verifier. It reconstructs domain-separated bytes directly and does not use MerkleTree.
pub fn verify_selected(
    generation: &str,
    root_hex: &str,
    proof: &MerkleProof,
    id: &str,
    revision: &str,
    payload_hash: &str,
    selected_payload: &[u8],
) -> bool {
    if proof.generation != generation || proof.leaf_count == 0 || proof.index >= proof.leaf_count {
        return false;
    }
    if hex(&Sha256::digest(selected_payload)) != payload_hash {
        return false;
    }
    let mut bytes = Vec::new();
    bytes.push(0x00);
    bytes.extend_from_slice(generation.as_bytes());
    bytes.extend_from_slice(&(proof.index as u64).to_le_bytes());
    for field in [id, revision, payload_hash] {
        bytes.extend_from_slice(&(field.len() as u64).to_le_bytes());
        bytes.extend_from_slice(field.as_bytes());
    }
    let mut current: [u8; 32] = Sha256::digest(&bytes).into();
    let mut index = proof.index;
    let mut width = proof.leaf_count;
    let required_levels = usize::BITS as usize - (proof.leaf_count - 1).leading_zeros() as usize;
    if proof.siblings.len() != required_levels {
        return false;
    }
    for sibling_hex in &proof.siblings {
        let Some(sibling) = decode_hash(sibling_hex) else {
            return false;
        };
        let mut parent = Sha256::new();
        parent.update([0x01]);
        if index % 2 == 0 {
            parent.update(current);
            parent.update(sibling);
        } else {
            parent.update(sibling);
            parent.update(current);
        }
        current = parent.finalize().into();
        index /= 2;
        width = width.div_ceil(2);
    }
    width == 1 && hex(&current) == root_hex
}

fn decode_hash(s: &str) -> Option<[u8; 32]> {
    if s.len() != 64 {
        return None;
    }
    let mut out = [0_u8; 32];
    for (i, slot) in out.iter_mut().enumerate() {
        *slot = u8::from_str_radix(&s[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(out)
}

pub fn whole_payload_hash(image: &PackedImage) -> String {
    hex(&Sha256::digest(&image.image))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::RecordSpec;

    #[test]
    fn selected_authentication_is_generation_bound_and_local() {
        let payload = b"one record";
        let digest = hex(&Sha256::digest(payload));
        let entry = PackEntry {
            spec: RecordSpec {
                local_id: "r0".into(),
                revision_id: "v1".into(),
                title: "t".into(),
                payload_sha256: digest.clone(),
                payload_bytes: payload.len(),
                split: "DEV".into(),
                path: "".into(),
            },
            header_offset: 0,
            payload_offset: 0,
        };
        let tree = MerkleTree::build(&[entry], "generation-1").unwrap();
        let proof = tree.proof(0).unwrap();
        let root = hex(&tree.root());
        assert!(verify_selected(
            "generation-1",
            &root,
            &proof,
            "r0",
            "v1",
            &digest,
            payload
        ));
        assert!(!verify_selected(
            "generation-2",
            &root,
            &proof,
            "r0",
            "v1",
            &digest,
            payload
        ));
        assert!(!verify_selected(
            "generation-1",
            &root,
            &proof,
            "r0",
            "v1",
            &digest,
            b"corrupt"
        ));
    }

    #[test]
    fn proof_detects_selected_record_and_proof_mutation() {
        let payload = b"x";
        let digest = hex(&Sha256::digest(payload));
        let entries = (0..5)
            .map(|i| PackEntry {
                spec: RecordSpec {
                    local_id: format!("r{i}"),
                    revision_id: "v1".into(),
                    title: "t".into(),
                    payload_sha256: digest.clone(),
                    payload_bytes: 1,
                    split: "DEV".into(),
                    path: "".into(),
                },
                header_offset: 0,
                payload_offset: 0,
            })
            .collect::<Vec<_>>();
        let tree = MerkleTree::build(&entries, "g").unwrap();
        let root = hex(&tree.root());
        let proof = tree.proof(4).unwrap();
        assert!(verify_selected(
            "g", &root, &proof, "r4", "v1", &digest, payload
        ));
        assert!(!verify_selected(
            "g", &root, &proof, "r3", "v1", &digest, payload
        ));
        let mut bad = proof;
        bad.siblings[0].replace_range(..2, "ff");
        assert!(!verify_selected(
            "g", &root, &bad, "r4", "v1", &digest, payload
        ));
    }
}
