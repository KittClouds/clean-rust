//! Packed, copyable state; allocation-free transition kernel and reverse CSR Dijkstra.
use crate::schema::{Frame, MAX_SLOTS};
use anyhow::{Result, ensure};
use hashbrown::HashMap;
use std::{cmp::Reverse, collections::BinaryHeap};

pub const CAP: usize = 4096;
pub type State = [u8; MAX_SLOTS];

#[derive(Clone, Copy)]
pub struct Clause {
    pub slot: u8,
    pub equal: bool,
    pub value: u8,
}

impl Clause {
    #[inline]
    pub fn test(&self, s: &State) -> bool {
        (s[self.slot as usize] == self.value) == self.equal
    }
}

pub fn clauses(cs: &[(usize, String, u8)]) -> Vec<Clause> {
    cs.iter()
        .map(|(s, op, v)| Clause {
            slot: *s as u8,
            equal: op == "eq",
            value: *v,
        })
        .collect()
}

pub struct Op {
    pub pre: Vec<Clause>,
    pub permission: Vec<Clause>,
    pub effects: Vec<(usize, u8)>,
    pub binding: bool,
}

struct ScheduledOp {
    at: u8,
    when: Vec<Clause>,
    effects: Vec<(usize, u8)>,
}

pub struct World<'a> {
    pub frame: &'a Frame,
    pub ops: Vec<Op>,
    pub goal: Vec<Clause>,
    scheduled: Vec<ScheduledOp>,
    pub by_first: Vec<Vec<u16>>,
    domain_masks: [[u64; 4]; MAX_SLOTS],
}

impl<'a> World<'a> {
    pub fn new(f: &'a Frame) -> Self {
        let ops: Vec<_> = f
            .actions
            .iter()
            .map(|a| Op {
                pre: clauses(&a.preconditions),
                permission: clauses(&a.permission),
                effects: a.effects.clone(),
                binding: f.binding_valid(a),
            })
            .collect();
        let mut by_first = vec![Vec::new(); 256];
        for v in &f.domains[0] {
            for (i, a) in ops.iter().enumerate() {
                if a.pre
                    .first()
                    .is_none_or(|c| c.slot != 0 || !c.equal || c.value == *v)
                {
                    by_first[*v as usize].push(i as u16);
                }
            }
        }
        let mut domain_masks = [[0u64; 4]; MAX_SLOTS];
        for (i, d) in f.domains.iter().enumerate() {
            for v in d {
                domain_masks[i][(*v / 64) as usize] |= 1u64 << (*v % 64);
            }
        }
        Self {
            frame: f,
            ops,
            goal: clauses(&f.goal),
            scheduled: f
                .scheduled
                .iter()
                .map(|e| ScheduledOp {
                    at: e.at,
                    when: clauses(&e.when),
                    effects: e.effects.clone(),
                })
                .collect(),
            by_first,
            domain_masks,
        }
    }

    #[inline]
    pub fn valid(&self, s: &State) -> bool {
        let n = self.frame.slots.len();
        if (0..n).any(|i| self.domain_masks[i][(s[i] / 64) as usize] & (1u64 << (s[i] % 64)) == 0)
        {
            return false;
        }
        match self.frame.validity.as_deref() {
            Some("distinct") | Some("distinct_01") => s[0] != s[1],
            Some("sudoku4") => {
                let mut rows = [0u8; 4];
                let mut cols = [0u8; 4];
                let mut boxes = [0u8; 4];
                for (i, v) in s[..16].iter().enumerate() {
                    if *v == 0 {
                        continue;
                    }
                    let bit = 1u8 << *v;
                    let (r, c) = (i / 4, i % 4);
                    let b = (r / 2) * 2 + c / 2;
                    if (rows[r] | cols[c] | boxes[b]) & bit != 0 {
                        return false;
                    }
                    rows[r] |= bit;
                    cols[c] |= bit;
                    boxes[b] |= bit;
                }
                true
            }
            _ => true,
        }
    }

    #[inline]
    pub fn permitted(&self, s: &State, i: usize) -> bool {
        self.ops[i].permission.iter().all(|c| c.test(s))
    }

    #[inline]
    pub fn goal(&self, s: &State) -> bool {
        self.goal.iter().all(|c| c.test(s))
    }

    #[inline]
    pub fn step(&self, s: &State, i: usize) -> Option<State> {
        let a = &self.ops[i];
        if !a.binding || !a.pre.iter().all(|c| c.test(s)) {
            return None;
        }
        let mut t = *s;
        for (slot, value) in &a.effects {
            t[*slot] = *value;
        }
        if let Some(c) = &self.frame.clock {
            t[c.slot] = (t[c.slot] as u16 + 1).min(c.maximum as u16) as u8;
            for event in &self.scheduled {
                if t[c.slot] >= event.at && event.when.iter().all(|p| p.test(&t)) {
                    for (slot, value) in &event.effects {
                        t[*slot] = *value;
                    }
                }
            }
        }
        self.valid(&t).then_some(t)
    }

