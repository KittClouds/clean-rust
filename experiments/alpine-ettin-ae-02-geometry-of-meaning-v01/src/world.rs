use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fmt;

/// Ground-truth symbol alphabet: 0 = Empty, 1..=6 = {alpha, beta, gamma, delta, sigma, omega}.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[repr(u8)]
pub enum StateVal {
    Empty = 0,
    Alpha = 1,
    Beta = 2,
    Gamma = 3,
    Delta = 4,
    Sigma = 5,
    Omega = 6,
}

impl StateVal {
    pub const ALL: [StateVal; 7] = [
        StateVal::Empty,
        StateVal::Alpha,
        StateVal::Beta,
        StateVal::Gamma,
        StateVal::Delta,
        StateVal::Sigma,
        StateVal::Omega,
    ];

    pub fn from_u8(v: u8) -> Result<Self, WorldError> {
        match v {
            0 => Ok(StateVal::Empty),
            1 => Ok(StateVal::Alpha),
            2 => Ok(StateVal::Beta),
            3 => Ok(StateVal::Gamma),
            4 => Ok(StateVal::Delta),
            5 => Ok(StateVal::Sigma),
            6 => Ok(StateVal::Omega),
            _ => Err(WorldError::InvalidStateVal(v)),
        }
    }

    pub fn as_u8(self) -> u8 {
        self as u8
    }

    pub fn name(self) -> &'static str {
        match self {
            StateVal::Empty => "empty",
            StateVal::Alpha => "alpha",
            StateVal::Beta => "beta",
            StateVal::Gamma => "gamma",
            StateVal::Delta => "delta",
            StateVal::Sigma => "sigma",
            StateVal::Omega => "omega",
        }
    }
}

/// Observed alphabet: -1 = Unknown (strictly distinct from 0 = Empty), 0 = Empty, 1..=6 = Symbols.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[repr(i8)]
pub enum ObsVal {
    Unknown = -1,
    Empty = 0,
    Alpha = 1,
    Beta = 2,
    Gamma = 3,
    Delta = 4,
    Sigma = 5,
    Omega = 6,
}

impl ObsVal {
    pub fn from_i8(v: i8) -> Result<Self, WorldError> {
        match v {
            -1 => Ok(ObsVal::Unknown),
            0 => Ok(ObsVal::Empty),
            1 => Ok(ObsVal::Alpha),
            2 => Ok(ObsVal::Beta),
            3 => Ok(ObsVal::Gamma),
            4 => Ok(ObsVal::Delta),
            5 => Ok(ObsVal::Sigma),
            6 => Ok(ObsVal::Omega),
            _ => Err(WorldError::InvalidObsVal(v)),
        }
    }

    pub fn as_i8(self) -> i8 {
        self as i8
    }

    pub fn matches(self, s: StateVal) -> bool {
        match self {
            ObsVal::Unknown => true,
            _ => self.as_i8() == s.as_u8() as i8,
        }
    }

