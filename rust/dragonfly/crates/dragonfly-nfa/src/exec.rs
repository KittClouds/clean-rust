//! Active-configuration simulation over prepared tokens, with tagged captures.
//!
//! At each position a list holds configurations `(pc, start, capture registers)`.
//! Two configurations are merged only when all three agree, because only then
//! do they have the same future and the same evidence. Accept configurations
//! are recorded when their position's list is processed.

use crate::error::ScanError;
use crate::input::{validate, PreparedInput, Region, Token};
use crate::limits::ScanLimits;
use crate::matches::{CaptureSpan, Limit, Matches, Record, Status};
use crate::pattern::RuleId;
use crate::program::{
    Program, RuleEntry, ASSERT_REGION_START, OP_ACCEPT, OP_ANY, OP_ASSERT, OP_CAP_CLOSE,
    OP_CAP_OPEN, OP_CLASS, OP_MATCH, OP_SPLIT,
};

/// Unset capture word.
const UNSET: u32 = u32::MAX;

/// Test-only fault injection. Production scans always run with [`Fault::None`].
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[cfg_attr(not(test), allow(dead_code))]
pub(crate) enum Fault {
    #[default]
    None,
    DropCaptureClose,
    CaptureEndOffByOne,
    SeedEvenOnly,
    MergeIgnoresCaptures,
    IgnoreBoundaryEnd,
    WrongRuleId,
}

/// Caller-owned reusable scratch. Create once per worker and reuse across scans.
#[derive(Default)]
pub struct Scratch {
    cur: Lane,
    nxt: Lane,
    closure: Closure,
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) fault: Fault,
}

impl Scratch {
    /// Creates empty scratch. Capacity grows on first use and is then reused.
    pub fn new() -> Self {
        Self::default()
    }
}

#[derive(Clone, Copy)]
struct Thread {
    pc: u32,
    start: u32,
    next: u32,
}

/// One position's configuration list. `head` and `stamp` index merge chains by pc.
#[derive(Default)]
struct Lane {
    threads: Vec<Thread>,
    caps: Vec<u32>,
    head: Vec<u32>,
    stamp: Vec<u32>,
    gen: u32,
}

impl Lane {
    fn reset(&mut self, pcs: usize) {
        if self.head.len() < pcs {
            self.head.resize(pcs, 0);
            self.stamp.resize(pcs, 0);
        }
        self.gen = self.gen.wrapping_add(1);
        if self.gen == 0 {
            self.stamp.fill(0);
            self.gen = 1;
        }
        self.threads.clear();
        self.caps.clear();
    }
}

/// Working buffers for one epsilon closure.
#[derive(Default)]
struct Closure {
    work: Vec<u32>,
    frames: Vec<u32>,
    stack: Vec<(u32, u32)>,
}

struct Ctx<'a> {
    tokens: &'a [Token],
    code: &'a [u32],
    rules: &'a [RuleEntry],
    generic: &'a [u32],
    dispatch: &'a [(u32, u32)],
    stride: usize,
    region: Region,
    max_active: usize,
    max_work: u64,
    max_matches: usize,
    work: u64,
    #[cfg_attr(not(test), allow(dead_code))]
    fault: Fault,
}

#[inline(always)]
fn injected(ctx: &Ctx<'_>, fault: Fault) -> bool {
    #[cfg(test)]
    {
        ctx.fault == fault
    }
    #[cfg(not(test))]
    {
        let _ = (ctx, fault);
        false
    }
}

impl Program {
    /// Scans prepared input and writes candidate matches into `out`.
    ///
    /// Input errors refuse the scan. Limit exhaustion returns `Ok` with
    /// [`Status::Incomplete`] and the matches found so far.
    pub fn scan(
        &self,
        input: &PreparedInput<'_>,
        scratch: &mut Scratch,
        limits: &ScanLimits,
        out: &mut Matches,
    ) -> Result<(), ScanError> {
        validate(input, limits)?;
        out.clear();
        out.normalization = input.normalization;
        out.generation = input.generation;

        let stride = self.stride();
        scratch.closure.work.clear();
        scratch.closure.work.resize(stride, UNSET);

        let mut ctx = Ctx {
            tokens: input.tokens,
            code: &self.code[..],
            rules: &self.rules[..],
            generic: &self.generic[..],
            dispatch: &self.dispatch[..],
            stride,
            region: Region { first: 0, end: 0 },
            max_active: limits.max_active,
            max_work: limits.max_work,
            max_matches: limits.max_matches,
            work: 0,
            fault: scratch.fault,
        };

        let pcs = self.instruction_count();
        let mut status = Status::Complete;
        for (index, region) in input.regions.iter().enumerate() {
            ctx.region = *region;
            if let Err(limit) = run_region(&mut ctx, index as u32, scratch, out, pcs) {
                status = Status::Incomplete(limit);
                break;
            }
        }
        out.finish(status);
        Ok(())
    }
}

