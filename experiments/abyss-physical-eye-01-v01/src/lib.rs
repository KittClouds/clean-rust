pub mod acquisition;
pub mod auth;
pub mod conditional;
pub mod integrated;
pub mod lifecycle;
pub mod placement;
pub mod reference;

pub const CAMPAIGN: &str = "abyss-physical-eye-01-v01";
pub const MAX_OBJECTS: usize = 16_384;
pub const MAX_STATES: usize = 100_000;
pub const MAX_TRANSITIONS: u64 = 1_000_000;
pub const MAX_AUX_BYTES: usize = 268_435_456;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct CostVector {
    pub logical_bytes: u64,
    pub requested_bytes: u64,
    pub materialized_bytes: u64,
    pub copied_bytes: u64,
    pub verified_bytes: u64,
    pub lookup_ops: u64,
    pub hash_ops: u64,
    pub cpu_ops: u64,
    pub setup_count: u64,
}

impl CostVector {
    pub fn componentwise_dominates(self, other: Self) -> bool {
        let a = [
            self.logical_bytes,
            self.requested_bytes,
            self.materialized_bytes,
            self.copied_bytes,
            self.verified_bytes,
            self.lookup_ops,
            self.hash_ops,
            self.cpu_ops,
            self.setup_count,
        ];
        let b = [
            other.logical_bytes,
            other.requested_bytes,
            other.materialized_bytes,
            other.copied_bytes,
            other.verified_bytes,
            other.lookup_ops,
            other.hash_ops,
            other.cpu_ops,
            other.setup_count,
        ];
        a.iter().zip(b).all(|(&x, y)| x <= y) && a.iter().zip(b).any(|(&x, y)| x < y)
    }
    pub fn checked_add(self, other: Self) -> Option<Self> {
        Some(Self {
            logical_bytes: self.logical_bytes.checked_add(other.logical_bytes)?,
            requested_bytes: self.requested_bytes.checked_add(other.requested_bytes)?,
            materialized_bytes: self
                .materialized_bytes
                .checked_add(other.materialized_bytes)?,
            copied_bytes: self.copied_bytes.checked_add(other.copied_bytes)?,
            verified_bytes: self.verified_bytes.checked_add(other.verified_bytes)?,
            lookup_ops: self.lookup_ops.checked_add(other.lookup_ops)?,
            hash_ops: self.hash_ops.checked_add(other.hash_ops)?,
            cpu_ops: self.cpu_ops.checked_add(other.cpu_ops)?,
            setup_count: self.setup_count.checked_add(other.setup_count)?,
        })
    }
}

pub fn check_count(n: usize, max: usize) -> Result<(), &'static str> {
    if n > max {
        Err("RESOURCE_REFUSED_COUNT")
    } else {
        Ok(())
    }
}

/// Unit-preserving Pareto filtering; incompatible integrity contracts must be filtered by callers before comparing.
pub fn pareto_indices(costs: &[CostVector]) -> Vec<usize> {
    (0..costs.len())
        .filter(|&i| {
            !(0..costs.len()).any(|j| i != j && costs[j].componentwise_dominates(costs[i]))
        })
        .collect()
}
pub type PhysicalCostEnvelope = Vec<CostVector>;
