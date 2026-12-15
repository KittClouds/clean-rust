//! AE-02D Unconditional Functional-Coordinate Source-Map Algebra.
//!
//! For unconditional compositions of {COPY, MOVE, SWAP, CLEAR} over `n` formal slots (1..=n):
//! - Virtual slot `0` denotes EMPTY (`x_0 = Empty`) and satisfies `a_F(0) = 0`.
//! - Every output coordinate `j in 1..=n` originates from `a_F(j) in 0..=n`: `F(x)_j = x_{a_F(j)}`.
//! - Function composition `G o F` (`F` applied first, then `G`) obeys:
//!       `a_{G o F}(j) = a_F(a_G(j))`.

use crate::world::{apply_prim_ops_atomic, bytes_to_states, states_to_bytes, ObsVal, StateVal, VerbProgram, WorldError};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

/// 1-based functional coordinate representation (`coords.len() == n`, values in `0..=n`, `0 == Empty`).
/// E.g., for `n=3`, `a_F = [2, 1, 3]` means output slot 0 gets input 1 (`2`), slot 1 gets input 0 (`1`), slot 2 gets input 2 (`3`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub struct SourceMap {
    pub arity: u8,
    /// 1-based source coordinates for slots 0..arity (`0 = Empty`, `1..=arity = input slot idx + 1`).
    pub coords: Vec<u8>,
}

/// Exact factorized uncertainty sets `C_j subseteq {0..=arity}` per coordinate `j`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CoordinateVersionSpace {
    pub arity: u8,
    pub candidates_per_slot: Vec<Vec<u8>>,
    pub observations_used: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceMapInspection {
    pub arity: u8,
    pub coords: Vec<u8>,
    pub is_identity: bool,
    pub is_bijection: bool,
    pub zeroed_slots: Vec<u8>,
    pub duplicated_sources: Vec<u8>,
    pub exact_program_domain_scoped: &'static str,
}

impl SourceMap {
    /// `create`: Create and validate a SourceMap from 1-based source coordinates (`0 = Empty`, `1..=arity = slot+1`).
    pub fn create(arity: u8, coords: Vec<u8>) -> Result<Self, WorldError> {
        let sm = Self { arity, coords };
        sm.validate()?;
        Ok(sm)
    }

    pub fn identity(arity: u8) -> Result<Self, WorldError> {
        let coords = (1..=arity).collect();
        Self::create(arity, coords)
    }

    /// `validate`: Enforce `(n >= 1 && coords.len() == n && every a_F(j) <= n)`.
    pub fn validate(&self) -> Result<(), WorldError> {
        if !(1..=6).contains(&self.arity) {
            return Err(WorldError::InvalidProgram(format!("SourceMap arity {} outside 1..=6", self.arity)));
        }
        if self.coords.len() != self.arity as usize {
            return Err(WorldError::InvalidProgram(format!(
                "SourceMap coords length {} != arity {}",
                self.coords.len(),
                self.arity
            )));
        }
        for &c in &self.coords {
            if c > self.arity {
                return Err(WorldError::InvalidProgram(format!(
                    "SourceMap coordinate {c} > arity {}",
                    self.arity
                )));
            }
        }
        Ok(())
    }

    /// Lookup `a_F(one_based_idx)` enforcing `a_F(0) = 0`.
    pub fn eval_index(&self, one_based_idx: u8) -> u8 {
        if one_based_idx == 0 {
            0
        } else {
            self.coords[(one_based_idx - 1) as usize]
        }
    }

    /// Extract exact SourceMap of an unconditional `VerbProgram`.
    pub fn from_verb_program(prog: &VerbProgram) -> Result<Self, WorldError> {
        prog.validate()?;
        let n = prog.arity as usize;
        let args: Vec<u8> = (0..prog.arity).collect();
        let prims: Vec<_> = prog
            .ops
            .iter()
            .map(|f| f.instantiate(&args))
            .collect::<Result<Vec<_>, _>>()?;
        // Sentinel input states [1, 2, ..., n] uniquely tag every input origin slot!
        let mut st: Vec<StateVal> = (1..=n).map(|i| StateVal::from_u8(i as u8).unwrap()).collect();
        apply_prim_ops_atomic(&mut st, &prims)?;
        let coords = st.into_iter().map(|v| v.as_u8()).collect();
        Self::create(prog.arity, coords)
    }

    /// `execute`: Apply `F(x)_j = x_{a_F(j)}` cleanly to an `n`-element world slice (`x_0 = Empty`).
    pub fn execute(&self, input: &[StateVal]) -> Result<Vec<StateVal>, WorldError> {
        self.validate()?;
        if input.len() != self.arity as usize {
            return Err(WorldError::InvalidOperand);
        }
        let mut out = Vec::with_capacity(input.len());
        for &src in &self.coords {
            if src == 0 {
                out.push(StateVal::Empty);
            } else {
                out.push(input[(src - 1) as usize]);
            }
        }
        Ok(out)
    }

