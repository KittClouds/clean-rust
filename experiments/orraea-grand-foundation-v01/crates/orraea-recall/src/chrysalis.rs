//! Exact Chrysalis lookup over caller-supplied lexical observations.

use incremental_fst::IncrementalFstMap;

pub const MAX_KEYS: usize = 200_000;
pub const MAX_KEY_BYTES: usize = 256;
const BULK_LIMIT: usize = 4096;

pub struct ExactLexicon<T> {
    map: IncrementalFstMap,
    values: Box<[T]>,
}

impl<T> ExactLexicon<T> {
    pub fn build(entries: Vec<(String, T)>) -> Result<Self, String> {
        if entries.len() > MAX_KEYS {
            return Err("Chrysalis logical key limit exceeded".into());
        }
        if entries.iter().any(|(key, _)| key.is_empty() || key.len() > MAX_KEY_BYTES) {
            return Err("Chrysalis key outside the supported byte range".into());
        }
        if entries.windows(2).any(|pair| pair[0].0 >= pair[1].0) {
            return Err("Chrysalis keys must be sorted and unique".into());
        }
        let map = IncrementalFstMap::new(None).map_err(|e| e.to_string())?;
        for (batch, chunk) in entries.chunks(BULK_LIMIT).enumerate() {
            map.bulk_insert(chunk.iter().enumerate().map(|(i, (key, _))| {
                (key.as_bytes(), (batch * BULK_LIMIT + i) as u64)
            })).map_err(|e| e.to_string())?;
            map.finish_bulk_operations_and_rebuild_if_needed().map_err(|e| e.to_string())?;
        }
        Ok(Self {
            map,
            values: entries.into_iter().map(|(_, value)| value).collect(),
        })
    }

    pub fn get(&self, key: &str) -> Result<Option<&T>, String> {
        if key.is_empty() || key.len() > MAX_KEY_BYTES {
            return Err("Chrysalis key outside the supported byte range".into());
        }
        self.map.get(key.as_bytes()).map_err(|e| e.to_string())?
            .map(|id| self.values.get(id as usize).ok_or_else(|| "invalid Chrysalis value".to_string()))
            .transpose()
    }
}
