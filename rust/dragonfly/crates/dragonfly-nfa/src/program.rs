//! Packed contiguous instruction program: compiler and structural verification.
//!
//! Each instruction occupies three `u32` words: opcode, operand, successor.
//! Successors are instruction indices. Repetition and gaps are expanded, so
//! the program is acyclic and epsilon closure always terminates.

use crate::error::CompileError;
use crate::limits::{CompileLimits, CAPTURE_SLOTS, CLASS_IDS};
use crate::pattern::{analyze, Boundary, Pattern, Rule, RuleId};

pub(crate) const OP_MATCH: u32 = 0;
pub(crate) const OP_CLASS: u32 = 1;
pub(crate) const OP_ANY: u32 = 2;
pub(crate) const OP_SPLIT: u32 = 3;
pub(crate) const OP_CAP_OPEN: u32 = 4;
pub(crate) const OP_CAP_CLOSE: u32 = 5;
pub(crate) const OP_ASSERT: u32 = 6;
pub(crate) const OP_ACCEPT: u32 = 7;

pub(crate) const ASSERT_REGION_START: u32 = 0;
pub(crate) const ASSERT_REGION_END: u32 = 1;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct RuleEntry {
    pub(crate) id: RuleId,
    pub(crate) entry: u32,
    pub(crate) slots: u8,
}

/// An immutable compiled structural program. Share it freely across threads.
#[derive(Debug)]
pub struct Program {
    pub(crate) code: Box<[u32]>,
    pub(crate) rules: Box<[RuleEntry]>,
    pub(crate) max_slots: u8,
    /// Rules whose first consuming instruction may be a class or wildcard: seeded at every position.
    pub(crate) generic: Box<[u32]>,
    /// `(token identifier, rule index)` for rules whose first consumers are literals, sorted.
    pub(crate) dispatch: Box<[(u32, u32)]>,
}

impl Program {
    /// Compiles `rules` into a packed program, refusing any rule outside the limits.
    pub fn compile(rules: &[Rule], limits: &CompileLimits) -> Result<Program, CompileError> {
        if rules.len() > limits.max_rules {
            return Err(CompileError::TooManyRules {
                count: rules.len(),
                limit: limits.max_rules,
            });
        }
        let mut ids: Vec<RuleId> = rules.iter().map(|rule| rule.id).collect();
        ids.sort_unstable();
        if let Some(pair) = ids.windows(2).find(|pair| pair[0] == pair[1]) {
            return Err(CompileError::DuplicateRule(pair[0]));
        }

        // Validate every rule before emitting anything.
        let mut slots = Vec::with_capacity(rules.len());
        for rule in rules {
            slots.push(analyze(rule, limits)?);
        }

        let mut emitter = Emitter {
            code: Vec::new(),
            limit: limits.max_instructions,
        };
        let mut entries = Vec::with_capacity(rules.len());
        for (index, rule) in rules.iter().enumerate() {
            let accept = emitter.push(OP_ACCEPT, index as u32, 0)?;
            let entry = emitter.emit(&rule.pattern, accept)?;
            entries.push(RuleEntry {
                id: rule.id,
                entry,
                slots: slots[index],
            });
        }

        // Conservative first-token analysis: which rules can only begin with a literal.
        let instructions = emitter.code.len() / 3;
        let mut seen = vec![0u32; instructions];
        let mut generic = Vec::new();
        let mut dispatch = Vec::new();
        for (index, entry) in entries.iter().enumerate() {
            let mut literals = Vec::new();
            let stamp = index as u32 + 1;
            if first_tokens(&emitter.code, entry.entry, &mut seen, stamp, &mut literals) {
                generic.push(index as u32);
            } else {
                literals.sort_unstable();
                literals.dedup();
                dispatch.extend(literals.into_iter().map(|id| (id, index as u32)));
            }
        }
        dispatch.sort_unstable();

        let max_slots = entries.iter().map(|entry| entry.slots).max().unwrap_or(0);
        let program = Program {
            code: emitter.code.into_boxed_slice(),
            rules: entries.into_boxed_slice(),
            max_slots,
            generic: generic.into_boxed_slice(),
            dispatch: dispatch.into_boxed_slice(),
        };
        program.verify()?;
        Ok(program)
    }

    /// Number of compiled rules.
    pub fn rule_count(&self) -> usize {
        self.rules.len()
    }

    /// Number of packed instructions.
    pub fn instruction_count(&self) -> usize {
        self.code.len() / 3
    }

    /// Bytes of packed instruction storage.
    pub fn packed_bytes(&self) -> usize {
        self.code.len() * core::mem::size_of::<u32>()
    }

    /// Capture words per configuration: three per slot, for the widest rule.
    pub(crate) fn stride(&self) -> usize {
        3 * usize::from(self.max_slots)
    }

