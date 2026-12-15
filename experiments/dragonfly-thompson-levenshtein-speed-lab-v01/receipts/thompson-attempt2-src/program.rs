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

const DENSE_DISPATCH_MAX_TOKEN: usize = 65_536;

/// One packed 12-byte NFA instruction (single bounds check on fetch).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(C)]
pub(crate) struct Inst {
    pub(crate) op: u32,
    pub(crate) x: u32,
    pub(crate) y: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct RuleEntry {
    pub(crate) id: RuleId,
    pub(crate) entry: u32,
    pub(crate) slots: u8,
}

/// Pre-analyzed dispatch entry for a literal-anchored rule.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum DispatchAction {
    /// Entry is `OP_MATCH(token) -> next_pc`: consume immediately and close into `nxt`.
    Direct { next_pc: u32 },
    /// Entry is `OP_CAP_OPEN(slot) -> OP_MATCH(token) -> OP_CAP_CLOSE(slot) -> next_pc`:
    /// set capture `[pos, pos+1)` and close `next_pc` directly into `nxt`.
    WrappedCap { slot: u8, next_pc: u32 },
    /// General rule entry (alternation, assertions, multiple opens, etc.).
    General { rule_index: u32 },
}

/// O(1) dense or binary-searched sparse token dispatch table.
#[derive(Debug)]
pub(crate) enum DispatchTable {
    Empty,
    Dense {
        /// Indexed by `token_id`: `(offset, len)` into `actions`.
        index: Box<[(u32, u32)]>,
        actions: Box<[DispatchAction]>,
    },
    Sparse {
        /// Sorted `(token_id, offset, len)` into `actions`.
        keys: Box<[(u32, u32, u32)]>,
        actions: Box<[DispatchAction]>,
    },
}

impl DispatchTable {
    #[inline(always)]
    pub(crate) fn lookup(&self, token: u32) -> &[DispatchAction] {
        match self {
            DispatchTable::Empty => &[],
            DispatchTable::Dense { index, actions } => {
                let Some(&(off, len)) = index.get(token as usize) else {
                    return &[];
                };
                if len == 0 {
                    return &[];
                }
                &actions[off as usize..(off + len) as usize]
            }
            DispatchTable::Sparse { keys, actions } => {
                match keys.binary_search_by_key(&token, |&(id, _, _)| id) {
                    Ok(i) => {
                        let (_, off, len) = keys[i];
                        &actions[off as usize..(off + len) as usize]
                    }
                    Err(_) => &[],
                }
            }
        }
    }
}

/// Precompiled static epsilon-closure descriptor for one instruction `pc`.
///
/// When `len > 0`, the epsilon closure from `pc` contains no `OP_ASSERT`, `OP_CAP_OPEN`, or
/// `OP_CAP_CLOSE` instructions; its exact leaf consumer/accept targets are
/// `closure_targets[offset..offset + len]` and the equivalent work cost is `work`.
/// When `len == 0`, the executor falls back to dynamic `close()`.
#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct StaticClosure {
    pub(crate) offset: u32,
    pub(crate) len: u16,
    pub(crate) work: u16,
}

/// An immutable compiled structural program. Share it freely across threads.
#[derive(Debug)]
pub struct Program {
    pub(crate) code: Box<[Inst]>,
    pub(crate) rules: Box<[RuleEntry]>,
    pub(crate) max_slots: u8,
    /// Rules whose first consuming instruction may be a class or wildcard: seeded at every position.
    pub(crate) generic: Box<[u32]>,
    /// `(token identifier, rule index)` for fault-injection fallback & verification.
    pub(crate) dispatch_raw: Box<[(u32, u32)]>,
    /// Fast O(1) token dispatch table with pre-analyzed first-step actions.
    pub(crate) dispatch_fast: DispatchTable,
    /// Precompiled static epsilon-closure descriptors, indexed by `pc`.
    pub(crate) closures: Box<[StaticClosure]>,
    /// Flat array of leaf `pc` targets referenced by `closures`.
    pub(crate) closure_targets: Box<[u32]>,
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
            code: Vec::with_capacity(rules.len().saturating_mul(16).min(limits.max_instructions)),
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
        let instructions = emitter.code.len();
        let mut seen = vec![0u32; instructions];
        let mut generic = Vec::new();
        let mut dispatch_raw = Vec::with_capacity(rules.len());
        let mut stack = Vec::with_capacity(32);
        let mut literals = Vec::with_capacity(16);
        for (index, entry) in entries.iter().enumerate() {
            literals.clear();
            let stamp = index as u32 + 1;
            if first_tokens(
                &emitter.code,
                entry.entry,
                &mut seen,
                stamp,
                &mut stack,
                &mut literals,
            ) {
                generic.push(index as u32);
            } else {
                literals.sort_unstable();
                literals.dedup();
                dispatch_raw.extend(literals.iter().map(|&id| (id, index as u32)));
            }
        }
        dispatch_raw.sort_unstable();