    pub fn completions(&self) -> Result<(Vec<State>, Vec<usize>)> {
        let mut s = [0u8; MAX_SLOTS];
        let mut missing = Vec::new();
        for (i, value) in s.iter_mut().enumerate().take(self.frame.slots.len()) {
            if let Some(v) = self.frame.observation.get(&i.to_string()) {
                *value = *v;
            } else {
                missing.push(i);
            }
        }
        let combinations = missing.iter().try_fold(1usize, |n, i| {
            n.checked_mul(self.frame.domains[*i].len())
                .filter(|n| *n <= 1_000_000)
        });
        ensure!(combinations.is_some(), "COMPLETION_ENUMERATION_CAP");
        let mut states = Vec::new();
        fn visit(w: &World, s: &mut State, missing: &[usize], out: &mut Vec<State>) -> Result<()> {
            if let Some((i, rest)) = missing.split_first() {
                for v in &w.frame.domains[*i] {
                    s[*i] = *v;
                    visit(w, s, rest, out)?;
                }
            } else if w.valid(s) {
                ensure!(out.len() < CAP, "COMPLETION_STATE_CAP");
                out.push(*s);
            }
            Ok(())
        }
        visit(self, &mut s, &missing, &mut states)?;
        ensure!(!states.is_empty(), "NO_ADMISSIBLE_COMPLETION");
        Ok((states, missing))
    }
}

#[derive(Clone, Copy)]
struct Edge {
    from: u32,
    action: u16,
}

pub struct Search {
    pub states: Vec<State>,
    pub index: HashMap<State, u32>,
    pub distances: [Vec<Option<u64>>; 3],
    pub edge_count: usize,
}

impl Search {
    pub fn build(w: &World, starts: &[State]) -> Result<Self> {
        let mut states = Vec::with_capacity(CAP.min(512));
        let mut index = HashMap::with_capacity(CAP.min(512));
        for s in starts {
            if !index.contains_key(s) {
                ensure!(states.len() < CAP, "STATE_CAP_EXCEEDED");
                index.insert(*s, states.len() as u32);
                states.push(*s);
            }
        }
        let mut edges = Vec::<(u32, Edge)>::new();
        let mut cursor = 0;
        while cursor < states.len() {
            let s = states[cursor];
            for a in &w.by_first[s[0] as usize] {
                if let Some(t) = w.step(&s, *a as usize) {
                    let to = if let Some(i) = index.get(&t) {
                        *i
                    } else {
                        ensure!(states.len() < CAP, "STATE_CAP_EXCEEDED");
                        let i = states.len() as u32;
                        index.insert(t, i);
                        states.push(t);
                        i
                    };
                    edges.push((
                        to,
                        Edge {
                            from: cursor as u32,
                            action: *a,
                        },
                    ));
                }
            }
            cursor += 1;
        }
        let mut offsets = vec![0usize; states.len() + 1];
        for (to, _) in &edges {
            offsets[*to as usize + 1] += 1;
        }
        for i in 1..offsets.len() {
            offsets[i] += offsets[i - 1];
        }
        let mut heads = offsets.clone();
        let mut reverse = vec![Edge { from: 0, action: 0 }; edges.len()];
        for (to, e) in &edges {
            reverse[heads[*to as usize]] = *e;
            heads[*to as usize] += 1;
        }
        let distances = std::array::from_fn(|mode| {
            let mut d = vec![None; states.len()];
            let mut heap = BinaryHeap::new();
            for (i, s) in states.iter().enumerate() {
                if w.goal(s) {
                    d[i] = Some(0);
                    heap.push(Reverse((0u64, i)));
                }
            }
            while let Some(Reverse((cost, to))) = heap.pop() {
                if d[to] != Some(cost) {
                    continue;
                }
                for e in &reverse[offsets[to]..offsets[to + 1]] {
                    let from = e.from as usize;
                    let a = &w.frame.actions[e.action as usize];
                    if mode == 2 && !w.permitted(&states[from], e.action as usize) {
                        continue;
                    }
                    let weight = match mode {
                        0 => 1,
                        1 => a.environment_cost as u64,
                        _ => a.environment_cost as u64 + a.policy_cost as u64,
                    };
                    let next = cost + weight;
                    if d[from].is_none_or(|old| next < old) {
                        d[from] = Some(next);
                        heap.push(Reverse((next, from)));
                    }
                }
            }
            d
        });
        Ok(Self {
            states,
            index,
            distances,
            edge_count: edges.len(),
        })
    }

    #[inline]
    pub fn distance(&self, s: &State, mode: usize) -> Option<u64> {
        self.distances[mode][self.index[s] as usize]
    }
}
