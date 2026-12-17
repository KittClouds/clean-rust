use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Population {
    pub schema: String,
    pub seed_root: u64,
    pub generation: String,
    pub models: Vec<Model>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Model {
    pub id: String,
    pub stratum: String,
    pub world_count: usize,
    pub verdict: Vec<u8>,
    pub operations: BTreeMap<String, Operation>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Operation {
    pub next: Vec<u8>,
    pub receipt: Vec<u8>,
}

impl Model {
    pub fn validate(&self) -> Result<(), String> {
        if !(1..=8).contains(&self.world_count) {
            return Err(format!("{}: world count outside 1..=8", self.id));
        }
        if self.verdict.len() != self.world_count {
            return Err(format!("{}: verdict vector length mismatch", self.id));
        }
        if self.verdict.iter().any(|&v| v > 1) {
            return Err(format!("{}: verdict outside binary domain", self.id));
        }
        if self.operations.len() != 2
            || !self.operations.contains_key("a")
            || !self.operations.contains_key("b")
        {
            return Err(format!("{}: expected exactly operations a and b", self.id));
        }
        for (name, op) in &self.operations {
            if op.next.len() != self.world_count || op.receipt.len() != self.world_count {
                return Err(format!(
                    "{}:{name}: operation vector length mismatch",
                    self.id
                ));
            }
            if op.next.iter().any(|&x| usize::from(x) >= self.world_count) {
                return Err(format!(
                    "{}:{name}: successor outside world domain",
                    self.id
                ));
            }
            if op.receipt.iter().any(|&x| x > 1) {
                return Err(format!("{}:{name}: receipt outside binary domain", self.id));
            }
        }
        Ok(())
    }

    pub fn cell_count(&self) -> usize {
        1usize << self.world_count
    }

    pub fn full_cell(&self) -> u16 {
        ((1u16 << self.world_count) - 1) as u16
    }

    pub fn output_mask(&self, cell: u16) -> u8 {
        let mut out = 0u8;
        for world in 0..self.world_count {
            if cell & (1u16 << world) != 0 {
                out |= 1u8 << self.verdict[world];
            }
        }
        out
    }

    pub fn step(&self, cell: u16, operation_index: usize, receipt: u8) -> u16 {
        let op = self.operation_by_index(operation_index);
        let mut next = 0u16;
        for world in 0..self.world_count {
            if cell & (1u16 << world) != 0 && op.receipt[world] == receipt {
                next |= 1u16 << op.next[world];
            }
        }
        next
    }

    pub fn operation_by_index(&self, index: usize) -> &Operation {
        match index {
            0 => &self.operations["a"],
            1 => &self.operations["b"],
            _ => unreachable!("only two validated operations"),
        }
    }
}