        let dispatch_fast = build_dispatch_table(&emitter.code, &entries, &dispatch_raw);
        let (closures, closure_targets) = build_static_closures(&emitter.code);

        let max_slots = entries.iter().map(|entry| entry.slots).max().unwrap_or(0);
        let program = Program {
            code: emitter.code.into_boxed_slice(),
            rules: entries.into_boxed_slice(),
            max_slots,
            generic: generic.into_boxed_slice(),
            dispatch_raw: dispatch_raw.into_boxed_slice(),
            dispatch_fast,
            closures,
            closure_targets,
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
        self.code.len()
    }

    /// Bytes of packed instruction storage.
    pub fn packed_bytes(&self) -> usize {
        self.code.len() * core::mem::size_of::<Inst>()
    }

    /// Capture words per configuration: three per slot, for the widest rule.
    pub(crate) fn stride(&self) -> usize {
        3 * usize::from(self.max_slots)
    }

    /// Checks every instruction reference and operand. Compilation always runs this.
    fn verify(&self) -> Result<(), CompileError> {
        let count = self.instruction_count();
        for inst in &self.code {
            let ok = match inst.op {
                OP_MATCH => (inst.y as usize) < count,
                OP_CLASS => inst.x < u32::from(CLASS_IDS) && (inst.y as usize) < count,
                OP_ANY => (inst.y as usize) < count,
                OP_SPLIT => (inst.x as usize) < count && (inst.y as usize) < count,
                OP_CAP_OPEN | OP_CAP_CLOSE => {
                    inst.x < u32::from(CAPTURE_SLOTS) && (inst.y as usize) < count
                }
                OP_ASSERT => inst.x <= ASSERT_REGION_END && (inst.y as usize) < count,
                OP_ACCEPT => (inst.x as usize) < self.rules.len(),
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
                .dispatch_raw
                .iter()
                .any(|&(_, rule)| rule as usize >= rule_count)
        {
            return Err(CompileError::Internal("dispatch rule"));
        }
        Ok(())
    }
}

/// Precomputes static epsilon closures for every instruction reachable purely through `OP_SPLIT`.
///
/// Only instructions that are `OP_SPLIT` or leaf consumers/accepts (and whose transitive split
/// graph hits no `OP_ASSERT`, `OP_CAP_OPEN`, or `OP_CAP_CLOSE`) receive a non-zero static entry.
fn build_static_closures(code: &[Inst]) -> (Box<[StaticClosure]>, Box<[u32]>) {
    let n = code.len();
    let mut closures = vec![StaticClosure::default(); n];
    let mut targets = Vec::with_capacity(n);
    let mut stack = Vec::with_capacity(32);
    let mut leaves = Vec::with_capacity(16);

    for (pc, slot) in closures.iter_mut().enumerate() {
        let inst0 = code[pc];
        match inst0.op {
            OP_MATCH | OP_CLASS | OP_ANY | OP_ACCEPT => {
                let offset = targets.len() as u32;
                targets.push(pc as u32);
                *slot = StaticClosure {
                    offset,
                    len: 1,
                    work: 1,
                };
            }
            OP_SPLIT => {
                stack.clear();
                leaves.clear();
                stack.push(pc as u32);
                let mut pure = true;
                let mut work: u32 = 0;
                while let Some(cur) = stack.pop() {
                    work += 1;
                    if work > 256 {
                        pure = false;
                        break;
                    }
                    let inst = code[cur as usize];
                    match inst.op {
                        OP_SPLIT => {
                            stack.push(inst.y);
                            stack.push(inst.x);
                        }
                        OP_MATCH | OP_CLASS | OP_ANY | OP_ACCEPT => {
                            if !leaves.contains(&cur) {
                                leaves.push(cur);
                            }
                        }
                        _ => {
                            pure = false;
                            break;
                        }
                    }
                }
                if pure && !leaves.is_empty() && leaves.len() <= u16::MAX as usize {
                    let offset = targets.len() as u32;
                    targets.extend_from_slice(&leaves);
                    *slot = StaticClosure {
                        offset,
                        len: leaves.len() as u16,
                        work: work.min(u32::from(u16::MAX)) as u16,
                    };
                }
            }
            _ => {}
        }
    }

    (closures.into_boxed_slice(), targets.into_boxed_slice())
}

fn classify_dispatch_action(
    code: &[Inst],
    entry: u32,
    token: u32,
    rule_index: u32,
) -> DispatchAction {
    let i0 = code[entry as usize];
    if i0.op == OP_MATCH && i0.x == token {
        return DispatchAction::Direct { next_pc: i0.y };
    }
    if i0.op == OP_CAP_OPEN {
        let slot = i0.x;
        let i1 = code[i0.y as usize];
        if i1.op == OP_MATCH && i1.x == token {
            let i2 = code[i1.y as usize];
            if i2.op == OP_CAP_CLOSE && i2.x == slot {
                return DispatchAction::WrappedCap {
                    slot: slot as u8,
                    next_pc: i2.y,
                };
            }
        }
    }
    DispatchAction::General { rule_index }
}

fn build_dispatch_table(
    code: &[Inst],
    entries: &[RuleEntry],
    dispatch_raw: &[(u32, u32)],
) -> DispatchTable {
    if dispatch_raw.is_empty() {
        return DispatchTable::Empty;
    }
    let max_tok = dispatch_raw.last().map(|&(t, _)| t as usize).unwrap_or(0);
    let mut actions = Vec::with_capacity(dispatch_raw.len());
    for &(token, rule_index) in dispatch_raw {
        actions.push(classify_dispatch_action(
            code,
            entries[rule_index as usize].entry,
            token,
            rule_index,
        ));
    }

    if max_tok <= DENSE_DISPATCH_MAX_TOKEN {
        let mut index = vec![(0u32, 0u32); max_tok + 1];
        let mut i = 0usize;
        while i < dispatch_raw.len() {
            let tok = dispatch_raw[i].0;
            let start = i;
            while i < dispatch_raw.len() && dispatch_raw[i].0 == tok {
                i += 1;
            }
            index[tok as usize] = (start as u32, (i - start) as u32);
        }
        DispatchTable::Dense {
            index: index.into_boxed_slice(),
            actions: actions.into_boxed_slice(),
        }
    } else {
        let mut keys = Vec::new();
        let mut i = 0usize;
        while i < dispatch_raw.len() {
            let tok = dispatch_raw[i].0;
            let start = i;
            while i < dispatch_raw.len() && dispatch_raw[i].0 == tok {
                i += 1;
            }
            keys.push((tok, start as u32, (i - start) as u32));
        }
        DispatchTable::Sparse {
            keys: keys.into_boxed_slice(),
            actions: actions.into_boxed_slice(),
        }
    }
}

/// Collects the literal identifiers that can be consumed first from `entry`, following
/// epsilon edges conservatively. Returns `true` if any class, wildcard or accept is
/// reachable first, in which case the rule must be seeded at every position.
fn first_tokens(
    code: &[Inst],
    entry: u32,
    seen: &mut [u32],
    stamp: u32,
    stack: &mut Vec<u32>,
    literals: &mut Vec<u32>,
) -> bool {
    stack.clear();
    stack.push(entry);
    let mut generic = false;
    while let Some(pc) = stack.pop() {
        let at = pc as usize;
        if seen[at] == stamp {
            continue;
        }
        seen[at] = stamp;
        let inst = code[at];
        match inst.op {
            OP_MATCH => literals.push(inst.x),
            OP_SPLIT => {
                stack.push(inst.x);
                stack.push(inst.y);
            }
            OP_CAP_OPEN | OP_CAP_CLOSE | OP_ASSERT => stack.push(inst.y),
            _ => generic = true,
        }
    }
    generic
}

struct Emitter {
    code: Vec<Inst>,
    limit: usize,
}

impl Emitter {
    fn push(&mut self, op: u32, x: u32, y: u32) -> Result<u32, CompileError> {
        let pc = self.code.len();
        if pc >= self.limit {
            return Err(CompileError::ProgramTooLarge { limit: self.limit });
        }
        self.code.push(Inst { op, x, y });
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