    /// `compose`: Compute `G o F` (`F` applied first, then `G`): `a_{G o F}(j) = a_F(a_G(j))` (`a_F(0) = 0`).
    pub fn compose(&self, g_after: &SourceMap) -> Result<Self, WorldError> {
        self.validate()?;
        g_after.validate()?;
        if self.arity != g_after.arity {
            return Err(WorldError::ArityMismatch);
        }
        let mut composed = Vec::with_capacity(self.arity as usize);
        for j in 0..(self.arity as usize) {
            let g_j = g_after.coords[j];
            composed.push(self.eval_index(g_j));
        }
        Self::create(self.arity, composed)
    }

    /// `compare_denotation`: Exact semantic equivalence on the unconditional domain (`self.coords == other.coords`).
    pub fn compare_denotation(&self, other: &SourceMap) -> bool {
        self.arity == other.arity && self.coords == other.coords
    }

    /// `infer`: Exact coordinate constraint elimination strictly on known noiseless `(initial_obs, final_obs)`.
    /// When `ObsVal::Unknown` occurs in input, accounts cleanly for unknown origin possibilities instead of
    /// eliminating falsely; when output slot `j` is `Unknown`, does not eliminate `C_j`.
    pub fn infer_coordinate_sets(arity: u8, examples: &[(Vec<ObsVal>, Vec<ObsVal>)]) -> Result<CoordinateVersionSpace, WorldError> {
        let mut c_sets: Vec<BTreeSet<u8>> = (0..arity).map(|_| (0..=arity).collect()).collect();
        for (init_obs, fin_obs) in examples {
            if init_obs.len() != arity as usize || fin_obs.len() != arity as usize {
                return Err(WorldError::InvalidOperand);
            }
            for j in 0..(arity as usize) {
                let yj = fin_obs[j];
                if yj == ObsVal::Unknown {
                    continue; // unobserved output imposes no elimination on slot j
                }
                let mut compat = BTreeSet::new();
                if yj == ObsVal::Empty {
                    compat.insert(0u8); // virtual empty slot 0 always equals Empty
                }
                for k in 0..(arity as usize) {
                    let xk = init_obs[k];
                    if xk == ObsVal::Unknown || xk == yj {
                        // k could hold yj if Unknown (preserve uncertainty) or holds yj directly
                        compat.insert((k + 1) as u8);
                    }
                }
                c_sets[j] = c_sets[j].intersection(&compat).copied().collect();
            }
        }
        Ok(CoordinateVersionSpace {
            arity,
            candidates_per_slot: c_sets.into_iter().map(|s| s.into_iter().collect()).collect(),
            observations_used: examples.len(),
        })
    }

    /// Exhaustively enumerate joint source maps compatible with coordinate sets (when <= 4 slots & tractable)
    /// OR return canonical joint factorization product count.
    pub fn enumerate_from_version_space(vs: &CoordinateVersionSpace) -> Vec<SourceMap> {
        let n = vs.arity as usize;
        let mut cur: Vec<Vec<u8>> = vec![Vec::with_capacity(n)];
        for j in 0..n {
            let mut nxt = Vec::new();
            for prefix in &cur {
                for &c in &vs.candidates_per_slot[j] {
                    let mut clone = prefix.clone();
                    clone.push(c);
                    nxt.push(clone);
                }
            }
            cur = nxt;
        }
        cur.into_iter().map(|coords| SourceMap { arity: vs.arity, coords }).collect()
    }

    pub fn serialize(&self) -> Result<String, WorldError> {
        self.validate()?;
        serde_json::to_string(self).map_err(|e| WorldError::InvalidProgram(e.to_string()))
    }

    pub fn restore(json_str: &str) -> Result<Self, WorldError> {
        let sm: SourceMap = serde_json::from_str(json_str)
            .map_err(|e| WorldError::InvalidProgram(e.to_string()))?;
        sm.validate()?;
        Ok(sm)
    }

    pub fn inspect(&self) -> Result<SourceMapInspection, WorldError> {
        self.validate()?;
        let ident = (1..=self.arity).collect::<Vec<_>>() == self.coords;
        let non_zero: Vec<u8> = self.coords.iter().copied().filter(|&c| c != 0).collect();
        let uniq: BTreeSet<u8> = non_zero.iter().copied().collect();
        let is_bij = non_zero.len() == self.arity as usize && uniq.len() == self.arity as usize;
        let zeroed: Vec<u8> = self.coords.iter().enumerate().filter(|(_, &c)| c == 0).map(|(i, _)| i as u8).collect();
        let mut counts: BTreeMap<u8, usize> = BTreeMap::new();
        for &c in &self.coords {
            if c > 0 {
                *counts.entry(c).or_insert(0) += 1;
            }
        }
        let dup: Vec<u8> = counts.into_iter().filter(|(_, cnt)| *cnt > 1).map(|(k, _)| k).collect();
        Ok(SourceMapInspection {
            arity: self.arity,
            coords: self.coords.clone(),
            is_identity: ident,
            is_bijection: is_bij,
            zeroed_slots: zeroed,
            duplicated_sources: dup,
            exact_program_domain_scoped: "unconditional_COPY_MOVE_SWAP_CLEAR_without_conditional_guards",
        })
    }

    pub fn execute_bytes(&self, input_bytes: &[u8]) -> Result<Vec<u8>, WorldError> {
        let st = bytes_to_states(input_bytes)?;
        let out = self.execute(&st)?;
        Ok(states_to_bytes(&out))
    }
}
