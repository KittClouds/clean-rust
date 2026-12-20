use crate::Error;
use memmap2::{Mmap, MmapOptions};
use std::collections::BTreeMap;
use std::fs::File;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;

#[derive(Debug, Clone)]
pub struct PageBody {
    page_size: usize,
    pages: Vec<Arc<[u8]>>,
    logical_len: usize,
}

#[derive(Debug, Clone)]
pub struct TreeBody {
    page_size: usize,
    pages: BTreeMap<usize, Arc<[u8]>>,
    logical_len: usize,
}

#[derive(Debug, Clone, Default)]
pub struct LayoutCost {
    pub full_copy_ns: u128,
    pub vec_cow_ns: u128,
    pub tree_cow_ns: u128,
    pub full_copy_bytes: u64,
    pub vec_new_page_bytes: u64,
    pub tree_new_page_bytes: u64,
    pub vec_pointer_bytes: u64,
    pub tree_pointer_lower_bound_bytes: u64,
    pub touched_pages: u64,
    pub payload_bytes: u64,
}

impl PageBody {
    pub fn new(bytes: &[u8], page_size: usize) -> Result<Self, Error> {
        if page_size == 0 || !page_size.is_power_of_two() {
            return Err(Error::InvalidFixture("page size"));
        }
        let mut pages = Vec::with_capacity(bytes.len().div_ceil(page_size));
        for chunk in bytes.chunks(page_size) {
            pages.push(Arc::<[u8]>::from(chunk));
        }
        Ok(Self {
            page_size,
            pages,
            logical_len: bytes.len(),
        })
    }

    pub fn update(&mut self, offset: usize, value: u8) -> Result<usize, Error> {
        if offset >= self.logical_len {
            return Err(Error::InvalidFixture("storage mutation offset"));
        }
        let page_id = offset / self.page_size;
        let in_page = offset % self.page_size;
        Arc::make_mut(&mut self.pages[page_id])[in_page] = value;
        Ok(page_id)
    }

    pub fn get(&self, offset: usize) -> Option<u8> {
        (offset < self.logical_len)
            .then(|| self.pages[offset / self.page_size][offset % self.page_size])
    }

    pub fn page_count(&self) -> usize {
        self.pages.len()
    }
    pub fn pointer_bytes(&self) -> usize {
        self.pages.capacity() * std::mem::size_of::<Arc<[u8]>>()
    }
}

impl TreeBody {
    pub fn new(bytes: &[u8], page_size: usize) -> Result<Self, Error> {
        if page_size == 0 || !page_size.is_power_of_two() {
            return Err(Error::InvalidFixture("page size"));
        }
        let pages = bytes
            .chunks(page_size)
            .enumerate()
            .map(|(i, chunk)| (i, Arc::<[u8]>::from(chunk)))
            .collect();
        Ok(Self {
            page_size,
            pages,
            logical_len: bytes.len(),
        })
    }

    pub fn update(&mut self, offset: usize, value: u8) -> Result<usize, Error> {
        if offset >= self.logical_len {
            return Err(Error::InvalidFixture("storage mutation offset"));
        }
        let page_id = offset / self.page_size;
        let in_page = offset % self.page_size;
        let page = self.pages.get_mut(&page_id).ok_or(Error::Integrity)?;
        Arc::make_mut(page)[in_page] = value;
        Ok(page_id)
    }

    pub fn get(&self, offset: usize) -> Option<u8> {
        (offset < self.logical_len)
            .then(|| self.pages[&(offset / self.page_size)][offset % self.page_size])
    }

    pub fn page_count(&self) -> usize {
        self.pages.len()
    }
    pub fn pointer_bytes_lower_bound(&self) -> usize {
        self.pages.len() * std::mem::size_of::<(usize, Arc<[u8]>)>()
    }
}

pub fn map_frozen(path: &Path, max_bytes: u64) -> Result<Mmap, Error> {
    let file = File::open(path).map_err(|e| Error::Io(e.to_string()))?;
    if file.metadata().map_err(|e| Error::Io(e.to_string()))?.len() > max_bytes {
        return Err(Error::Limit("mapped frozen payload"));
    }
    // SAFETY: caller opens frozen campaign fixtures read-only and no writer is
    // allowed while the mapping remains alive. Access is bounded by file length.
    unsafe { MmapOptions::new().map(&file) }.map_err(|e| Error::Io(e.to_string()))
}

pub fn compare_layouts(
    bytes: &[u8],
    logical_offsets: &[usize],
    page_size: usize,
) -> Result<LayoutCost, Error> {
    let t0 = Instant::now();
    let mut full = bytes.to_vec();
    for (i, &offset) in logical_offsets.iter().enumerate() {
        if offset >= full.len() {
            return Err(Error::InvalidFixture("full update offset"));
        }
        full[offset] = (i as u8).wrapping_add(17);
    }
    let full_ns = t0.elapsed().as_nanos();

    let base = PageBody::new(bytes, page_size)?;
    let mut vec_body = base.clone();
    let t1 = Instant::now();
    let mut vec_touched = hashbrown::HashSet::new();
    for (i, &offset) in logical_offsets.iter().enumerate() {
        vec_touched.insert(vec_body.update(offset, (i as u8).wrapping_add(17))?);
    }
    let vec_ns = t1.elapsed().as_nanos();

    let mut tree = TreeBody::new(bytes, page_size)?;
    let tree_snapshot = tree.clone();
    let t2 = Instant::now();
    let mut tree_touched = hashbrown::HashSet::new();
    for (i, &offset) in logical_offsets.iter().enumerate() {
        tree_touched.insert(tree.update(offset, (i as u8).wrapping_add(17))?);
    }
    let tree_ns = t2.elapsed().as_nanos();
    if vec_touched.len() != tree_touched.len()
        || logical_offsets
            .iter()
            .any(|&o| vec_body.get(o) != tree.get(o))
    {
        return Err(Error::Integrity);
    }
    // Check parent-generation preservation as a lifecycle invariant.
    if logical_offsets
        .iter()
        .any(|&o| base.get(o) != Some(bytes[o]))
        || tree_snapshot.get(0) != Some(bytes[0])
    {
        return Err(Error::Integrity);
    }
    let pages = vec_touched.len() as u64;
    Ok(LayoutCost {
        full_copy_ns: full_ns,
        vec_cow_ns: vec_ns,
        tree_cow_ns: tree_ns,
        full_copy_bytes: bytes.len() as u64,
        vec_new_page_bytes: pages * page_size as u64,
        tree_new_page_bytes: pages * page_size as u64,
        vec_pointer_bytes: (base.page_count() * std::mem::size_of::<Arc<[u8]>>()) as u64,
        tree_pointer_lower_bound_bytes: tree.pointer_bytes_lower_bound() as u64,
        touched_pages: pages,
        payload_bytes: bytes.len() as u64,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copy_on_write_preserves_parent_and_matches_tree_pages() {
        let source: Vec<u8> = (0..32_768).map(|i| (i % 251) as u8).collect();
        let offsets = [0, 1, 4095, 4096, 4097, 8192, 32767];
        let result = compare_layouts(&source, &offsets, 4096).unwrap();
        assert_eq!(result.touched_pages, 4);
        assert_eq!(result.vec_new_page_bytes, result.tree_new_page_bytes);
        assert_eq!(source[0], 0);
    }

    #[test]
    fn invalid_page_sizes_and_offsets_refuse() {
        assert!(PageBody::new(&[0; 8], 3).is_err());
        let mut p = PageBody::new(&[0; 8], 4).unwrap();
        assert!(p.update(8, 1).is_err());
    }
}
