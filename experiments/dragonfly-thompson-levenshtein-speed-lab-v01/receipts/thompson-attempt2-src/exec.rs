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
    DispatchAction, DispatchTable, Inst, Program, RuleEntry, StaticClosure, ASSERT_REGION_START,
    OP_ACCEPT, OP_ANY, OP_ASSERT, OP_CAP_CLOSE, OP_CAP_OPEN, OP_CLASS, OP_MATCH, OP_SPLIT,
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
    cur1: Lane1,
    nxt1: Lane1,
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

/// Inline 1-capture-slot thread (`stride == 3`): all fields live in one 24-byte record.
#[derive(Clone, Copy)]
struct Thread1 {
    pc: u32,
    start: u32,
    next: u32,
    c0: u32,
    c1: u32,
    c2: u32,
}

/// One position's configuration list for general / zero-capture execution.
#[derive(Default)]
struct Lane {
    threads: Vec<Thread>,
    caps: Vec<u32>,
    head: Vec<u32>,
    stamp: Vec<u32>,
    last_start: Vec<u32>,
    gen: u32,
}

impl Lane {
    fn reset(&mut self, pcs: usize) {
        if self.head.len() < pcs {
            self.head.resize(pcs, 0);
            self.stamp.resize(pcs, 0);
            self.last_start.resize(pcs, 0);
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

/// One position's configuration list for inline 1-capture-slot execution (`stride == 3`).
#[derive(Default)]
struct Lane1 {
    threads: Vec<Thread1>,
    head: Vec<u32>,
    stamp: Vec<u32>,
    gen: u32,
}

impl Lane1 {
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
    }
}

/// Working buffers for one epsilon closure.
#[derive(Default)]
struct Closure {
    work: Vec<u32>,
    frames: Vec<u32>,
    stack: Vec<(u32, u32)>,
    pc_stack: Vec<u32>,
    cap1_stack: Vec<(u32, [u32; 3])>,
}

struct Ctx<'a> {
    tokens: &'a [Token],
    code: &'a [Inst],
    rules: &'a [RuleEntry],
    generic: &'a [u32],
    dispatch_raw: &'a [(u32, u32)],
    dispatch_fast: &'a DispatchTable,
    closures: &'a [StaticClosure],
    closure_targets: &'a [u32],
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

#[inline(always)]
fn fault_active(ctx: &Ctx<'_>) -> bool {
    #[cfg(test)]
    {
        ctx.fault != Fault::None
    }
    #[cfg(not(test))]
    {
        let _ = ctx;
        false
    }
}

/// Returns whether a leaf instruction `pc` can survive at `pos` given `next_tok` (`None` at
/// `region.end`). `OP_ACCEPT` always survives; consuming instructions survive iff `next_tok`
/// matches their predicate.
#[inline(always)]
fn leaf_survives(inst: Inst, next_tok: Option<Token>) -> bool {
    match inst.op {
        OP_ACCEPT => true,
        OP_MATCH => matches!(next_tok, Some(t) if t.id == inst.x),
        OP_CLASS => matches!(next_tok, Some(t) if ((t.classes >> inst.x) & 1) == 1),
        OP_ANY => next_tok.is_some(),
        _ => true,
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
            dispatch_raw: &self.dispatch_raw[..],
            dispatch_fast: &self.dispatch_fast,
            closures: &self.closures[..],
            closure_targets: &self.closure_targets[..],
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
            let res = if !fault_active(&ctx) {
                match stride {
                    0 => run_region_nocap(&mut ctx, index as u32, scratch, out, pcs),
                    3 => run_region_cap1(&mut ctx, index as u32, scratch, out, pcs),
                    _ => run_region(&mut ctx, index as u32, scratch, out, pcs),
                }
            } else {
                run_region(&mut ctx, index as u32, scratch, out, pcs)
            };
            if let Err(limit) = res {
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

// ============================================================================
// Specialized Engine 1: Zero-capture (`stride == 0`) with static closures + lookahead
// ============================================================================

fn run_region_nocap(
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
    let rules = ctx.rules;
    let mut position = region.first;

    loop {
        let cur_tok = if position < region.end {
            Some(ctx.tokens[position as usize])
        } else {
            None
        };
        let next_pos = position + 1;
        let next_tok = if next_pos < region.end {
            Some(ctx.tokens[next_pos as usize])
        } else {
            None
        };

        if let Some(tok) = cur_tok {
            let generic = ctx.generic;
            for &rule_index in generic {
                close_nocap_pruned(
                    ctx,
                    cur,
                    closure,
                    rules[rule_index as usize].entry,
                    position,
                    position,
                    cur_tok,
                )?;
            }
            let actions = ctx.dispatch_fast.lookup(tok.id);
            for &action in actions {
                match action {
                    DispatchAction::Direct { next_pc } => {
                        ctx.work += 2;
                        if ctx.work > ctx.max_work {
                            return Err(Limit::Work);
                        }
                        close_nocap_pruned(ctx, nxt, closure, next_pc, position, next_pos, next_tok)?;
                    }
                    DispatchAction::WrappedCap { next_pc, .. } => {
                        ctx.work += 4;
                        if ctx.work > ctx.max_work {
                            return Err(Limit::Work);
                        }
                        close_nocap_pruned(ctx, nxt, closure, next_pc, position, next_pos, next_tok)?;
                    }
                    DispatchAction::General { rule_index } => {
                        close_nocap_pruned(
                            ctx,
                            cur,
                            closure,
                            rules[rule_index as usize].entry,
                            position,
                            position,
                            cur_tok,
                        )?;
                    }
                }
            }
        }

        let count = cur.threads.len();
        for i in 0..count {
            let thread = cur.threads[i];
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let inst = ctx.code[thread.pc as usize];
            match inst.op {
                OP_ACCEPT => {
                    emit_nocap(ctx, out, index, inst.x as usize, thread.start, position)?;
                }
                OP_MATCH => {
                    if let Some(tok) = cur_tok {
                        if tok.id == inst.x {
                            close_nocap_pruned(
                                ctx,
                                nxt,
                                closure,
                                inst.y,
                                thread.start,
                                next_pos,
                                next_tok,
                            )?;
                        }
                    }
                }
                OP_CLASS => {
                    if let Some(tok) = cur_tok {
                        if ((tok.classes >> inst.x) & 1) == 1 {
                            close_nocap_pruned(
                                ctx,
                                nxt,
                                closure,
                                inst.y,
                                thread.start,
                                next_pos,
                                next_tok,
                            )?;
                        }
                    }
                }
                OP_ANY if cur_tok.is_some() => {
                    close_nocap_pruned(
                        ctx,
                        nxt,
                        closure,
                        inst.y,
                        thread.start,
                        next_pos,
                        next_tok,
                    )?;
                }
                _ => {}
            }
        }

        if position >= region.end {
            return Ok(());
        }
        std::mem::swap(&mut *cur, &mut *nxt);
        nxt.reset(pcs);
        position = next_pos;
    }
}

#[inline(always)]
fn close_nocap_pruned(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane,
    cl: &mut Closure,
    pc0: u32,
    start: u32,
    pos: u32,
    tok_at_pos: Option<Token>,
) -> Result<(), Limit> {
    let sc = ctx.closures[pc0 as usize];
    if sc.len != 0 {
        ctx.work += u64::from(sc.work);
        if ctx.work > ctx.max_work {
            return Err(Limit::Work);
        }
        let off = sc.offset as usize;
        let targets = &ctx.closure_targets[off..off + usize::from(sc.len)];
        for &target_pc in targets {
            let inst = ctx.code[target_pc as usize];
            if leaf_survives(inst, tok_at_pos) {
                insert_nocap(ctx, lane, target_pc, start)?;
            }
        }
        return Ok(());
    }
    close_nocap_dynamic(ctx, lane, cl, pc0, start, pos, tok_at_pos)
}

fn close_nocap_dynamic(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane,
    cl: &mut Closure,
    pc0: u32,
    start: u32,
    pos: u32,
    tok_at_pos: Option<Token>,
) -> Result<(), Limit> {
    cl.pc_stack.clear();
    let mut pc = pc0;
    loop {
        loop {
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let inst = ctx.code[pc as usize];
            match inst.op {
                OP_SPLIT => {
                    cl.pc_stack.push(inst.y);
                    pc = inst.x;
                }
                OP_CAP_OPEN | OP_CAP_CLOSE => {
                    pc = inst.y;
                }
                OP_ASSERT => {
                    let ok = if inst.x == ASSERT_REGION_START {
                        pos == ctx.region.first
                    } else {
                        pos == ctx.region.end
                    };
                    if !ok {
                        break;
                    }
                    pc = inst.y;
                }
                _ => {
                    if leaf_survives(inst, tok_at_pos) {
                        insert_nocap(ctx, lane, pc, start)?;
                    }
                    break;
                }
            }
        }
        match cl.pc_stack.pop() {
            None => return Ok(()),
            Some(next_pc) => pc = next_pc,
        }
    }
}

#[inline(always)]
fn insert_nocap(ctx: &Ctx<'_>, lane: &mut Lane, pc: u32, start: u32) -> Result<(), Limit> {
    let slot = pc as usize;
    let live = lane.stamp[slot] == lane.gen;
    let head = if live {
        if lane.last_start[slot] == start {
            return Ok(());
        }
        let mut link = lane.head[slot];
        while link != 0 {
            let thread = lane.threads[(link - 1) as usize];
            if thread.start == start {
                lane.last_start[slot] = start;
                return Ok(());
            }
            link = thread.next;
        }
        lane.head[slot]
    } else {
        0
    };
    if lane.threads.len() >= ctx.max_active {
        return Err(Limit::ActiveConfigurations);
    }
    let index = lane.threads.len();
    lane.threads.push(Thread {
        pc,
        start,
        next: head,
    });
    lane.head[slot] = index as u32 + 1;
    lane.stamp[slot] = lane.gen;
    lane.last_start[slot] = start;
    Ok(())
}

#[inline]
fn emit_nocap(
    ctx: &Ctx<'_>,
    out: &mut Matches,
    region: u32,
    rule_index: usize,
    start: u32,
    end: u32,
) -> Result<(), Limit> {
    if out.records.len() >= ctx.max_matches {
        return Err(Limit::Matches);
    }
    let entry = ctx.rules[rule_index];
    out.records.push(Record {
        rule: entry.id,
        region,
        token_start: start,
        token_end: end,
        byte_start: ctx.tokens[start as usize].start,
        byte_end: ctx.tokens[(end - 1) as usize].end,
        cap_offset: out.spans.len() as u32,
        cap_len: 0,
    });
    Ok(())
}

// ============================================================================
// Specialized Engine 2: Single-capture (`stride == 3`) with inline Thread1,
// static closures, and lookahead dead-consumer pruning
// ============================================================================

fn run_region_cap1(
    ctx: &mut Ctx<'_>,
    index: u32,
    scratch: &mut Scratch,
    out: &mut Matches,
    pcs: usize,
) -> Result<(), Limit> {
    let Scratch {
        cur1,
        nxt1,
        closure,
        ..
    } = scratch;
    cur1.reset(pcs);
    nxt1.reset(pcs);
    let region = ctx.region;
    let rules = ctx.rules;
    let mut position = region.first;

    loop {
        let cur_tok = if position < region.end {
            Some(ctx.tokens[position as usize])
        } else {
            None
        };
        let next_pos = position + 1;
        let next_tok = if next_pos < region.end {
            Some(ctx.tokens[next_pos as usize])
        } else {
            None
        };

        if let Some(tok) = cur_tok {
            let generic = ctx.generic;
            for &rule_index in generic {
                close_cap1_pruned(
                    ctx,
                    cur1,
                    closure,
                    rules[rule_index as usize].entry,
                    position,
                    position,
                    [UNSET; 3],
                    cur_tok,
                )?;
            }
            let actions = ctx.dispatch_fast.lookup(tok.id);
            for &action in actions {
                match action {
                    DispatchAction::Direct { next_pc } => {
                        ctx.work += 2;
                        if ctx.work > ctx.max_work {
                            return Err(Limit::Work);
                        }
                        close_cap1_pruned(
                            ctx,
                            nxt1,
                            closure,
                            next_pc,
                            position,
                            next_pos,
                            [UNSET; 3],
                            next_tok,
                        )?;
                    }
                    DispatchAction::WrappedCap { next_pc, .. } => {
                        ctx.work += 4;
                        if ctx.work > ctx.max_work {
                            return Err(Limit::Work);
                        }
                        close_cap1_pruned(
                            ctx,
                            nxt1,
                            closure,
                            next_pc,
                            position,
                            next_pos,
                            [position, position, next_pos],
                            next_tok,
                        )?;
                    }
                    DispatchAction::General { rule_index } => {
                        close_cap1_pruned(
                            ctx,
                            cur1,
                            closure,
                            rules[rule_index as usize].entry,
                            position,
                            position,
                            [UNSET; 3],
                            cur_tok,
                        )?;
                    }
                }
            }
        }

        let count = cur1.threads.len();
        for i in 0..count {
            let t = cur1.threads[i];
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let inst = ctx.code[t.pc as usize];
            let caps = [t.c0, t.c1, t.c2];
            match inst.op {
                OP_ACCEPT => {
                    emit(ctx, out, index, inst.x as usize, t.start, position, &caps)?;
                }
                OP_MATCH => {
                    if let Some(tok) = cur_tok {
                        if tok.id == inst.x {
                            close_cap1_pruned(
                                ctx, nxt1, closure, inst.y, t.start, next_pos, caps, next_tok,
                            )?;
                        }
                    }
                }
                OP_CLASS => {
                    if let Some(tok) = cur_tok {
                        if ((tok.classes >> inst.x) & 1) == 1 {
                            close_cap1_pruned(
                                ctx, nxt1, closure, inst.y, t.start, next_pos, caps, next_tok,
                            )?;
                        }
                    }
                }
                OP_ANY if cur_tok.is_some() => {
                    close_cap1_pruned(
                        ctx, nxt1, closure, inst.y, t.start, next_pos, caps, next_tok,
                    )?;
                }
                _ => {}
            }
        }

        if position >= region.end {
            return Ok(());
        }
        std::mem::swap(&mut *cur1, &mut *nxt1);
        nxt1.reset(pcs);
        position = next_pos;
    }
}

#[allow(clippy::too_many_arguments)]
#[inline(always)]
fn close_cap1_pruned(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane1,
    cl: &mut Closure,
    pc0: u32,
    start: u32,
    pos: u32,
    caps0: [u32; 3],
    tok_at_pos: Option<Token>,
) -> Result<(), Limit> {
    let sc = ctx.closures[pc0 as usize];
    if sc.len != 0 {
        ctx.work += u64::from(sc.work);
        if ctx.work > ctx.max_work {
            return Err(Limit::Work);
        }
        let off = sc.offset as usize;
        let targets = &ctx.closure_targets[off..off + usize::from(sc.len)];
        for &target_pc in targets {
            let inst = ctx.code[target_pc as usize];
            if leaf_survives(inst, tok_at_pos) {
                insert_cap1(ctx, lane, target_pc, start, caps0)?;
            }
        }
        return Ok(());
    }
    close_cap1_dynamic(ctx, lane, cl, pc0, start, pos, caps0, tok_at_pos)
}

#[allow(clippy::too_many_arguments)]
fn close_cap1_dynamic(
    ctx: &mut Ctx<'_>,
    lane: &mut Lane1,
    cl: &mut Closure,
    pc0: u32,
    start: u32,
    pos: u32,
    caps0: [u32; 3],
    tok_at_pos: Option<Token>,
) -> Result<(), Limit> {
    cl.cap1_stack.clear();
    let mut pc = pc0;
    let mut caps = caps0;
    loop {
        loop {
            ctx.work += 1;
            if ctx.work > ctx.max_work {
                return Err(Limit::Work);
            }
            let inst = ctx.code[pc as usize];
            match inst.op {
                OP_SPLIT => {
                    cl.cap1_stack.push((inst.y, caps));
                    pc = inst.x;
                }
                OP_CAP_OPEN => {
                    caps[0] = pos;
                    pc = inst.y;
                }
                OP_CAP_CLOSE => {
                    let open = caps[0];
                    caps[1] = open;
                    caps[2] = pos;
                    pc = inst.y;
                }
                OP_ASSERT => {
                    let ok = if inst.x == ASSERT_REGION_START {
                        pos == ctx.region.first
                    } else {
                        pos == ctx.region.end
                    };
                    if !ok {
                        break;
                    }
                    pc = inst.y;
                }
                _ => {
                    if leaf_survives(inst, tok_at_pos) {
                        insert_cap1(ctx, lane, pc, start, caps)?;
                    }
                    break;
                }
            }
        }
        match cl.cap1_stack.pop() {
            None => return Ok(()),
            Some((next_pc, saved)) => {
                pc = next_pc;
                caps = saved;
            }
        }
    }
}

#[inline(always)]
fn insert_cap1(
    ctx: &Ctx<'_>,
    lane: &mut Lane1,
    pc: u32,
    start: u32,
    caps: [u32; 3],
) -> Result<(), Limit> {
    let slot = pc as usize;
    let live = lane.stamp[slot] == lane.gen;
    let head = if live { lane.head[slot] } else { 0 };
    let mut link = head;
    while link != 0 {
        let t = lane.threads[(link - 1) as usize];
        if t.start == start && t.c0 == caps[0] && t.c1 == caps[1] && t.c2 == caps[2] {
            return Ok(());
        }
        link = t.next;
    }
    if lane.threads.len() >= ctx.max_active {
        return Err(Limit::ActiveConfigurations);
    }
    let index = lane.threads.len();
    lane.threads.push(Thread1 {
        pc,
        start,
        next: head,
        c0: caps[0],
        c1: caps[1],
        c2: caps[2],
    });
    lane.head[slot] = index as u32 + 1;
    lane.stamp[slot] = lane.gen;
    Ok(())
}

// ============================================================================
// General Engine (multi-capture `stride >= 6` and test fault injection)
// ============================================================================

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
    let use_fast = !fault_active(ctx);
    let mut position = region.first;

    loop {
        if position < region.end && seeding_allowed(ctx, position) {
            let token = ctx.tokens[position as usize].id;
            let generic = ctx.generic;
            for &rule_index in generic {
                seed(ctx, cur, closure, rules[rule_index as usize], position)?;
            }
            if use_fast {
                let actions = ctx.dispatch_fast.lookup(token);
                for &action in actions {
                    match action {
                        DispatchAction::Direct { next_pc } => {
                            ctx.work += 2;
                            if ctx.work > ctx.max_work {
                                return Err(Limit::Work);
                            }
                            closure.work.fill(UNSET);
                            close(ctx, nxt, closure, next_pc, position, position + 1)?;
                        }
                        DispatchAction::WrappedCap { slot, next_pc } => {
                            ctx.work += 4;
                            if ctx.work > ctx.max_work {
                                return Err(Limit::Work);
                            }
                            closure.work.fill(UNSET);
                            let w = usize::from(slot) * 3;
                            closure.work[w] = position;
                            closure.work[w + 1] = position;
                            closure.work[w + 2] = position + 1;
                            close(ctx, nxt, closure, next_pc, position, position + 1)?;
                        }
                        DispatchAction::General { rule_index } => {
                            seed(ctx, cur, closure, rules[rule_index as usize], position)?;
                        }
                    }
                }
            } else {
                let dispatch = ctx.dispatch_raw;
                let low = dispatch.partition_point(|&(id, _)| id < token);
                let high = dispatch.partition_point(|&(id, _)| id <= token);
                for &(_, rule_index) in &dispatch[low..high] {
                    seed(ctx, cur, closure, rules[rule_index as usize], position)?;
                }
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
            let inst = ctx.code[thread.pc as usize];
            let caps = i * stride..(i + 1) * stride;
            match inst.op {
                OP_ACCEPT => {
                    emit(
                        ctx,
                        out,
                        index,
                        inst.x as usize,
                        thread.start,
                        position,
                        &cur.caps[caps],
                    )?;
                }
                OP_MATCH | OP_CLASS | OP_ANY
                    if position < region.end && consumes(ctx, inst.op, inst.x, position) =>
                {
                    closure.work.copy_from_slice(&cur.caps[caps]);
                    close(ctx, nxt, closure, inst.y, thread.start, position + 1)?;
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
            let inst = ctx.code[pc as usize];
            match inst.op {
                OP_SPLIT => {
                    let offset = cl.frames.len();
                    cl.frames.extend_from_slice(&cl.work);
                    cl.stack.push((inst.y, offset as u32));
                    pc = inst.x;
                }
                OP_CAP_OPEN => {
                    cl.work[inst.x as usize * 3] = pos;
                    pc = inst.y;
                }
                OP_CAP_CLOSE => {
                    let word = inst.x as usize * 3;
                    if !injected(ctx, Fault::DropCaptureClose) {
                        let open = cl.work[word];
                        cl.work[word + 1] = open;
                        cl.work[word + 2] = if injected(ctx, Fault::CaptureEndOffByOne) {
                            pos.saturating_sub(1)
                        } else {
                            pos
                        };
                    }
                    pc = inst.y;
                }
                OP_ASSERT => {
                    let ok = if inst.x == ASSERT_REGION_START {
                        pos == ctx.region.first
                    } else {
                        pos == ctx.region.end || injected(ctx, Fault::IgnoreBoundaryEnd)
                    };
                    if !ok {
                        break;
                    }
                    pc = inst.y;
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
