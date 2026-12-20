//! Independently structured verification controls. This module intentionally uses BTreeMap and a level scan rather than the candidate's hash maps.
use crate::auth::{MerkleProof, MultiProof};
use sha2::{Digest, Sha256};

fn h(parts: &[&[u8]]) -> [u8; 32] {
    let mut s = Sha256::new();
    for p in parts {
        s.update(p);
    }
    s.finalize().into()
}
fn ref_leaf(g: u64, i: u32, b: &[u8]) -> [u8; 32] {
    h(&[
        &[0],
        &g.to_le_bytes(),
        &i.to_le_bytes(),
        &(b.len() as u64).to_le_bytes(),
        b,
    ])
}
fn ref_node(a: &[u8; 32], b: &[u8; 32]) -> [u8; 32] {
    h(&[&[1], a, b])
}
fn ref_root(g: u64, n: u32, x: &[u8; 32]) -> [u8; 32] {
    h(&[&[2], &g.to_le_bytes(), &n.to_le_bytes(), x])
}

pub fn verify_single(p: &MerkleProof, g: u64, root: [u8; 32]) -> bool {
    if p.generation != g || p.index >= p.leaf_count {
        return false;
    }
    let width = p.leaf_count.next_power_of_two();
    if p.siblings.len() != width.trailing_zeros() as usize {
        return false;
    }
    let mut x = ref_leaf(g, p.index, &p.block);
    let mut i = p.index;
    for s in &p.siblings {
        if i % 2 == 0 {
            x = ref_node(&x, s)
        } else {
            x = ref_node(s, &x)
        }
        i /= 2;
    }
    ref_root(g, p.leaf_count, &x) == root
}

pub fn verify_multiproof(p: &MultiProof, g: u64, root: [u8; 32]) -> bool {
    use std::collections::BTreeMap;
    if p.generation != g || p.leaf_count == 0 || p.blocks.is_empty() {
        return false;
    }
    let mut level: BTreeMap<u32, [u8; 32]> = BTreeMap::new();
    let mut used = BTreeMap::new();
    for (i, b) in &p.blocks {
        if *i >= p.leaf_count || level.insert(*i, ref_leaf(g, *i, b)).is_some() {
            return false;
        }
    }
    for (l, i, x) in &p.siblings {
        if used.insert((*l, *i), *x).is_some() {
            return false;
        }
    }
    let mut height = 0u8;
    let mut width = p.leaf_count.next_power_of_two();
    while width > 1 {
        width >>= 1;
        height += 1;
    }
    for l in 0..height {
        let mut parents = std::collections::BTreeSet::new();
        for i in level.keys() {
            parents.insert(*i / 2);
        }
        let mut next = BTreeMap::new();
        for parent in parents {
            let a = parent * 2;
            let b = a + 1;
            let left = level.get(&a).copied().or_else(|| used.remove(&(l, a)));
            let right = level.get(&b).copied().or_else(|| used.remove(&(l, b)));
            let (Some(x), Some(y)) = (left, right) else {
                return false;
            };
            next.insert(parent, ref_node(&x, &y));
        }
        level = next;
    }
    level.len() == 1 && used.is_empty() && ref_root(g, p.leaf_count, &level[&0]) == root
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::auth::MerkleTree;
    #[test]
    fn candidate_and_reference_agree() {
        let t = MerkleTree::new(4, (0..13).map(|i| vec![i as u8; 7]).collect()).unwrap();
        for i in 0..13 {
            let p = t.selected(i).unwrap();
            assert!(verify_single(&p, 4, t.root()));
        }
        let m = t.multiproof(&[0, 2, 5, 6, 12]).unwrap();
        assert!(verify_multiproof(&m, 4, t.root()));
    }
}
