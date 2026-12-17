use hashbrown::{HashMap, HashSet};
use sha2::{Digest, Sha256};

#[derive(Clone, Debug)]
pub struct MerkleProof {
    pub generation: u64,
    pub leaf_count: u32,
    pub index: u32,
    pub block: Vec<u8>,
    pub siblings: Vec<[u8; 32]>,
}

#[derive(Clone, Debug)]
pub struct MultiProof {
    pub generation: u64,
    pub leaf_count: u32,
    pub blocks: Vec<(u32, Vec<u8>)>,
    pub siblings: Vec<(u8, u32, [u8; 32])>,
}

#[derive(Clone, Debug)]
pub struct MerkleTree {
    generation: u64,
    leaf_count: u32,
    levels: Vec<Vec<[u8; 32]>>,
    blocks: Vec<Vec<u8>>,
    root: [u8; 32],
}

fn sha(parts: &[&[u8]]) -> [u8; 32] {
    let mut h = Sha256::new();
    for p in parts {
        h.update(p);
    }
    h.finalize().into()
}

pub fn leaf_hash(generation: u64, index: u32, bytes: &[u8]) -> [u8; 32] {
    let g = generation.to_le_bytes();
    let i = index.to_le_bytes();
    let n = (bytes.len() as u64).to_le_bytes();
    sha(&[&[0], &g, &i, &n, bytes])
}

pub fn node_hash(left: &[u8; 32], right: &[u8; 32]) -> [u8; 32] {
    sha(&[&[1], left, right])
}

fn bind_root(generation: u64, leaf_count: u32, tree_root: &[u8; 32]) -> [u8; 32] {
    sha(&[
        &[2],
        &generation.to_le_bytes(),
        &leaf_count.to_le_bytes(),
        tree_root,
    ])
}

impl MerkleTree {
    pub fn new(generation: u64, blocks: Vec<Vec<u8>>) -> Result<Self, &'static str> {
        if blocks.is_empty() || blocks.len() > crate::MAX_OBJECTS {
            return Err("INVALID_LEAF_COUNT");
        }
        if blocks.iter().any(|b| b.len() > 16 * 1024 * 1024) {
            return Err("RESOURCE_REFUSED_BLOCK_BYTES");
        }
        let payload_bytes = blocks.iter().try_fold(0usize, |sum, block| {
            sum.checked_add(block.len())
                .ok_or("RESOURCE_REFUSED_AUTH_BYTES")
        })?;
        if payload_bytes > crate::MAX_AUX_BYTES {
            return Err("RESOURCE_REFUSED_AUTH_BYTES");
        }
        let leaf_count = u32::try_from(blocks.len()).map_err(|_| "RESOURCE_REFUSED_LEAF_COUNT")?;
        let padded = blocks
            .len()
            .checked_next_power_of_two()
            .ok_or("RESOURCE_REFUSED_LEAF_COUNT")?;
        let mut leaves = Vec::with_capacity(padded);
        for i in 0..padded {
            leaves.push(if i < blocks.len() {
                leaf_hash(generation, i as u32, &blocks[i])
            } else {
                leaf_hash(generation, i as u32, &[])
            });
        }
        let mut levels = vec![leaves];
        while levels.last().unwrap().len() > 1 {
            let prev = levels.last().unwrap();
            let mut next = Vec::with_capacity(prev.len() / 2);
            for pair in prev.chunks_exact(2) {
                next.push(node_hash(&pair[0], &pair[1]));
            }
            levels.push(next);
        }
        let root = bind_root(generation, leaf_count, &levels.last().unwrap()[0]);
        Ok(Self {
            generation,
            leaf_count,
            levels,
            blocks,
            root,
        })
    }
    pub fn root(&self) -> [u8; 32] {
        self.root
    }
    pub fn generation(&self) -> u64 {
        self.generation
    }
    pub fn leaf_count(&self) -> u32 {
        self.leaf_count
    }
    pub fn selected(&self, index: u32) -> Result<MerkleProof, &'static str> {
        if index >= self.leaf_count {
            return Err("INVALID_PROOF_INDEX");
        }
        let mut i = index as usize;
        let mut siblings = Vec::with_capacity(self.levels.len() - 1);
        for level in &self.levels[..self.levels.len() - 1] {
            siblings.push(level[i ^ 1]);
            i >>= 1;
        }
        Ok(MerkleProof {
            generation: self.generation,
            leaf_count: self.leaf_count,
            index,
            block: self.blocks[index as usize].clone(),
            siblings,
        })
    }
    pub fn multiproof(&self, indices: &[u32]) -> Result<MultiProof, &'static str> {
        if indices.is_empty()
            || indices.windows(2).any(|w| w[0] >= w[1])
            || indices.iter().any(|&i| i >= self.leaf_count)
        {
            return Err("INVALID_MULTIPROOF_INDICES");
        }
        let mut active: HashSet<u32> = indices.iter().copied().collect();
        let mut proof = Vec::new();
        for (level, nodes) in self.levels[..self.levels.len() - 1].iter().enumerate() {
            let mut next = HashSet::with_capacity(active.len());
            for &i in &active {
                let sib = i ^ 1;
                if !active.contains(&sib) {
                    proof.push((level as u8, sib, nodes[sib as usize]));
                }
                next.insert(i >> 1);
            }
            active = next;
        }
        proof.sort_unstable_by_key(|x| (x.0, x.1));
        let blocks = indices
            .iter()
            .map(|&i| (i, self.blocks[i as usize].clone()))
            .collect();
        Ok(MultiProof {
            generation: self.generation,
            leaf_count: self.leaf_count,
            blocks,
            siblings: proof,
        })
    }
}

