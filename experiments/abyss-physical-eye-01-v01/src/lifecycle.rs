use crate::placement::Placement;
use sha2::{Digest, Sha256};

#[derive(Clone, Debug)]
pub struct PhysicalStore {
    pub generation: u64,
    pub source_generation: u64,
    pub placement: Placement,
    pub records: Vec<Vec<u8>>,
    logical_to_slot: Box<[u32]>,
}
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct MigrationReceipt {
    pub prior_generation: u64,
    pub new_generation: u64,
    pub source_generation: u64,
    pub moved_bytes: u64,
    pub mapping_sha256: String,
    pub preserved_logical_ids: usize,
}
fn mapping_hash(order: &[u32], row_bytes: usize) -> Result<String, &'static str> {
    let mut h = Sha256::new();
    let row_bytes = u64::try_from(row_bytes).map_err(|_| "OFFSET_OVERFLOW")?;
    for (slot, &id) in order.iter().enumerate() {
        h.update(id.to_le_bytes());
        let offset = u64::try_from(slot)
            .map_err(|_| "OFFSET_OVERFLOW")?
            .checked_mul(row_bytes)
            .ok_or("OFFSET_OVERFLOW")?;
        h.update(offset.to_le_bytes());
    }
    Ok(format!("{:x}", h.finalize()))
}
impl PhysicalStore {
    pub fn new(
        generation: u64,
        source_generation: u64,
        records: Vec<Vec<u8>>,
        placement: Placement,
    ) -> Result<Self, &'static str> {
        if records.len() != placement.order.len()
            || records
                .iter()
                .any(|r| r.len() != records.first().map_or(0, Vec::len))
        {
            return Err("STORE_SHAPE_MISMATCH");
        }
        let payload_bytes = records.iter().try_fold(0usize, |sum, record| {
            sum.checked_add(record.len())
                .ok_or("RESOURCE_REFUSED_STORE_BYTES")
        })?;
        if payload_bytes > crate::MAX_AUX_BYTES {
            return Err("RESOURCE_REFUSED_STORE_BYTES");
        }
        let checked = Placement::from_order(placement.order.clone(), placement.page_capacity)?;
        let logical_to_slot = checked
            .order
            .iter()
            .enumerate()
            .map(|(slot, &id)| (id, slot as u32))
            .collect::<Vec<_>>();
        let mut slots = vec![u32::MAX; records.len()];
        for (id, slot) in logical_to_slot {
            slots[id as usize] = slot;
        }
        Ok(Self {
            generation,
            source_generation,
            placement: checked,
            records,
            logical_to_slot: slots.into_boxed_slice(),
        })
    }
    pub fn read(&self, id: u32) -> Result<&[u8], &'static str> {
        let slot = *self
            .logical_to_slot
            .get(id as usize)
            .ok_or("UNKNOWN_LOGICAL_ID")? as usize;
        if slot == u32::MAX as usize {
            return Err("UNKNOWN_LOGICAL_ID");
        }
        self.records
            .get(slot)
            .map(Vec::as_slice)
            .ok_or("INVALID_SLOT_MAP")
    }
    pub fn repack(
        &self,
        new_order: Vec<u32>,
        next_generation: u64,
    ) -> Result<(Self, MigrationReceipt), &'static str> {
        if next_generation <= self.generation {
            return Err("GENERATION_NOT_MONOTONE");
        }
        let p = Placement::from_order(new_order, self.placement.page_capacity)?;
        if p.order.len() != self.records.len() {
            return Err("STORE_SHAPE_MISMATCH");
        }
        let row_bytes = self.records.first().map_or(0, Vec::len);
        let mut moved = 0u64;
        let mut records = Vec::with_capacity(self.records.len());
        for &id in &p.order {
            let b = self.read(id)?.to_vec();
            moved = moved.checked_add(b.len() as u64).ok_or("COST_OVERFLOW")?;
            records.push(b);
        }
        let receipt = MigrationReceipt {
            prior_generation: self.generation,
            new_generation: next_generation,
            source_generation: self.source_generation,
            moved_bytes: moved,
            mapping_sha256: mapping_hash(&p.order, row_bytes)?,
            preserved_logical_ids: p.order.len(),
        };
        let mut slots = vec![u32::MAX; self.logical_to_slot.len()];
        for (slot, &id) in p.order.iter().enumerate() {
            slots[id as usize] = slot as u32;
        }
        Ok((
            Self {
                generation: next_generation,
                source_generation: self.source_generation,
                placement: p,
                records,
                logical_to_slot: slots.into_boxed_slice(),
            },
            receipt,
        ))
    }
    pub fn mutate(
        &self,
        id: u32,
        new_bytes: Vec<u8>,
        next_generation: u64,
    ) -> Result<(Self, MigrationReceipt), &'static str> {
        if next_generation <= self.generation {
            return Err("GENERATION_NOT_MONOTONE");
        }
        let row_bytes = self.records.first().map_or(0, Vec::len);
        if new_bytes.len() != row_bytes {
            return Err("MUTATION_LENGTH_MISMATCH");
        }
        if id as usize >= self.records.len() {
            return Err("UNKNOWN_LOGICAL_ID");
        }
        let mut logical: Vec<Vec<u8>> = (0..self.records.len())
            .map(|i| self.read(i as u32).map(ToOwned::to_owned))
            .collect::<Result<_, _>>()?;
        logical[id as usize] = new_bytes;
        let mut physical = Vec::with_capacity(logical.len());
        for &i in &self.placement.order {
            physical.push(logical[i as usize].clone())
        }
        let moved_bytes = u64::try_from(row_bytes)
            .map_err(|_| "COST_OVERFLOW")?
            .checked_mul(u64::try_from(logical.len()).map_err(|_| "COST_OVERFLOW")?)
            .ok_or("COST_OVERFLOW")?;
        let receipt = MigrationReceipt {
            prior_generation: self.generation,
            new_generation: next_generation,
            source_generation: self.source_generation,
            moved_bytes,
            mapping_sha256: mapping_hash(&self.placement.order, row_bytes)?,
            preserved_logical_ids: logical.len(),
        };
        if next_generation <= self.generation {
            return Err("GENERATION_NOT_MONOTONE");
        }
        Ok((
            Self {
                generation: next_generation,
                source_generation: self.source_generation,
                placement: self.placement.clone(),
                records: physical,
                logical_to_slot: self.logical_to_slot.clone(),
            },
            receipt,
        ))
    }
    pub fn retained_bytes(&self) -> u64 {
        self.records.iter().map(|r| r.len() as u64).sum()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn relocation_and_mutation_create_new_generation() {
        let p = Placement::from_order(vec![0, 1, 2, 3], 2).unwrap();
        let s = PhysicalStore::new(1, 9, (0..4).map(|i| vec![i; 8]).collect(), p).unwrap();
        let old = s.read(0).unwrap().to_vec();
        let (t, r) = s.repack(vec![2, 3, 0, 1], 2).unwrap();
        assert_eq!(r.moved_bytes, 32);
        assert_eq!(t.read(0).unwrap(), old);
        assert_eq!(s.generation, 1);
        let (u, m) = t.mutate(0, vec![99; 8], 3).unwrap();
        assert_eq!(m.new_generation, 3);
        assert_eq!(u.read(0).unwrap(), &[99; 8]);
        assert_eq!(t.read(0).unwrap(), old);
    }
    #[test]
    fn wrong_generation_and_unknown_ids_fail() {
        let p = Placement::from_order(vec![0, 1], 1).unwrap();
        let s = PhysicalStore::new(4, 1, vec![vec![1], vec![2]], p).unwrap();
        assert_eq!(
            s.repack(vec![0, 1], 4).unwrap_err(),
            "GENERATION_NOT_MONOTONE"
        );
        assert_eq!(s.read(3), Err("UNKNOWN_LOGICAL_ID"));
    }
}