/// Starts one attempt of `rule` at `position`.
#[inline]
fn seed(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane,
    closure: &mut Closure,
    rule: RuleEntry,
    position: u32,
) -> Result<(), Limit> {
    closure.work.fill(UNSET);
    close(ctx, lane, closure, rule.entry, position, position)
}

#[inline]
fn seeding_allowed(ctx: &Ctx<'_>, position: u32) -> bool {
    !(injected(ctx, Fault::SeedEvenOnly) && position % 2 == 1)
}

fn run_region(
    ctx: &mut Ctx<'_>,
    index: u32,
    scratch: &mut Scratch,
    out: &mut Matches,
    pcs: usize,
) -> Result<(), Limit> {
    let Scratch {
        cur, nxt, closure, ..
    } = scratch;
    cur.reset(pcs);
    nxt.reset(pcs);
    let region = ctx.region;
    let stride = ctx.stride;
    let rules = ctx.rules;
    let mut position = region.first;

    loop {
        // Seed one fresh attempt per rule at this position.
        // Conservative token dispatch: a rule whose first consumer is a literal can only
        // produce a live configuration here if that literal equals the current token.
        if position < region.end && seeding_allowed(ctx, position) {
            let token = ctx.tokens[position as usize].id;
            let generic = ctx.generic;
            for &rule_index in generic {
                seed(ctx, cur, closure, rules[rule_index as usize], position)?;
            }
            let dispatch = ctx.dispatch;
            let low = dispatch.partition_point(|&(id, _)| id < token);
            let high = dispatch.partition_point(|&(id, _)| id <= token);
            for &(_, rule_index) in &dispatch[low..high] {
                seed(ctx, cur, closure, rules[rule_index as usize], position)?;
            }
        }

        // Process the configurations present at this position.
        let count = cur.threads.len();
        for i in 0..count {
            let thread = cur.threads[i];
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let base = thread.pc as usize * 3;
            let (op, x, y) = (ctx.code[base], ctx.code[base + 1], ctx.code[base + 2]);
            let caps = i * stride..(i + 1) * stride;
            match op {
                OP_ACCEPT => {
                    emit(
                        ctx,
                        out,
                        index,
                        x as usize,
                        thread.start,
                        position,
                        &cur.caps[caps],
                    )?;
                }
                OP_MATCH | OP_CLASS | OP_ANY
                    if position < region.end && consumes(ctx, op, x, position) =>
                {
                    closure.work.copy_from_slice(&cur.caps[caps]);
                    close(ctx, nxt, closure, y, thread.start, position + 1)?;
                }
                _ => {}
            }
        }

        if position >= region.end {
            return Ok(());
        }
        std::mem::swap(&mut *cur, &mut *nxt);
        nxt.reset(pcs);
        position += 1;
    }
}

#[inline]
fn consumes(ctx: &Ctx<'_>, op: u32, x: u32, position: u32) -> bool {
    let token = ctx.tokens[position as usize];
    match op {
        OP_MATCH => token.id == x,
        OP_CLASS => (token.classes >> x) & 1 == 1,
        _ => true,
    }
}

