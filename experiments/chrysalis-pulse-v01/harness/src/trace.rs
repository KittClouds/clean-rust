//! Logical operation traces for workloads W0–W5. Generated before any run, independent of
//! policy, so every policy replays the same operations. Fingerprints are SHA-256.

use crate::keys::MAX_INDEX;
use crate::rng::SplitMix64;
use sha2::{Digest, Sha256};

pub const OP_INSERT: u8 = 1;
pub const OP_REMOVE: u8 = 2;
pub const OP_CONTAINS: u8 = 3;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Op {
    pub kind: u8,
    /// Universe index; the key is `keys::key_bytes(seed, index)`.
    pub index: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Workload {
    W0,
    W1,
    W2,
    W3,
    W4,
    W5,
}

impl Workload {
    pub const ALL: [Workload; 6] = [
        Workload::W0,
        Workload::W1,
        Workload::W2,
        Workload::W3,
        Workload::W4,
        Workload::W5,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Workload::W0 => "W0",
            Workload::W1 => "W1",
            Workload::W2 => "W2",
            Workload::W3 => "W3",
            Workload::W4 => "W4",
            Workload::W5 => "W5",
        }
    }

    pub fn parse(text: &str) -> Option<Workload> {
        Workload::ALL.into_iter().find(|w| w.name() == text)
    }

    fn stream_id(self) -> u64 {
        self as u64 + 1
    }
}

#[derive(Debug, Clone)]
pub struct Trace {
    pub workload: Workload,
    /// Base size: universe indices `0..base` are preloaded, live, before the first operation.
    pub base: u64,
    pub seed: u64,
    pub ops: Vec<Op>,
}

impl Trace {
    /// One past the largest universe index any operation uses.
    pub fn universe(&self) -> u64 {
        3 * self.base
    }

    pub fn sha256(&self) -> String {
        let mut hasher = Sha256::new();
        hasher.update(
            format!(
                "pulse-trace/v01\nworkload={}\nbase={}\nseed={}\nops={}\n",
                self.workload.name(),
                self.base,
                self.seed,
                self.ops.len()
            )
            .as_bytes(),
        );
        for op in &self.ops {
            hasher.update([op.kind]);
            hasher.update(op.index.to_le_bytes());
        }
        format!("{:x}", hasher.finalize())
    }
}

fn permutation(rng: &mut SplitMix64, n: u64) -> Vec<u64> {
    let mut values: Vec<u64> = (0..n).collect();
    for i in (1..values.len()).rev() {
        let j = rng.below(i as u64 + 1) as usize;
        values.swap(i, j);
    }
    values
}

/// Generates the trace. Every workload has exactly `2 * base` operations.
pub fn generate(workload: Workload, base: u64, seed: u64) -> Trace {
    assert!(base >= 10, "base too small for the workload definitions");
    assert!(3 * base <= MAX_INDEX, "base exceeds the key suffix range");
    let mut rng = SplitMix64::new(
        seed.wrapping_mul(0x0000_0100_0000_01B3)
            ^ workload.stream_id().wrapping_mul(0xD6E8_FEB8_6659_FD93),
    );
    let b = base;
    let ops: Vec<Op> = match workload {
        // W0 growth: fresh inserts only.
        Workload::W0 => (0..2 * b)
            .map(|i| Op { kind: OP_INSERT, index: b + i })
            .collect(),
        // W1 redundancy: 50/50 insert/remove over a hot set of base keys, so most inserts are
        // no-ops and removes tombstone and then cancel.
        Workload::W1 => {
            let hot = (b / 10).max(1);
            let mut out = Vec::with_capacity(2 * b as usize);
            for _ in 0..2 * b {
                let index = rng.below(hot);
                let kind = if rng.below(2) == 0 { OP_INSERT } else { OP_REMOVE };
                out.push(Op { kind, index });
            }
            out
        }
        // W2 transience: each arrival removes itself after a lifetime. 60% last 1–64 ticks,
        // 40% last 5000–50000 ticks. Base keys are never touched.
        Workload::W2 => {
            let mut events: Vec<(u64, u64, Op)> = Vec::with_capacity(2 * b as usize);
            for i in 0..b {
                let life = if rng.below(10) < 6 {
                    1 + rng.below(64)
                } else {
                    5_000 + rng.below(45_001)
                };
                let index = b + i;
                events.push((i, 2 * i, Op { kind: OP_INSERT, index }));
                events.push((i + life, 2 * i + 1, Op { kind: OP_REMOVE, index }));
            }
            events.sort_by_key(|(time, seq, _)| (*time, *seq));
            events.into_iter().map(|(_, _, op)| op).collect()
        }
        // W3 revision: remove a base key, insert a revised fresh key, in a random order.
        Workload::W3 => {
            let perm = permutation(&mut rng, b);
            let mut out = Vec::with_capacity(2 * b as usize);
            for (j, old) in perm.iter().enumerate() {
                out.push(Op { kind: OP_REMOVE, index: *old });
                out.push(Op { kind: OP_INSERT, index: b + j as u64 });
            }
            out
        }
        // W4 retrieval: 90% contains over the base and its fresh neighbourhood, 10% mutation.
        Workload::W4 => {
            let mut out = Vec::with_capacity(2 * b as usize);
            for _ in 0..2 * b {
                if rng.below(10) < 9 {
                    out.push(Op { kind: OP_CONTAINS, index: rng.below(2 * b) });
                } else if rng.below(2) == 0 {
                    out.push(Op { kind: OP_INSERT, index: b + rng.below(b) });
                } else {
                    out.push(Op { kind: OP_REMOVE, index: rng.below(b) });
                }
            }
            out
        }
        // W5 phase shift: growth for half the trace, then removal of every base key in random
        // order for the other half.
        Workload::W5 => {
            let mut out = Vec::with_capacity(2 * b as usize);
            for i in 0..b {
                out.push(Op { kind: OP_INSERT, index: b + i });
            }
            let perm = permutation(&mut rng, b);
            for index in perm {
                out.push(Op { kind: OP_REMOVE, index });
            }
            out
        }
    };
    assert_eq!(ops.len() as u64, 2 * b, "every workload has 2 * base operations");
    Trace {
        workload,
        base,
        seed,
        ops,
    }
}