    /// Checks every instruction reference and operand. Compilation always runs this.
    fn verify(&self) -> Result<(), CompileError> {
        let count = self.instruction_count();
        if !self.code.len().is_multiple_of(3) {
            return Err(CompileError::Internal("packed length"));
        }
        for pc in 0..count {
            let op = self.code[3 * pc];
            let x = self.code[3 * pc + 1];
            let y = self.code[3 * pc + 2];
            let ok = match op {
                OP_MATCH => (y as usize) < count,
                OP_CLASS => x < u32::from(CLASS_IDS) && (y as usize) < count,
                OP_ANY => (y as usize) < count,
                OP_SPLIT => (x as usize) < count && (y as usize) < count,
                OP_CAP_OPEN | OP_CAP_CLOSE => x < u32::from(CAPTURE_SLOTS) && (y as usize) < count,
                OP_ASSERT => x <= ASSERT_REGION_END && (y as usize) < count,
                OP_ACCEPT => (x as usize) < self.rules.len(),
                _ => false,
            };
            if !ok {
                return Err(CompileError::Internal("instruction reference"));
            }
        }
        if self.rules.iter().any(|rule| rule.entry as usize >= count) {
            return Err(CompileError::Internal("rule entry"));
        }
        let rule_count = self.rules.len();
        if self.generic.iter().any(|&rule| rule as usize >= rule_count)
            || self
                .dispatch
                .iter()
                .any(|&(_, rule)| rule as usize >= rule_count)
        {
            return Err(CompileError::Internal("dispatch rule"));
        }
        Ok(())
    }
}

/// Collects the literal identifiers that can be consumed first from `entry`, following
/// epsilon edges conservatively. Returns `true` if any class, wildcard or accept is
/// reachable first, in which case the rule must be seeded at every position.
fn first_tokens(
    code: &[u32],
    entry: u32,
    seen: &mut [u32],
    stamp: u32,
    literals: &mut Vec<u32>,
) -> bool {
    let mut stack = vec![entry];
    let mut generic = false;
    while let Some(pc) = stack.pop() {
        let at = pc as usize;
        if seen[at] == stamp {
            continue;
        }
        seen[at] = stamp;
        let (op, x, y) = (code[3 * at], code[3 * at + 1], code[3 * at + 2]);
        match op {
            OP_MATCH => literals.push(x),
            OP_SPLIT => {
                stack.push(x);
                stack.push(y);
            }
            OP_CAP_OPEN | OP_CAP_CLOSE | OP_ASSERT => stack.push(y),
            _ => generic = true,
        }
    }
    generic
}

struct Emitter {
    code: Vec<u32>,
    limit: usize,
}

impl Emitter {
    fn push(&mut self, op: u32, x: u32, y: u32) -> Result<u32, CompileError> {
        let pc = self.code.len() / 3;
        if pc >= self.limit {
            return Err(CompileError::ProgramTooLarge { limit: self.limit });
        }
        self.code.extend_from_slice(&[op, x, y]);
        Ok(pc as u32)
    }

    /// Emits `pattern` so that it continues at `next`; returns its entry instruction.
    /// Emission runs right to left, so every successor already exists.
    fn emit(&mut self, pattern: &Pattern, next: u32) -> Result<u32, CompileError> {
        match pattern {
            Pattern::Literal(token) => self.push(OP_MATCH, *token, next),
            Pattern::Class(class) => self.push(OP_CLASS, u32::from(class.0), next),
            Pattern::Any => self.push(OP_ANY, 0, next),
            Pattern::Seq(items) => {
                let mut entry = next;
                for item in items.iter().rev() {
                    entry = self.emit(item, entry)?;
                }
                Ok(entry)
            }
            Pattern::Alt(branches) => {
                let mut entries = Vec::with_capacity(branches.len());
                for branch in branches {
                    entries.push(self.emit(branch, next)?);
                }
                let (last, rest) = entries
                    .split_last()
                    .ok_or(CompileError::Internal("empty alternation"))?;
                let mut entry = *last;
                for &first in rest.iter().rev() {
                    entry = self.push(OP_SPLIT, first, entry)?;
                }
                Ok(entry)
            }
            Pattern::Optional(body) => {
                let body_entry = self.emit(body, next)?;
                self.push(OP_SPLIT, body_entry, next)
            }
            Pattern::Repeat { body, min, max } => {
                // Optional tail: F(k) = Split(body -> F(k-1), next), F(0) = next.
                let mut entry = next;
                for _ in *min..*max {
                    let body_entry = self.emit(body, entry)?;
                    entry = self.push(OP_SPLIT, body_entry, next)?;
                }
                for _ in 0..*min {
                    entry = self.emit(body, entry)?;
                }
                Ok(entry)
            }
            Pattern::Gap { min, max } => {
                let mut entry = next;
                for _ in *min..*max {
                    let any_entry = self.push(OP_ANY, 0, entry)?;
                    entry = self.push(OP_SPLIT, any_entry, next)?;
                }
                for _ in 0..*min {
                    entry = self.push(OP_ANY, 0, entry)?;
                }
                Ok(entry)
            }
            Pattern::Capture { id, body } => {
                let close = self.push(OP_CAP_CLOSE, u32::from(id.0), next)?;
                let body_entry = self.emit(body, close)?;
                self.push(OP_CAP_OPEN, u32::from(id.0), body_entry)
            }
            Pattern::Boundary(boundary) => {
                let kind = match boundary {
                    Boundary::RegionStart => ASSERT_REGION_START,
                    Boundary::RegionEnd => ASSERT_REGION_END,
                };
                self.push(OP_ASSERT, kind, next)
            }
        }
    }
}
