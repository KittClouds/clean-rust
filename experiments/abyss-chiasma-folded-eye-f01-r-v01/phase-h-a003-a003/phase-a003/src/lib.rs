use abyss_chiasma_folded_eye_f01_r::cert::{
    dropped_channel_radius, endpoint_factorized_interval, exact_rectangular_support,
    CertifiedInterval, ContractKey, EndpointResult, Observation, Portfolio,
};
use abyss_chiasma_folded_eye_f01_r::fixed::{Edit, Fixed, FixedError};
use smallvec::SmallVec;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Mutation { pub index: usize, pub old_bits: u32, pub new_bits: u32 }

#[derive(Clone, Debug)]
pub struct TransitionReceipt {
    pub stream_id: u64,
    pub branch_id: u64,
    pub generation: u64,
    pub from_epoch: u64,
    pub to_epoch: u64,
    pub complete_edit_count: usize,
    pub q_edits: SmallVec<[Mutation; 8]>,
    pub x_edits: SmallVec<[Mutation; 8]>,
    pub channel_increments: SmallVec<[i64; 4]>,
    pub residual_bound: u64,
    pub signed_delta_phi: Fixed<10>,
    pub declared_after_score: Fixed<10>,
    pub declared_after_bits: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AdmissionError {
    StreamMismatch, BranchMismatch, GenerationMismatch, EpochMismatch,
    IncompleteCoverage, InvalidDimension, InvalidEdit, DuplicateOrUnsorted,
    OldValueMismatch, NonFinite, EndpointScoreMismatch, EndpointBitsMismatch,
    ChannelMismatch, ResidualMismatch,
}

/// A producer-certified immutable transition. Its receipt and endpoint witnesses are
/// private so Eyes consume only a value that passed the one-time full-endpoint audit.
#[derive(Clone, Debug)]
pub struct CertifiedTransition {
    receipt: TransitionReceipt,
    dimension: usize,
    before_score: Fixed<10>,
    after_score: Fixed<10>,
}

fn finite(bits: u32) -> bool {
    ((bits >> 23) & 0xff) != 0xff
}

fn issue_from_endpoints(
    stream_id: u64, branch_id: u64, generation: u64, epoch: u64,
    old_q: &[u32], old_x: &[u32], new_q: &[u32], new_x: &[u32],
    channel_increments: Vec<i64>, residual_bound: u64,
) -> Result<(TransitionReceipt, Fixed<10>, Fixed<10>), FixedError> {
    if old_q.len() != old_x.len() || old_q.len() != new_q.len() || old_x.len() != new_x.len() {
        return Err(FixedError::DimensionMismatch);
    }
    let to_epoch = epoch.checked_add(1).ok_or(FixedError::WidthOverflow)?;
    let mut q_edits = SmallVec::<[Mutation; 8]>::new();
    let mut x_edits = SmallVec::<[Mutation; 8]>::new();
    let mut before = Fixed::<10>::zero();
    let mut after = Fixed::<10>::zero();
    for i in 0..old_q.len() {
        let (oq, ox, nq, nx) = (old_q[i], old_x[i], new_q[i], new_x[i]);
        if !finite(oq) || !finite(ox) || !finite(nq) || !finite(nx) {
            return Err(FixedError::NonFiniteInput);
        }
        before = before.add_product(oq, ox)?;
        after = after.add_product(nq, nx)?;
        if oq != nq { q_edits.push(Mutation { index: i, old_bits: oq, new_bits: nq }); }
        if ox != nx { x_edits.push(Mutation { index: i, old_bits: ox, new_bits: nx }); }
    }
    let edit_count = q_edits.len() + x_edits.len();
    let receipt = TransitionReceipt {
        stream_id, branch_id, generation, from_epoch: epoch, to_epoch,
        complete_edit_count: edit_count, q_edits, x_edits,
        channel_increments: SmallVec::from_vec(channel_increments), residual_bound,
        signed_delta_phi: after.sub(before)?, declared_after_score: after,
        declared_after_bits: after.round_to_f32_bits(),
    };
    Ok((receipt, before, after))
}

/// Issue and internally certify an endpoint transition from a single cache-linear pass.
/// The independent Python oracle and `certify_producer_receipt` remain the parity controls.
pub fn issue_certified_receipt(
    stream_id: u64, branch_id: u64, generation: u64, epoch: u64,
    old_q: &[u32], old_x: &[u32], new_q: &[u32], new_x: &[u32],
    channel_increments: Vec<i64>, residual_bound: u64,
) -> Result<(TransitionReceipt, CertifiedTransition), FixedError> {
    let (receipt, before_score, after_score) = issue_from_endpoints(
        stream_id, branch_id, generation, epoch, old_q, old_x, new_q, new_x,
        channel_increments, residual_bound,
    )?;
    let certificate = CertifiedTransition {
        receipt: receipt.clone(), dimension: old_q.len(), before_score, after_score,
    };
    Ok((receipt, certificate))
}

pub fn issue_receipt(
    stream_id: u64, branch_id: u64, generation: u64, epoch: u64,
    old_q: &[u32], old_x: &[u32], new_q: &[u32], new_x: &[u32],
    channel_increments: Vec<i64>, residual_bound: u64,
) -> Result<TransitionReceipt, FixedError> {
    issue_from_endpoints(
        stream_id, branch_id, generation, epoch, old_q, old_x, new_q, new_x,
        channel_increments, residual_bound,
    ).map(|(receipt, _, _)| receipt)
}

/// Build the producer receipt directly from sparse mutations, without allocating endpoint copies.
pub fn issue_certified_receipt_from_edits(
    stream_id: u64, branch_id: u64, generation: u64, epoch: u64,
    old_q: &[u32], old_x: &[u32], q_inputs: &[Edit], x_inputs: &[Edit],
    channel_increments: &[i64], residual_bound: u64,
) -> Result<(TransitionReceipt, CertifiedTransition, Fixed<10>, Fixed<10>), FixedError> {
    if old_q.len() != old_x.len() { return Err(FixedError::DimensionMismatch); }
    let to_epoch = epoch.checked_add(1).ok_or(FixedError::WidthOverflow)?;
    for edits in [q_inputs, x_inputs] {
        let mut previous = None;
        for edit in edits {
            if edit.index >= old_q.len() { return Err(FixedError::InvalidEdit); }
            if let Some(prior) = previous {
                if edit.index == prior { return Err(FixedError::DuplicateEdit); }
                if edit.index < prior { return Err(FixedError::UnsortedEdit); }
            }
            if !finite(edit.bits) { return Err(FixedError::NonFiniteInput); }
            previous = Some(edit.index);
        }
    }
    let mut q_edits = SmallVec::<[Mutation; 8]>::new();
    let mut x_edits = SmallVec::<[Mutation; 8]>::new();
    let (mut qi, mut xi) = (0usize, 0usize);
    let (mut before, mut after) = (Fixed::<10>::zero(), Fixed::<10>::zero());
    for i in 0..old_q.len() {
        let old_q_bits = old_q[i];
        let old_x_bits = old_x[i];
        if !finite(old_q_bits) || !finite(old_x_bits) { return Err(FixedError::NonFiniteInput); }
        let new_q_bits = if q_inputs.get(qi).is_some_and(|e| e.index == i) {
            let value = q_inputs[qi].bits;
            qi += 1;
            value
        } else { old_q_bits };
        let new_x_bits = if x_inputs.get(xi).is_some_and(|e| e.index == i) {
            let value = x_inputs[xi].bits;
            xi += 1;
            value
        } else { old_x_bits };
        before = before.add_product(old_q_bits, old_x_bits)?;
        after = after.add_product(new_q_bits, new_x_bits)?;
        if old_q_bits != new_q_bits { q_edits.push(Mutation { index: i, old_bits: old_q_bits, new_bits: new_q_bits }); }
        if old_x_bits != new_x_bits { x_edits.push(Mutation { index: i, old_bits: old_x_bits, new_bits: new_x_bits }); }
    }
    if qi != q_inputs.len() || xi != x_inputs.len() { return Err(FixedError::InvalidEdit); }
    let edit_count = q_edits.len() + x_edits.len();
    let receipt = TransitionReceipt {
        stream_id, branch_id, generation, from_epoch: epoch, to_epoch,
        complete_edit_count: edit_count, q_edits, x_edits,
        channel_increments: SmallVec::from_slice(channel_increments), residual_bound,
        signed_delta_phi: after.sub(before)?, declared_after_score: after,
        declared_after_bits: after.round_to_f32_bits(),
    };
    let certificate = CertifiedTransition {
        receipt: receipt.clone(), dimension: old_q.len(), before_score: before, after_score: after,
    };
    Ok((receipt, certificate, before, after))
}

/// Independently verify an untrusted receipt against complete endpoint snapshots in one pass.
pub fn certify_producer_receipt(
    r: &TransitionReceipt, expected_stream: u64, expected_branch: u64,
    expected_generation: u64, current_epoch: u64,
    old_q: &[u32], old_x: &[u32], new_q: &[u32], new_x: &[u32],
    expected_channel_increments: &[i64], expected_residual_bound: u64,
) -> Result<CertifiedTransition, AdmissionError> {
    if r.stream_id != expected_stream { return Err(AdmissionError::StreamMismatch); }
    if r.branch_id != expected_branch { return Err(AdmissionError::BranchMismatch); }
    if r.generation != expected_generation { return Err(AdmissionError::GenerationMismatch); }
    if current_epoch.checked_add(1) != Some(r.to_epoch) || r.from_epoch != current_epoch {
        return Err(AdmissionError::EpochMismatch);
    }
    if old_q.len() != old_x.len() || old_q.len() != new_q.len() || old_x.len() != new_x.len() {
        return Err(AdmissionError::InvalidDimension);
    }
    if r.channel_increments.as_slice() != expected_channel_increments { return Err(AdmissionError::ChannelMismatch); }
    if r.residual_bound != expected_residual_bound { return Err(AdmissionError::ResidualMismatch); }
    let (mut qi, mut xi) = (0usize, 0usize);
    let (mut before_score, mut after_score) = (Fixed::<10>::zero(), Fixed::<10>::zero());
    for i in 0..old_q.len() {
        let (oq, ox, nq, nx) = (old_q[i], old_x[i], new_q[i], new_x[i]);
        if !finite(oq) || !finite(ox) || !finite(nq) || !finite(nx) { return Err(AdmissionError::NonFinite); }
        let q_entry = r.q_edits.get(qi);
        if oq != nq {
            if !q_entry.is_some_and(|e| e.index == i && e.old_bits == oq && e.new_bits == nq) {
                return Err(AdmissionError::IncompleteCoverage);
            }
            qi += 1;
        } else if q_entry.is_some_and(|e| e.index <= i) {
            return Err(AdmissionError::IncompleteCoverage);
        }
        let x_entry = r.x_edits.get(xi);
        if ox != nx {
            if !x_entry.is_some_and(|e| e.index == i && e.old_bits == ox && e.new_bits == nx) {
                return Err(AdmissionError::IncompleteCoverage);
            }
            xi += 1;
        } else if x_entry.is_some_and(|e| e.index <= i) {
            return Err(AdmissionError::IncompleteCoverage);
        }
        before_score = before_score.add_product(oq, ox).map_err(|_| AdmissionError::NonFinite)?;
        after_score = after_score.add_product(nq, nx).map_err(|_| AdmissionError::NonFinite)?;
    }
    if qi != r.q_edits.len() || xi != r.x_edits.len()
        || r.complete_edit_count != qi + xi {
        return Err(AdmissionError::IncompleteCoverage);
    }
    if after_score.sub(before_score).map_err(|_| AdmissionError::EndpointScoreMismatch)? != r.signed_delta_phi
        || after_score != r.declared_after_score {
        return Err(AdmissionError::EndpointScoreMismatch);
    }
    if after_score.round_to_f32_bits() != r.declared_after_bits {
        return Err(AdmissionError::EndpointBitsMismatch);
    }
    Ok(CertifiedTransition { receipt: r.clone(), dimension: old_q.len(), before_score, after_score })
}

impl CertifiedTransition {
    pub fn before_score(&self) -> Fixed<10> { self.before_score }
    pub fn after_score(&self) -> Fixed<10> { self.after_score }
}

/// Score-only path for a one-step observer. It reads the shared immutable source and
/// updates only the exact score accumulator; the full stateful API below remains available.
pub fn consume_certified_transition_score(
    c: &CertifiedTransition, stream: u64, branch: u64, generation: u64, epoch: u64,
    q: &[u32], x: &[u32], score: Fixed<10>,
) -> Result<Fixed<10>, AdmissionError> {
    let r = &c.receipt;
    if r.stream_id != stream { return Err(AdmissionError::StreamMismatch); }
    if r.branch_id != branch { return Err(AdmissionError::BranchMismatch); }
    if r.generation != generation { return Err(AdmissionError::GenerationMismatch); }
    if r.from_epoch != epoch || epoch.checked_add(1) != Some(r.to_epoch) { return Err(AdmissionError::EpochMismatch); }
    if q.len() != x.len() || q.len() != c.dimension { return Err(AdmissionError::InvalidDimension); }
    if score != c.before_score { return Err(AdmissionError::OldValueMismatch); }
    let (mut qi, mut xi) = (0usize, 0usize);
    let mut next = score;
    while qi < r.q_edits.len() || xi < r.x_edits.len() {
        let q_index = r.q_edits.get(qi).map(|e| e.index);
        let x_index = r.x_edits.get(xi).map(|e| e.index);
        let index = match (q_index, x_index) {
            (Some(a), Some(b)) => a.min(b),
            (Some(a), None) => a,
            (None, Some(b)) => b,
            (None, None) => break,
        };
        let old_q = q.get(index).copied().ok_or(AdmissionError::InvalidEdit)?;
        let old_x = x.get(index).copied().ok_or(AdmissionError::InvalidEdit)?;
        let new_q = if q_index == Some(index) {
            let e = r.q_edits[qi];
            qi += 1;
            if old_q != e.old_bits { return Err(AdmissionError::OldValueMismatch); }
            e.new_bits
        } else { old_q };
        let new_x = if x_index == Some(index) {
            let e = r.x_edits[xi];
            xi += 1;
            if old_x != e.old_bits { return Err(AdmissionError::OldValueMismatch); }
            e.new_bits
        } else { old_x };
        next = next.add_product(new_q, new_x).and_then(|v| v.sub_product(old_q, old_x))
            .map_err(|_| AdmissionError::EndpointScoreMismatch)?;
    }
    if next != c.after_score { return Err(AdmissionError::EndpointScoreMismatch); }
    // The private certificate constructor checked the declared RN32 bits once at admission.
    Ok(next)
}

/// Stateful reference API; the sparse endpoint vectors are materialized for callers that retain them.
pub fn consume_certified_transition(
    c: &CertifiedTransition, stream: u64, branch: u64, generation: u64, epoch: u64,
    q: &[u32], x: &[u32], score: Fixed<10>,
) -> Result<(Vec<u32>, Vec<u32>, Fixed<10>), AdmissionError> {
    let next = consume_certified_transition_score(c, stream, branch, generation, epoch, q, x, score)?;
    let mut q2 = q.to_vec();
    let mut x2 = x.to_vec();
    for e in &c.receipt.q_edits { q2[e.index] = e.new_bits; }
    for e in &c.receipt.x_edits { x2[e.index] = e.new_bits; }
    Ok((q2, x2, next))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Invalidation { MutationCommit, ChannelRetirement, BranchSwitch, AnchorRevocation }
#[derive(Clone, Debug)]
pub struct FieldSummary { pub m: usize, pub epoch: u64, pub branch: u64, pub generation: u64, pub support_bound: u128, pub boundaries: SmallVec<[usize; 8]>, valid: bool }
impl FieldSummary {
    pub fn compile(m: usize, epoch: u64, branch: u64, generation: u64, support_bound: u128, anchors: &[usize]) -> Self {
        let mut boundaries = SmallVec::<[usize; 8]>::from_slice(anchors);
        boundaries.sort_unstable(); boundaries.dedup();
        Self { m, epoch, branch, generation, support_bound, boundaries, valid: true }
    }
    pub fn invalidate(&mut self, _why: Invalidation) { self.valid = false; }
    pub fn query(&self, epoch: u64, branch: u64, generation: u64) -> Option<&[usize]> {
        (self.valid && self.epoch == epoch && self.branch == branch && self.generation == generation).then_some(self.boundaries.as_slice())
    }
    pub fn recompile(&mut self, epoch: u64, branch: u64, generation: u64, support_bound: u128, anchors: &[usize]) {
        *self = Self::compile(self.m, epoch, branch, generation, support_bound, anchors);
    }
}

/// Epoch gate shared by cached field summaries. Failed or conflicting transitions
/// invalidate before returning so a stale summary cannot survive an observed conflict.
#[derive(Clone, Debug)]
pub struct SummaryEpochGate { pub epoch: u64, pub branch: u64, pub generation: u64 }
impl SummaryEpochGate {
    pub fn observe_transition(&mut self, summaries: &mut [FieldSummary], from: u64, to: u64, branch: u64, generation: u64) -> bool {
        for s in summaries.iter_mut() { s.invalidate(Invalidation::MutationCommit); }
        if self.epoch != from || to != from.saturating_add(1) || self.branch != branch || self.generation != generation {
            return false;
        }
        self.epoch = to;
        true
    }
    pub fn invalidate_all(summaries: &mut [FieldSummary], why: Invalidation) {
        for s in summaries { s.invalidate(why); }
    }
}

#[derive(Clone, Debug)]
pub struct Channel { pub id: u64, pub weights: Vec<i64>, pub amplitude: u64 }
#[derive(Clone, Debug, Default)]
pub struct ChannelBody { pub live: Vec<Channel>, pub private_residual: u128 }
impl ChannelBody {
    pub fn promote(&mut self, channel: Channel) { self.live.push(channel); }
    pub fn condense(&mut self, id: u64) -> Result<(), String> {
        let Some(pos) = self.live.iter().position(|c| c.id == id) else { return Err("channel missing".into()); };
        let c = self.live.remove(pos);
        let charge = dropped_channel_radius(&c.weights, c.amplitude).map_err(|e| format!("{e:?}"))?;
        self.private_residual = self.private_residual.checked_add(charge).ok_or("residual overflow")?;
        Ok(())
    }
    pub fn live_residual_bound(&self, query_norm_inf: u64) -> Result<u128, String> {
        self.private_residual.checked_mul(query_norm_inf as u128).ok_or_else(|| "scaled residual overflow".into())
    }
    pub fn should_rebase(&self, error_work: usize, d_phi: usize, theta_num: usize, theta_den: usize, dimension: usize,
                         query_norm_inf: u64, decision_margin: u128) -> Result<bool, String> {
        if theta_den == 0 { return Err("zero rebase threshold denominator".into()); }
        let used = error_work.checked_add(d_phi).ok_or("work overflow")?;
        let structural = used.checked_mul(theta_den).ok_or("threshold comparison overflow")?
            > theta_num.checked_mul(dimension).ok_or("threshold comparison overflow")?;
        let uncertainty = self.live_residual_bound(query_norm_inf)? >= decision_margin;
        Ok(structural || uncertainty)
    }
}

#[derive(Clone, Debug)]
pub struct HistoricalAnchor { pub id:u64, pub branch:u64, pub epoch:u64, pub latent_b:Option<i128>, pub revoked:bool }
impl HistoricalAnchor {
    pub fn factorized(&self, branch:u64, a_now:i128, a_anchor:i128, delta_b:(i128,i128), m:i128) -> Result<EndpointResult, String> {
        self.factorized_at(branch,self.epoch,true,a_now,a_anchor,delta_b,m)
    }
    pub fn factorized_at(&self, branch:u64, current_epoch:u64, suffix_available:bool,
                         a_now:i128, a_anchor:i128, delta_b:(i128,i128), m:i128) -> Result<EndpointResult, String> {
        if self.revoked || self.branch != branch || current_epoch < self.epoch || !suffix_available {
            return Ok(EndpointResult::RefusedAnchorUnavailable);
        }
        endpoint_factorized_interval(a_now,a_anchor,self.latent_b,delta_b,m).map_err(|e|format!("{e:?}"))
    }
}

pub fn scalar_path_bound(q: &[u32], x: &[u32], q2: &[u32], x2: &[u32]) -> Result<Fixed<10>, FixedError> {
    if q.len()!=x.len() || q.len()!=q2.len() || q.len()!=x2.len() { return Err(FixedError::DimensionMismatch); }
    let mut total=Fixed::<10>::zero();
    for i in 0..q.len() {
        let before=Fixed::<10>::product(q[i],x[i])?;
        let after=Fixed::<10>::product(q2[i],x2[i])?;
        let delta=after.sub(before)?;
        let positive=if delta.is_negative(){Fixed::<10>::zero().sub(delta)?}else{delta};
        total=total.add(positive)?;
    }
    Ok(total)
}

/// Exact E1 path allowance over only the changed coordinate union.
pub fn scalar_path_bound_sparse(q: &[u32], x: &[u32], q_edits: &[Edit], x_edits: &[Edit]) -> Result<Fixed<10>, FixedError> {
    if q.len() != x.len() { return Err(FixedError::DimensionMismatch); }
    for edits in [q_edits, x_edits] {
        if edits.windows(2).any(|pair| pair[0].index >= pair[1].index) {
            return Err(FixedError::UnsortedEdit);
        }
        for edit in edits {
            if edit.index >= q.len() { return Err(FixedError::InvalidEdit); }
            let _ = Fixed::<9>::product(edit.bits, 0)?;
        }
    }
    let (mut qi, mut xi) = (0usize, 0usize);
    let mut total = Fixed::<10>::zero();
    while qi < q_edits.len() || xi < x_edits.len() {
        let q_index = q_edits.get(qi).map(|e| e.index);
        let x_index = x_edits.get(xi).map(|e| e.index);
        let index = match (q_index, x_index) {
            (Some(a), Some(b)) => a.min(b),
            (Some(a), None) => a,
            (None, Some(b)) => b,
            (None, None) => break,
        };
        let new_q = if q_index == Some(index) { let value = q_edits[qi].bits; qi += 1; value } else { q[index] };
        let new_x = if x_index == Some(index) { let value = x_edits[xi].bits; xi += 1; value } else { x[index] };
        let before = Fixed::<10>::product(q[index], x[index])?;
        let after = Fixed::<10>::product(new_q, new_x)?;
        let delta = after.sub(before)?;
        let magnitude = if delta.is_negative() { Fixed::<10>::zero().sub(delta)? } else { delta };
        total = total.add(magnitude)?;
    }
    Ok(total)
}

pub fn support_fixture(m:usize, salt:i64) -> Result<u128,String> {
    let weights_a=[salt,1]; let weights_b=[-1,salt+1];
    let mut storage=Vec::<[i64;2]>::with_capacity(m);
    for i in 0..m { storage.push(if i%2==0 {weights_a} else {weights_b}); }
    let obs:Vec<Observation<'_>>=storage.iter().enumerate().map(|(i,w)|Observation{anchor:i%3,coefficient:if i%2==0{1}else{-1},sensitivity:w}).collect();
    exact_rectangular_support(&obs,&[vec![1,2],vec![2,1]]).map_err(|e|format!("{e:?}"))
}

pub fn portfolio_control(generation:u64, permitted:bool, current:bool) -> Portfolio {
    let key=ContractKey{task:1,branch:2,arithmetic:3,generation,scope:5,population:6};
    let a=CertifiedInterval{lo:0,hi:4,key,permitted,current};
    let b=CertifiedInterval{lo:3,hi:9,key,permitted,current};
    abyss_chiasma_folded_eye_f01_r::cert::intersect_portfolio(&[a,b])
}

pub fn checkpoint_encode(generation:u64, branch:u64, q:&[u32], x:&[u32]) -> Result<Vec<u8>,String> {
    if q.len()!=x.len(){return Err("dimension mismatch".into())}
    let score=Fixed::<10>::recompute(q,x).map_err(|e|format!("{e:?}"))?;
    let qs=q.iter().map(|b|format!("{b:08x}")).collect::<Vec<_>>().join(",");
    let xs=x.iter().map(|b|format!("{b:08x}")).collect::<Vec<_>>().join(",");
    Ok(format!("CHIA3|{generation}|{branch}|{}|{qs}|{xs}|{}\n",q.len(),score.to_hex()).into_bytes())
}

pub fn checkpoint_verify(bytes:&[u8]) -> Result<(u64,u64,Vec<u32>,Vec<u32>,Fixed<10>),String> {
    let text=std::str::from_utf8(bytes).map_err(|e|e.to_string())?;
    let f:Vec<_>=text.trim_end().split('|').collect();
    if f.len()!=7 || f[0]!="CHIA3" { return Err("checkpoint format".into()); }
    let generation=f[1].parse().map_err(|e:std::num::ParseIntError|e.to_string())?;
    let branch=f[2].parse().map_err(|e:std::num::ParseIntError|e.to_string())?;
    let dim:usize=f[3].parse().map_err(|e:std::num::ParseIntError|e.to_string())?;
    let parse=|s:&str|->Result<Vec<u32>,String>{if s.is_empty(){Ok(Vec::new())}else{s.split(',').map(|x|u32::from_str_radix(x,16).map_err(|e|e.to_string())).collect()}};
    let q=parse(f[4])?; let x=parse(f[5])?;
    if q.len()!=dim || x.len()!=dim{return Err("checkpoint dimension".into())}
    let score=Fixed::<10>::recompute(&q,&x).map_err(|e|format!("{e:?}"))?;
    if score.to_hex()!=f[6] {return Err("checkpoint score mismatch".into())}
    Ok((generation,branch,q,x,score))
}

#[cfg(test)]
mod tests {
    use super::*;
    const ONE:u32=0x3f80_0000;
    #[test] fn producer_receipt_certification_rejects_named_controls_and_preserves_signed_zero() {
        let q=vec![0,ONE]; let x=vec![ONE,ONE]; let q2=vec![0x8000_0000,ONE]; let x2=x.clone();
        let valid=issue_receipt(1,2,3,0,&q,&x,&q2,&x2,vec![1,-1],2).unwrap();
        let certify=|r:&TransitionReceipt|certify_producer_receipt(r,1,2,3,0,&q,&x,&q2,&x2,&[1,-1],2);
        let accepted=certify(&valid).unwrap();
        let before=Fixed::<10>::recompute(&q,&x).unwrap();
        let (accepted,_,_)=consume_certified_transition(&accepted,1,2,3,0,&q,&x,before).unwrap();
        assert_eq!(accepted[0],0x8000_0000); // raw +0 -> -0 identity survives
        let mut missing=valid.clone(); missing.q_edits.clear();
        assert!(matches!(certify(&missing),Err(AdmissionError::IncompleteCoverage)));
        let mut duplicate=valid.clone(); duplicate.q_edits.push(duplicate.q_edits[0]); duplicate.complete_edit_count+=1;
        assert!(matches!(certify(&duplicate),Err(AdmissionError::IncompleteCoverage)));
        let mut order=valid.clone(); order.from_epoch=1; order.to_epoch=2;
        assert!(matches!(certify(&order),Err(AdmissionError::EpochMismatch)));
        assert!(matches!(certify_producer_receipt(&valid,1,9,3,0,&q,&x,&q2,&x2,&[1,-1],2),Err(AdmissionError::BranchMismatch)));
        let mut forged=valid.clone(); forged.declared_after_bits^=1;
        assert!(matches!(certify(&forged),Err(AdmissionError::EndpointBitsMismatch)));
    }
    #[test] fn summaries_invalidate_on_every_required_event_for_all_m() {
        for m in [2,4,8,16,32] { for why in [Invalidation::MutationCommit,Invalidation::ChannelRetirement,Invalidation::BranchSwitch,Invalidation::AnchorRevocation] {
            let mut s=FieldSummary::compile(m,4,8,10,99,&[0,1,1,3]);
            assert!(s.query(4,8,10).is_some()); s.invalidate(why);
            assert!(s.query(4,8,10).is_none()); assert!(s.query(5,8,10).is_none());
            s.recompile(5,9,11,101,&[2,4]); assert!(s.query(5,9,11).is_some());
        }}
    }
    #[test] fn producer_certifies_complete_endpoint_once_and_consumers_apply_sparse_receipt() {
        let q=vec![ONE,ONE]; let x=vec![ONE,ONE]; let q2=vec![0xbf80_0000,ONE]; let x2=x.clone();
        let r=issue_receipt(7,8,9,4,&q,&x,&q2,&x2,vec![3,-2],5).unwrap();
        let cert=certify_producer_receipt(&r,7,8,9,4,&q,&x,&q2,&x2,&[3,-2],5).unwrap();
        let before=Fixed::<10>::recompute(&q,&x).unwrap();
        let (got_q,got_x,got_score)=consume_certified_transition(&cert,7,8,9,4,&q,&x,before).unwrap();
        let expected_score=Fixed::<10>::recompute(&q2,&x2).unwrap();
        assert_eq!((got_q,got_x,got_score),(q2.clone(),x2.clone(),expected_score));
        let mut omitted=r.clone(); omitted.q_edits.clear(); omitted.complete_edit_count=0;
        assert!(matches!(certify_producer_receipt(&omitted,7,8,9,4,&q,&x,&q2,&x,&[3,-2],5),Err(AdmissionError::IncompleteCoverage)));
        assert!(matches!(certify_producer_receipt(&r,7,8,9,4,&q,&x,&q,&x,&[3,-2],5),Err(AdmissionError::IncompleteCoverage)));
        assert!(matches!(certify_producer_receipt(&r,7,8,9,4,&q,&x,&q2,&x2,&[3,-2],4),Err(AdmissionError::ResidualMismatch)));
    }
    #[test] fn sparse_receipt_builder_and_score_only_consumer_match_full_endpoint_reference() {
        let q=vec![ONE,0x4000_0000,0xbf80_0000,0x3e80_0000];
        let x=vec![0x3f00_0000,ONE,0x3f80_0000,0xc000_0000];
        let qe=[Edit{index:0,bits:0x8000_0000},Edit{index:3,bits:0x4080_0000}];
        let xe=[Edit{index:1,bits:0xc000_0000},Edit{index:3,bits:0x3f00_0000}];
        let mut q2=q.clone(); let mut x2=x.clone();
        for e in qe { q2[e.index]=e.bits; }
        for e in xe { x2[e.index]=e.bits; }
        let (receipt,cert,before,after)=issue_certified_receipt_from_edits(71,9,3,0,&q,&x,&qe,&xe,&[0,0],0).unwrap();
        assert_eq!(before,Fixed::<10>::recompute(&q,&x).unwrap());
        assert_eq!(after,Fixed::<10>::recompute(&q2,&x2).unwrap());
        assert_eq!(certify_producer_receipt(&receipt,71,9,3,0,&q,&x,&q2,&x2,&[0,0],0).unwrap().after_score(),after);
        assert_eq!(consume_certified_transition_score(&cert,71,9,3,0,&q,&x,before).unwrap(),after);
        assert_eq!(q[0],ONE); assert_eq!(x[1],ONE);
        assert!(matches!(consume_certified_transition_score(&cert,71,9,3,0,&q,&x,Fixed::<10>::zero()),Err(AdmissionError::OldValueMismatch)));
        let mut stale=q.clone(); stale[0]=0;
        assert!(matches!(consume_certified_transition_score(&cert,71,9,3,0,&stale,&x,before),Err(AdmissionError::OldValueMismatch)));
    }
    #[test] fn channel_condensation_rebase_and_endpoint_controls() {
        let mut c=ChannelBody::default(); c.promote(Channel{id:7,weights:vec![1,-2,3],amplitude:2});
        c.condense(7).unwrap(); assert!(c.live.is_empty()); assert_eq!(c.private_residual,12);
        assert_eq!(c.live_residual_bound(10).unwrap(),120);
        assert!(c.should_rebase(3,4,1,5,4,10,100).unwrap());
        let e=endpoint_factorized_interval(0,0,Some(0),(-1,1),1).unwrap();
        assert_eq!(e,EndpointResult::Interval{lo:0,hi:0});
    }
    #[test] fn anchor_revocation_and_checkpoint_round_trip_are_fail_closed() {
        let mut a=HistoricalAnchor{id:1,branch:2,epoch:3,latent_b:Some(0),revoked:false};
        assert_eq!(a.factorized(2,0,0,(-1,1),1).unwrap(),EndpointResult::Interval{lo:0,hi:0});
        assert_eq!(a.factorized_at(2,4,false,0,0,(-1,1),1).unwrap(),EndpointResult::RefusedAnchorUnavailable);
        assert_eq!(a.factorized_at(2,2,true,0,0,(-1,1),1).unwrap(),EndpointResult::RefusedAnchorUnavailable);
        a.revoked=true; assert_eq!(a.factorized_at(2,4,true,0,0,(-1,1),1).unwrap(),EndpointResult::RefusedAnchorUnavailable);
        let re_admitted=HistoricalAnchor{id:2,branch:2,epoch:4,latent_b:Some(1),revoked:false};
        assert_eq!(re_admitted.factorized_at(2,4,true,1,0,(-1,1),1).unwrap(),EndpointResult::Interval{lo:0,hi:2});
        let q=vec![ONE,0x4000_0000]; let x=vec![0x4040_0000,0x3f00_0000];
        let bytes=checkpoint_encode(8,2,&q,&x).unwrap();
        let (g,b,q2,x2,s)=checkpoint_verify(&bytes).unwrap();
        assert_eq!((g,b,q2,x2),(8,2,q.clone(),x.clone())); assert_eq!(s,Fixed::<10>::recompute(&q,&x).unwrap());
    }
}