pub fn verify_selected(
    proof: &MerkleProof,
    expected_generation: u64,
    expected_root: [u8; 32],
) -> bool {
    if proof.generation != expected_generation || proof.index >= proof.leaf_count {
        return false;
    }
    let height = proof.leaf_count.next_power_of_two().trailing_zeros() as usize;
    if proof.siblings.len() != height {
        return false;
    }
    let mut h = leaf_hash(proof.generation, proof.index, &proof.block);
    let mut i = proof.index;
    for sibling in &proof.siblings {
        h = if i & 1 == 0 {
            node_hash(&h, sibling)
        } else {
            node_hash(sibling, &h)
        };
        i >>= 1;
    }
    bind_root(proof.generation, proof.leaf_count, &h) == expected_root
}

pub fn verify_multi(proof: &MultiProof, expected_generation: u64, expected_root: [u8; 32]) -> bool {
    if proof.generation != expected_generation || proof.leaf_count == 0 || proof.blocks.is_empty() {
        return false;
    }
    if proof.blocks.len() > crate::MAX_OBJECTS || proof.siblings.len() > crate::MAX_AUX_BYTES / 37 {
        return false;
    }
    if proof.blocks.windows(2).any(|w| w[0].0 >= w[1].0)
        || proof.blocks.iter().any(|(i, _)| *i >= proof.leaf_count)
    {
        return false;
    }
    let height = proof.leaf_count.next_power_of_two().trailing_zeros() as u8;
    if proof
        .siblings
        .windows(2)
        .any(|w| (w[0].0, w[0].1) >= (w[1].0, w[1].1))
        || proof
            .siblings
            .iter()
            .any(|(l, i, _)| *l >= height || *i >= proof.leaf_count.next_power_of_two() >> l)
    {
        return false;
    }
    let mut current: HashMap<u32, [u8; 32]> = proof
        .blocks
        .iter()
        .map(|(i, b)| (*i, leaf_hash(proof.generation, *i, b)))
        .collect();
    let mut siblings: HashMap<(u8, u32), [u8; 32]> = proof
        .siblings
        .iter()
        .map(|(l, i, h)| ((*l, *i), *h))
        .collect();
    for level in 0..height {
        let mut parents = HashSet::new();
        for i in current.keys() {
            parents.insert(*i >> 1);
        }
        let mut next = HashMap::with_capacity(parents.len());
        for p in parents {
            let l = p * 2;
            let r = l + 1;
            let left = current
                .get(&l)
                .copied()
                .or_else(|| siblings.remove(&(level, l)));
            let right = current
                .get(&r)
                .copied()
                .or_else(|| siblings.remove(&(level, r)));
            let (Some(a), Some(b)) = (left, right) else {
                return false;
            };
            next.insert(p, node_hash(&a, &b));
        }
        current = next;
    }
    if !siblings.is_empty() || current.len() != 1 {
        return false;
    }
    bind_root(proof.generation, proof.leaf_count, &current[&0]) == expected_root
}

pub fn proof_wire_bytes(proof: &MultiProof) -> usize {
    proof.blocks.iter().map(|(_, b)| b.len() + 4).sum::<usize>()
        + proof.siblings.len() * (1 + 4 + 32)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn selected_proof_and_negative_controls() {
        let t = MerkleTree::new(7, (0..8).map(|i| vec![i]).collect()).unwrap();
        let root = t.root();
        let p = t.selected(3).unwrap();
        assert!(verify_selected(&p, 7, root));
        assert!(!verify_selected(&p, 8, root));
        assert!(!verify_selected(&p, 7, [0; 32]));
        let mut bad = p.clone();
        bad.index = 2;
        assert!(!verify_selected(&bad, 7, root));
        let mut bad = p.clone();
        bad.siblings.pop();
        assert!(!verify_selected(&bad, 7, root));
        let mut bad = p.clone();
        bad.block[0] ^= 1;
        assert!(!verify_selected(&bad, 7, root));
    }
    #[test]
    fn shared_proof_reuses_common_siblings() {
        let t = MerkleTree::new(11, (0..16).map(|i| vec![i as u8; 32]).collect()).unwrap();
        let p = t.multiproof(&[0, 1, 2, 3, 8, 9]).unwrap();
        assert!(verify_multi(&p, 11, t.root()));
        let separate = (0..6)
            .map(|i| t.selected([0, 1, 2, 3, 8, 9][i]).unwrap().siblings.len())
            .sum::<usize>();
        assert!(p.siblings.len() < separate);
        let mut bad = p.clone();
        bad.siblings.pop();
        assert!(!verify_multi(&bad, 11, t.root()));
    }
    #[test]
    fn unrelated_corruption_is_outside_selected_contract() {
        let blocks: Vec<Vec<u8>> = (0..8).map(|i| vec![i; 4]).collect();
        let t = MerkleTree::new(2, blocks.clone()).unwrap();
        let p = t.selected(0).unwrap();
        let mut changed = blocks;
        changed[7][0] ^= 1;
        assert!(verify_selected(&p, 2, t.root()));
        assert_ne!(MerkleTree::new(2, changed).unwrap().root(), t.root());
    }
}