    pub fn to_state(self) -> Option<StateVal> {
        match self {
            ObsVal::Unknown => None,
            _ => StateVal::from_u8(self.as_i8() as u8).ok(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ContainerMeta {
    pub handle: u8,
    pub surface: String,
    pub role_tag: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PrimOp {
    Copy(u8, u8),
    Move(u8, u8),
    Swap(u8, u8),
    Clear(u8),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum FormalOp {
    Copy(u8, u8),
    Move(u8, u8),
    Swap(u8, u8),
    Clear(u8),
}

impl FormalOp {
    pub fn instantiate(self, args: &[u8]) -> Result<PrimOp, WorldError> {
        let chk = |idx: u8| -> Result<u8, WorldError> {
            args.get(idx as usize)
                .copied()
                .ok_or_else(|| WorldError::InvalidProgram(format!("formal slot {idx} out of bounds")))
        };
        match self {
            FormalOp::Copy(a, b) if a != b => Ok(PrimOp::Copy(chk(a)?, chk(b)?)),
            FormalOp::Move(a, b) if a != b => Ok(PrimOp::Move(chk(a)?, chk(b)?)),
            FormalOp::Swap(a, b) if a != b => Ok(PrimOp::Swap(chk(a)?, chk(b)?)),
            FormalOp::Clear(a) => Ok(PrimOp::Clear(chk(a)?)),
            _ => Err(WorldError::InvalidProgram("binary formal op requires distinct slots".into())),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum PrimKind {
    Copy,
    Move,
    Swap,
    Clear,
}

impl PrimKind {
    pub const ALL: [PrimKind; 4] = [PrimKind::Copy, PrimKind::Move, PrimKind::Swap, PrimKind::Clear];

    pub fn arity(self) -> usize {
        match self {
            PrimKind::Clear => 1,
            PrimKind::Copy | PrimKind::Move | PrimKind::Swap => 2,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            PrimKind::Copy => "COPY",
            PrimKind::Move => "MOVE",
            PrimKind::Swap => "SWAP",
            PrimKind::Clear => "CLEAR",
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.to_ascii_uppercase().as_str() {
            "COPY" => Some(PrimKind::Copy),
            "MOVE" => Some(PrimKind::Move),
            "SWAP" => Some(PrimKind::Swap),
            "CLEAR" => Some(PrimKind::Clear),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct VerbProgram {
    pub arity: u8,
    pub ops: Vec<FormalOp>,
}

impl VerbProgram {
    pub fn primitive(kind: PrimKind) -> Self {
        match kind {
            PrimKind::Copy => Self { arity: 2, ops: vec![FormalOp::Copy(0, 1)] },
            PrimKind::Move => Self { arity: 2, ops: vec![FormalOp::Move(0, 1)] },
            PrimKind::Swap => Self { arity: 2, ops: vec![FormalOp::Swap(0, 1)] },
            PrimKind::Clear => Self { arity: 1, ops: vec![FormalOp::Clear(0)] },
        }
    }

    pub fn validate(&self) -> Result<(), WorldError> {
        if !(1..=4).contains(&self.arity) {
            return Err(WorldError::InvalidProgram(format!("arity {} invalid", self.arity)));
        }
        if !(1..=8).contains(&self.ops.len()) {
            return Err(WorldError::InvalidProgram(format!("depth {} invalid", self.ops.len())));
        }
        let dummy: Vec<u8> = (0..self.arity).collect();
        for &op in &self.ops {
            let p = op.instantiate(&dummy)?;
            validate_prim_op(p, self.arity as usize)?;
        }
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum Condition {
    Always,
    IfEmpty { handle: u8 },
    UnlessEmpty { handle: u8 },
    IfHolds { handle: u8, sym: u8 },
    UnlessHolds { handle: u8, sym: u8 },
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ActionCall {
    pub verb: String,
    pub args: Vec<u8>,
    #[serde(default)]
    pub negated: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Clause {
    pub condition: Condition,
    pub action: ActionCall,
    #[serde(default)]
    pub otherwise: Option<ActionCall>,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct InstructionAst {
    pub clauses: Vec<Clause>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum TriState {
    Entailed,
    Contradicted,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WorldError {
    InvalidOperand,
    InvalidStateVal(u8),
    InvalidObsVal(i8),
    UnknownVerb(String),
    ArityMismatch,
    InvalidProgram(String),
}

impl fmt::Display for WorldError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            WorldError::InvalidOperand => write!(f, "invalid operand"),
            WorldError::InvalidStateVal(v) => write!(f, "invalid state val {v}"),
            WorldError::InvalidObsVal(v) => write!(f, "invalid obs val {v}"),
            WorldError::UnknownVerb(v) => write!(f, "unknown verb {v}"),
            WorldError::ArityMismatch => write!(f, "arity mismatch"),
            WorldError::InvalidProgram(m) => write!(f, "invalid program: {m}"),
        }
    }
}

impl std::error::Error for WorldError {}

pub fn validate_prim_op(op: PrimOp, n: usize) -> Result<(), WorldError> {
    match op {
        PrimOp::Copy(a, b) | PrimOp::Move(a, b) | PrimOp::Swap(a, b) => {
            if (a as usize) >= n || (b as usize) >= n || a == b {
                return Err(WorldError::InvalidOperand);
            }
        }
        PrimOp::Clear(a) => {
            if (a as usize) >= n {
                return Err(WorldError::InvalidOperand);
            }
        }
    }
    Ok(())
}

pub fn apply_prim_op(state: &mut [StateVal], op: PrimOp) -> Result<(), WorldError> {
    validate_prim_op(op, state.len())?;
    match op {
        PrimOp::Copy(a, b) => state[b as usize] = state[a as usize],
        PrimOp::Move(a, b) => {
            let v = state[a as usize];
            state[a as usize] = StateVal::Empty;
            state[b as usize] = v;
        }
        PrimOp::Swap(a, b) => state.swap(a as usize, b as usize),
        PrimOp::Clear(a) => state[a as usize] = StateVal::Empty,
    }
    Ok(())
}

pub fn apply_prim_ops_atomic(state: &mut [StateVal], ops: &[PrimOp]) -> Result<(), WorldError> {
    let mut scratch = state.to_vec();
    for &op in ops {
        apply_prim_op(&mut scratch, op)?;
    }
    state.copy_from_slice(&scratch);
    Ok(())
}

pub fn eval_condition(state: &[StateVal], cond: &Condition) -> Result<bool, WorldError> {
    match *cond {
        Condition::Always => Ok(true),
        Condition::IfEmpty { handle } => {
            let s = *state.get(handle as usize).ok_or(WorldError::InvalidOperand)?;
            Ok(s == StateVal::Empty)
        }
        Condition::UnlessEmpty { handle } => {
            let s = *state.get(handle as usize).ok_or(WorldError::InvalidOperand)?;
            Ok(s != StateVal::Empty)
        }
        Condition::IfHolds { handle, sym } => {
            let s = *state.get(handle as usize).ok_or(WorldError::InvalidOperand)?;
            Ok(s == StateVal::from_u8(sym)?)
        }
        Condition::UnlessHolds { handle, sym } => {
            let s = *state.get(handle as usize).ok_or(WorldError::InvalidOperand)?;
            Ok(s != StateVal::from_u8(sym)?)
        }
    }
}

pub fn ast_arities_match_mapping(ast: &InstructionAst, mapping: &HashMap<String, VerbProgram>) -> bool {
    for cl in &ast.clauses {
        match mapping.get(&cl.action.verb) {
            Some(p) if cl.action.args.len() == p.arity as usize => {}
            _ => return false,
        }
        if let Some(alt) = &cl.otherwise {
            match mapping.get(&alt.verb) {
                Some(p) if alt.args.len() == p.arity as usize => {}
                _ => return false,
            }
        }
    }
    true
}

fn exec_action(scratch: &mut [StateVal], act: &ActionCall, mapping: &HashMap<String, VerbProgram>) -> Result<(), WorldError> {
    for &a in &act.args {
        if (a as usize) >= scratch.len() {
            return Err(WorldError::InvalidOperand);
        }
    }
    if act.negated {
        return Ok(());
    }
    let prog = mapping.get(&act.verb).ok_or_else(|| WorldError::UnknownVerb(act.verb.clone()))?;
    if act.args.len() != prog.arity as usize {
        return Err(WorldError::ArityMismatch);
    }
    for &fop in &prog.ops {
        let p = fop.instantiate(&act.args)?;
        apply_prim_op(scratch, p)?;
    }
    Ok(())
}

pub fn execute_ast_with_mapping(
    initial: &[StateVal],
    ast: &InstructionAst,
    mapping: &HashMap<String, VerbProgram>,
) -> Result<Vec<StateVal>, WorldError> {
    let mut scratch = initial.to_vec();
    for cl in &ast.clauses {
        if eval_condition(&scratch, &cl.condition)? {
            exec_action(&mut scratch, &cl.action, mapping)?;
        } else if let Some(alt) = &cl.otherwise {
            exec_action(&mut scratch, alt, mapping)?;
        }
    }
    Ok(scratch)
}

pub fn expand_partial_obs(obs: &[ObsVal]) -> Result<Vec<Vec<StateVal>>, WorldError> {
    let unk = obs.iter().filter(|&&o| o == ObsVal::Unknown).count();
    if unk > 4 {
        return Err(WorldError::InvalidProgram("too many unknown slots".into()));
    }
    let mut worlds = vec![Vec::with_capacity(obs.len())];
    for &o in obs {
        if let Some(s) = o.to_state() {
            for w in &mut worlds {
                w.push(s);
            }
        } else {
            let mut next = Vec::with_capacity(worlds.len() * 7);
            for w in &worlds {
                for s in StateVal::ALL {
                    let mut c = w.clone();
                    c.push(s);
                    next.push(c);
                }
            }
            worlds = next;
        }
    }
    Ok(worlds)
}

pub fn obs_matches_state(obs: &[ObsVal], state: &[StateVal]) -> bool {
    obs.len() == state.len() && obs.iter().zip(state.iter()).all(|(o, s)| o.matches(*s))
}

pub fn eval_relational_query(candidates: &[Vec<StateVal>], handle: u8, sym: u8) -> Result<TriState, WorldError> {
    if candidates.is_empty() {
        return Ok(TriState::Unknown);
    }
    let target = StateVal::from_u8(sym)?;
    let mut t = false;
    let mut f = false;
    for w in candidates {
        let v = *w.get(handle as usize).ok_or(WorldError::InvalidOperand)?;
        if v == target { t = true; } else { f = true; }
        if t && f {
            return Ok(TriState::Unknown);
        }
    }
    if t { Ok(TriState::Entailed) } else { Ok(TriState::Contradicted) }
}

pub fn bytes_to_states(bytes: &[u8]) -> Result<Vec<StateVal>, WorldError> {
    bytes.iter().map(|&b| StateVal::from_u8(b)).collect()
}

pub fn states_to_bytes(states: &[StateVal]) -> Vec<u8> {
    states.iter().map(|s| s.as_u8()).collect()
}

pub fn i8_to_obs(bytes: &[i8]) -> Result<Vec<ObsVal>, WorldError> {
    bytes.iter().map(|&b| ObsVal::from_i8(b)).collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SourceAuthority {
    LawfulObserved,
    NoisyObs,
    Withheld,
    Conflict,
    Sham,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SupportEvent {
    pub event_id: String,
    pub seq_idx: usize,
    pub source_authority: SourceAuthority,
    pub prompt_text: String,
    pub initial_obs: Vec<i8>,
    pub final_obs: Option<Vec<i8>>,
    pub feedback_delay: u8,
    pub parsed_hint_d1_spans: Vec<[usize; 2]>,
    pub parsed_hint_d2_handles: Vec<u8>,
    pub parsed_hint_d3_ast: InstructionAst,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FeedbackEvent {
    pub event_id: String,
    pub deliver_after_seq: usize,
    pub final_obs: Vec<i8>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum QueryKind {
    Execution,
    Relational,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TargetRelation {
    pub handle: u8,
    pub sym: u8,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QueryItem {
    pub query_id: String,
    pub query_kind: QueryKind,
    pub prompt_text: String,
    pub initial_obs: Vec<i8>,
    pub target_relation: Option<TargetRelation>,
    pub parsed_hint_d1_spans: Vec<[usize; 2]>,
    pub parsed_hint_d2_handles: Vec<u8>,
    pub parsed_hint_d3_ast: InstructionAst,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MultiworldProbe {
    pub initial_state: Vec<u8>,
    pub expected_world: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EvaluatorOnly {
    pub hidden_mapping: HashMap<String, String>,
    pub hidden_composite_def: Option<VerbProgram>,
    pub expected_world_states: Vec<Vec<u8>>,
    pub expected_relational_label: Option<TriState>,
    pub is_identifiable: bool,
    pub is_ambiguous_reference: bool,
    pub multiworld_probes: Vec<MultiworldProbe>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Episode {
    pub episode_id: String,
    pub split: String,
    pub level: String,
    pub stratum: String,
    pub template_family: String,
    pub skeleton_id: String,
    pub vocab_signature: String,
    pub n_containers: u8,
    pub containers_meta: Vec<ContainerMeta>,
    pub nonce_verbs: Vec<String>,
    #[serde(default)]
    pub eps_noise: f64,
    #[serde(default)]
    pub pair_group_id: Option<String>,
    #[serde(default)]
    pub pair_role: Option<String>,
    pub support_events: Vec<SupportEvent>,
    #[serde(default)]
    pub feedback_events: Vec<FeedbackEvent>,
    pub query: QueryItem,
    pub evaluator_only: EvaluatorOnly,
}