/// Epsilon closure from `pc0` at `pos`, starting from the capture words in `cl.work`.
/// Splits save a frame of the working captures; capture and assertion instructions
/// update or test them. The closure stops at consuming and accepting instructions,
/// which are inserted into `lane` with merge checks.
fn close(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane,
    cl: &mut Closure,
    pc0: u32,
    start: u32,
    pos: u32,
) -> Result<(), Limit> {
    let stride = ctx.stride;
    cl.frames.clear();
    cl.stack.clear();
    let mut pc = pc0;
    loop {
        loop {
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let base = pc as usize * 3;
            let (op, x, y) = (ctx.code[base], ctx.code[base + 1], ctx.code[base + 2]);
            match op {
                OP_SPLIT => {
                    let offset = cl.frames.len();
                    cl.frames.extend_from_slice(&cl.work);
                    cl.stack.push((y, offset as u32));
                    pc = x;
                }
                OP_CAP_OPEN => {
                    cl.work[x as usize * 3] = pos;
                    pc = y;
                }
                OP_CAP_CLOSE => {
                    let word = x as usize * 3;
                    if !injected(ctx, Fault::DropCaptureClose) {
                        let open = cl.work[word];
                        cl.work[word + 1] = open;
                        cl.work[word + 2] = if injected(ctx, Fault::CaptureEndOffByOne) {
                            pos.saturating_sub(1)
                        } else {
                            pos
                        };
                    }
                    pc = y;
                }
                OP_ASSERT => {
                    let ok = if x == ASSERT_REGION_START {
                        pos == ctx.region.first
                    } else {
                        pos == ctx.region.end || injected(ctx, Fault::IgnoreBoundaryEnd)
                    };
                    if !ok {
                        break;
                    }
                    pc = y;
                }
                _ => {
                    insert(ctx, lane, pc, start, &cl.work)?;
                    break;
                }
            }
        }
        match cl.stack.pop() {
            None => return Ok(()),
            Some((next_pc, offset)) => {
                let offset = offset as usize;
                cl.work.copy_from_slice(&cl.frames[offset..offset + stride]);
                cl.frames.truncate(offset);
                pc = next_pc;
            }
        }
    }
}

/// Inserts a configuration unless an identical one is already present at this position.
fn insert(ctx: &Ctx<'_>, lane: &mut Lane, pc: u32, start: u32, caps: &[u32]) -> Result<(), Limit> {
    let slot = pc as usize;
    let live = lane.stamp[slot] == lane.gen;
    let head = if live { lane.head[slot] } else { 0 };
    let ignore_caps = injected(ctx, Fault::MergeIgnoresCaptures);
    let mut link = head;
    while link != 0 {
        let index = (link - 1) as usize;
        let thread = lane.threads[index];
        if thread.start == start {
            let same_caps =
                ignore_caps || &lane.caps[index * ctx.stride..(index + 1) * ctx.stride] == caps;
            if same_caps {
                return Ok(());
            }
        }
        link = thread.next;
    }
    if lane.threads.len() >= ctx.max_active {
        return Err(Limit::ActiveConfigurations);
    }
    let index = lane.threads.len();
    lane.threads.push(Thread {
        pc,
        start,
        next: head,
    });
    lane.caps.extend_from_slice(caps);
    lane.head[slot] = index as u32 + 1;
    lane.stamp[slot] = lane.gen;
    Ok(())
}

/// Records an accepted configuration. `caps` holds the rule's capture words.
fn emit(
    ctx: &Ctx<'_>,
    out: &mut Matches,
    region: u32,
    rule_index: usize,
    start: u32,
    end: u32,
    caps: &[u32],
) -> Result<(), Limit> {
    if out.records.len() >= ctx.max_matches {
        return Err(Limit::Matches);
    }
    let entry = ctx.rules[rule_index];
    let rule: RuleId = if injected(ctx, Fault::WrongRuleId) {
        RuleId(rule_index as u32)
    } else {
        entry.id
    };
    let slots = usize::from(entry.slots);
    let cap_offset = out.spans.len();
    for slot in 0..slots {
        let word = slot * 3;
        let token_start = caps[word + 1];
        if token_start == UNSET {
            out.spans.push(None);
        } else {
            let token_end = caps[word + 2];
            let (byte_start, byte_end) =
                capture_bytes(ctx.tokens, token_start, token_end, ctx.region.end);
            out.spans.push(Some(CaptureSpan {
                token_start,
                token_end,
                byte_start,
                byte_end,
            }));
        }
    }
    out.records.push(Record {
        rule,
        region,
        token_start: start,
        token_end: end,
        byte_start: ctx.tokens[start as usize].start,
        byte_end: ctx.tokens[(end - 1) as usize].end,
        cap_offset: cap_offset as u32,
        cap_len: slots as u32,
    });
    Ok(())
}

/// Byte interval of a capture. An empty capture is a zero-width point: the start of
/// the token at its position inside the region, or the end of the previous token at
/// the region end.
fn capture_bytes(
    tokens: &[Token],
    token_start: u32,
    token_end: u32,
    region_end: u32,
) -> (u32, u32) {
    if token_start < token_end {
        (
            tokens[token_start as usize].start,
            tokens[(token_end - 1) as usize].end,
        )
    } else if token_start < region_end {
        let at = tokens[token_start as usize].start;
        (at, at)
    } else {
        let at = tokens[(token_start - 1) as usize].end;
        (at, at)
    }
}
