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

    pub const SYMBOLS: [StateVal; 6] = [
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

    pub fn from_name(s: &str) -> Option<Self> {
        match s.to_ascii_lowercase().as_str() {
            "empty" => Some(StateVal::Empty),
            "alpha" => Some(StateVal::Alpha),
            "beta" => Some(StateVal::Beta),
            "gamma" => Some(StateVal::Gamma),
            "delta" => Some(StateVal::Delta),
            "sigma" => Some(StateVal::Sigma),
            "omega" => Some(StateVal::Omega),
            _ => None,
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

    pub fn from_state(s: StateVal) -> Self {
        match s {
            StateVal::Empty => ObsVal::Empty,
            StateVal::Alpha => ObsVal::Alpha,
            StateVal::Beta => ObsVal::Beta,
            StateVal::Gamma => ObsVal::Gamma,
            StateVal::Delta => ObsVal::Delta,
            StateVal::Sigma => ObsVal::Sigma,
            StateVal::Omega => ObsVal::Omega,
        }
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

/// Physical container in the world state.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Container {
    pub handle: u8,
    pub surface: String,
    pub role_tag: String,
    pub val: StateVal,
}

/// Public container metadata without ground-truth contents.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ContainerMeta {
    pub handle: u8,
    pub surface: String,
    pub role_tag: String,
}

/// Public primitive operations on concrete container handles.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum PrimOp {
    Copy(u8, u8),
    Move(u8, u8),
    Swap(u8, u8),
    Clear(u8),
}

impl PrimOp {
    pub fn arity(self) -> usize {
        match self {
            PrimOp::Clear(_) => 1,
            PrimOp::Copy(_, _) | PrimOp::Move(_, _) | PrimOp::Swap(_, _) => 2,
        }
    }

    pub fn kind_name(self) -> &'static str {
        match self {
            PrimOp::Copy(_, _) => "COPY",
            PrimOp::Move(_, _) => "MOVE",
            PrimOp::Swap(_, _) => "SWAP",
            PrimOp::Clear(_) => "CLEAR",
        }
    }
}

/// Formal primitive operations using 0-based parameter slot indices for composite programs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum FormalOp {
    Copy(u8, u8),
    Move(u8, u8),
    Swap(u8, u8),
    Clear(u8),
}

impl FormalOp {
    pub fn instantiate(self, args: &[u8]) -> Result<PrimOp, WorldError> {
        let bound_check = |idx: u8| -> Result<u8, WorldError> {
            args.get(idx as usize).copied().ok_or_else(|| {
                WorldError::InvalidProgram(format!(
                    "formal operand {idx} out of bounds for arity {}",
                    args.len()
                ))
            })
        };
        match self {
            FormalOp::Copy(a, b) => {
                if a == b {
                    return Err(WorldError::InvalidProgram("formal Copy requires distinct slots".into()));
                }
                Ok(PrimOp::Copy(bound_check(a)?, bound_check(b)?))
            }
            FormalOp::Move(a, b) => {
                if a == b {
                    return Err(WorldError::InvalidProgram("formal Move requires distinct slots".into()));
                }
                Ok(PrimOp::Move(bound_check(a)?, bound_check(b)?))
            }
            FormalOp::Swap(a, b) => {
                if a == b {
                    return Err(WorldError::InvalidProgram("formal Swap requires distinct slots".into()));
                }
                Ok(PrimOp::Swap(bound_check(a)?, bound_check(b)?))
            }
            FormalOp::Clear(a) => Ok(PrimOp::Clear(bound_check(a)?)),
        }
    }
}

/// Primitive or composite verb program definition (formal arity 1..=4, depth 1..=8).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct VerbProgram {
    pub arity: u8,
    pub ops: Vec<FormalOp>,
}

impl VerbProgram {
    pub fn primitive(kind: PrimKind) -> Self {
        match kind {
            PrimKind::Copy => Self {
                arity: 2,
                ops: vec![FormalOp::Copy(0, 1)],
            },
            PrimKind::Move => Self {
                arity: 2,
                ops: vec![FormalOp::Move(0, 1)],
            },
            PrimKind::Swap => Self {
                arity: 2,
                ops: vec![FormalOp::Swap(0, 1)],
            },
            PrimKind::Clear => Self {
                arity: 1,
                ops: vec![FormalOp::Clear(0)],
            },
        }
    }

    pub fn validate(&self) -> Result<(), WorldError> {
        if !(1..=4).contains(&self.arity) {
            return Err(WorldError::InvalidProgram(format!(
                "arity {} outside 1..=4",
                self.arity
            )));
        }
        if !(1..=8).contains(&self.ops.len()) {
            return Err(WorldError::InvalidProgram(format!(
                "program depth {} outside 1..=8",
                self.ops.len()
            )));
        }
        let dummy_args: Vec<u8> = (0..self.arity).collect();
        for &op in &self.ops {
            let prim = op.instantiate(&dummy_args)?;
            validate_prim_op(prim, self.arity as usize)?;
        }
        Ok(())
    }
}

/// The 4 canonical primitive operation classes.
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

/// Guard condition evaluated at a clause's execution point.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum Condition {
    Always,
    IfEmpty { handle: u8 },
    UnlessEmpty { handle: u8 },
    IfHolds { handle: u8, sym: u8 },
    UnlessHolds { handle: u8, sym: u8 },
}

/// Verb invocation with concrete container handles and explicit negation flag.
/// `negated == true` is strictly a NO-OP (never a silent inverse).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ActionCall {
    pub verb: String,
    pub args: Vec<u8>,
    #[serde(default)]
    pub negated: bool,
}

/// Single conditional clause with optional `otherwise` branch.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Clause {
    pub condition: Condition,
    pub action: ActionCall,
    #[serde(default)]
    pub otherwise: Option<ActionCall>,
}

/// Typed AST with clauses already ordered in resolved execution order
/// (`Before C1, C2` -> `[C2, C1]`; `After C1, C2` | `First C1, then C2` -> `[C1, C2]`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct InstructionAst {
    pub clauses: Vec<Clause>,
}

/// Tri-state relational entailment result.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum TriState {
    Entailed,
    Contradicted,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WorldError {
    InvalidOperand {
        op: &'static str,
        a: u8,
        b: Option<u8>,
        n_containers: usize,
    },
    InvalidStateVal(u8),
    InvalidObsVal(i8),
    UnknownVerb(String),
    ArityMismatch {
        verb: String,
        expected: usize,
        got: usize,
    },
    InvalidProgram(String),
    InconsistentSupport,
}

impl fmt::Display for WorldError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            WorldError::InvalidOperand { op, a, b, n_containers } => match b {
                Some(b_val) => write!(
                    f,
                    "invalid operands ({a}, {b_val}) for {op} with {n_containers} containers"
                ),
                None => write!(
                    f,
                    "invalid operand ({a}) for {op} with {n_containers} containers"
                ),
            },
            WorldError::InvalidStateVal(v) => write!(f, "invalid StateVal byte: {v}"),
            WorldError::InvalidObsVal(v) => write!(f, "invalid ObsVal byte: {v}"),
            WorldError::UnknownVerb(v) => write!(f, "unknown verb: {v}"),
            WorldError::ArityMismatch { verb, expected, got } => {
                write!(f, "arity mismatch for {verb}: expected {expected}, got {got}")
            }
            WorldError::InvalidProgram(msg) => write!(f, "invalid program: {msg}"),
            WorldError::InconsistentSupport => write!(f, "inconsistent support hypotheses"),
        }
    }
}

impl std::error::Error for WorldError {}

/// Validate a single `PrimOp` without mutating any world state.
pub fn validate_prim_op(op: PrimOp, n_containers: usize) -> Result<(), WorldError> {
    let check_idx = |idx: u8, name: &'static str, other: Option<u8>| -> Result<(), WorldError> {
        if (idx as usize) >= n_containers {
            return Err(WorldError::InvalidOperand {
                op: name,
                a: idx,
                b: other,
                n_containers,
            });
        }
        Ok(())
    };
    match op {
        PrimOp::Copy(src, dst) => {
            check_idx(src, "COPY", Some(dst))?;
            check_idx(dst, "COPY", Some(src))?;
            if src == dst {
                return Err(WorldError::InvalidOperand {
                    op: "COPY",
                    a: src,
                    b: Some(dst),
                    n_containers,
                });
            }
        }
        PrimOp::Move(src, dst) => {
            check_idx(src, "MOVE", Some(dst))?;
            check_idx(dst, "MOVE", Some(src))?;
            if src == dst {
                return Err(WorldError::InvalidOperand {
                    op: "MOVE",
                    a: src,
                    b: Some(dst),
                    n_containers,
                });
            }
        }
        PrimOp::Swap(a, b) => {
            check_idx(a, "SWAP", Some(b))?;
            check_idx(b, "SWAP", Some(a))?;
            if a == b {
                return Err(WorldError::InvalidOperand {
                    op: "SWAP",
                    a,
                    b: Some(b),
                    n_containers,
                });
            }
        }
        PrimOp::Clear(a) => {
            check_idx(a, "CLEAR", None)?;
        }
    }
    Ok(())
}

/// Apply one `PrimOp` to `state`, leaving `state` untouched on error.
pub fn apply_prim_op(state: &mut [StateVal], op: PrimOp) -> Result<(), WorldError> {
    validate_prim_op(op, state.len())?;
    match op {
        PrimOp::Copy(src, dst) => {
            state[dst as usize] = state[src as usize];
        }
        PrimOp::Move(src, dst) => {
            let v = state[src as usize];
            state[src as usize] = StateVal::Empty;
            state[dst as usize] = v;
        }
        PrimOp::Swap(a, b) => {
            state.swap(a as usize, b as usize);
        }
        PrimOp::Clear(a) => {
            state[a as usize] = StateVal::Empty;
        }
    }
    Ok(())
}

/// Atomically execute a sequence of `PrimOp`s; zero partial side effects on error.
pub fn apply_prim_ops_atomic(state: &mut [StateVal], ops: &[PrimOp]) -> Result<(), WorldError> {
    let mut scratch = state.to_vec();
    for &op in ops {
        apply_prim_op(&mut scratch, op)?;
    }
    state.copy_from_slice(&scratch);
    Ok(())
}

/// Evaluate a `Condition` at the current execution state.
pub fn eval_condition(state: &[StateVal], cond: &Condition) -> Result<bool, WorldError> {
    let n = state.len();
    match *cond {
        Condition::Always => Ok(true),
        Condition::IfEmpty { handle } => {
            if (handle as usize) >= n {
                return Err(WorldError::InvalidOperand {
                    op: "IF_EMPTY",
                    a: handle,
                    b: None,
                    n_containers: n,
                });
            }
            Ok(state[handle as usize] == StateVal::Empty)
        }
        Condition::UnlessEmpty { handle } => {
            if (handle as usize) >= n {
                return Err(WorldError::InvalidOperand {
                    op: "UNLESS_EMPTY",
                    a: handle,
                    b: None,
                    n_containers: n,
                });
            }
            Ok(state[handle as usize] != StateVal::Empty)
        }
        Condition::IfHolds { handle, sym } => {
            if (handle as usize) >= n {
                return Err(WorldError::InvalidOperand {
                    op: "IF_HOLDS",
                    a: handle,
                    b: None,
                    n_containers: n,
                });
            }
            let target = StateVal::from_u8(sym)?;
            Ok(state[handle as usize] == target)
        }
        Condition::UnlessHolds { handle, sym } => {
            if (handle as usize) >= n {
                return Err(WorldError::InvalidOperand {
                    op: "UNLESS_HOLDS",
                    a: handle,
                    b: None,
                    n_containers: n,
                });
            }
            let target = StateVal::from_u8(sym)?;
            Ok(state[handle as usize] != target)
        }
    }
}

fn execute_action(
    scratch: &mut [StateVal],
    action: &ActionCall,
    mapping: &HashMap<String, VerbProgram>,
) -> Result<(), WorldError> {
    for &arg in &action.args {
        if (arg as usize) >= scratch.len() {
            return Err(WorldError::InvalidOperand {
                op: "ACTION_ARG",
                a: arg,
                b: None,
                n_containers: scratch.len(),
            });
        }
    }
    if action.negated {
        // Explicit negation is strictly NO-OP (never a silent inverse).
        return Ok(());
    }
    let prog = mapping
        .get(&action.verb)
        .ok_or_else(|| WorldError::UnknownVerb(action.verb.clone()))?;
    prog.validate()?;
    if action.args.len() != prog.arity as usize {
        return Err(WorldError::ArityMismatch {
            verb: action.verb.clone(),
            expected: prog.arity as usize,
            got: action.args.len(),
        });
    }
    for &fop in &prog.ops {
        let prim = fop.instantiate(&action.args)?;
        apply_prim_op(scratch, prim)?;
    }
    Ok(())
}

/// Deterministic exact AST executor with atomic rollback on error.
pub fn execute_ast_with_mapping(
    initial: &[StateVal],
    ast: &InstructionAst,
    mapping: &HashMap<String, VerbProgram>,
) -> Result<Vec<StateVal>, WorldError> {
    let mut scratch = initial.to_vec();
    for clause in &ast.clauses {
        if eval_condition(&scratch, &clause.condition)? {
            execute_action(&mut scratch, &clause.action, mapping)?;
        } else if let Some(alt) = &clause.otherwise {
            execute_action(&mut scratch, alt, mapping)?;
        }
    }
    Ok(scratch)
}

/// Expand partial observations (`Unknown = -1`) into all concrete world states (max 4 unknowns = 2401 worlds).
pub fn expand_partial_obs(obs: &[ObsVal]) -> Result<Vec<Vec<StateVal>>, WorldError> {
    let unknown_count = obs.iter().filter(|&&o| o == ObsVal::Unknown).count();
    if unknown_count > 4 {
        return Err(WorldError::InvalidProgram(format!(
            "too many unknown slots ({unknown_count} > 4) for exact expansion"
        )));
    }
    let mut worlds = vec![Vec::with_capacity(obs.len())];
    for &o in obs {
        if let Some(s) = o.to_state() {
            for w in &mut worlds {
                w.push(s);
            }
        } else {
            let mut next = Vec::with_capacity(worlds.len() * StateVal::ALL.len());
            for w in &worlds {
                for &s in &StateVal::ALL {
                    let mut cloned = w.clone();
                    cloned.push(s);
                    next.push(cloned);
                }
            }
            worlds = next;
        }
    }
    Ok(worlds)
}

/// Evaluate a relational query (`handle` holds `sym`) over all consistent candidate final states.
pub fn eval_relational_query(
    candidates: &[Vec<StateVal>],
    handle: u8,
    sym: u8,
) -> Result<TriState, WorldError> {
    if candidates.is_empty() {
        return Ok(TriState::Unknown);
    }
    let target = StateVal::from_u8(sym)?;
    let mut seen_true = false;
    let mut seen_false = false;
    for w in candidates {
        let val = *w.get(handle as usize).ok_or(WorldError::InvalidOperand {
            op: "QUERY",
            a: handle,
            b: None,
            n_containers: w.len(),
        })?;
        if val == target {
            seen_true = true;
        } else {
            seen_false = true;
        }
        if seen_true && seen_false {
            return Ok(TriState::Unknown);
        }
    }
    if seen_true {
        Ok(TriState::Entailed)
    } else {
        Ok(TriState::Contradicted)
    }
}

/// Evaluate a relational query directly against a partially observed state (`Unknown` stays distinct from `Empty`).
pub fn eval_relational_obs(obs: &[ObsVal], handle: u8, sym: u8) -> Result<TriState, WorldError> {
    let target = StateVal::from_u8(sym)?;
    let observed = *obs.get(handle as usize).ok_or(WorldError::InvalidOperand {
        op: "QUERY_OBS",
        a: handle,
        b: None,
        n_containers: obs.len(),
    })?;
    match observed {
        ObsVal::Unknown => Ok(TriState::Unknown),
        _ if observed.as_i8() == target.as_u8() as i8 => Ok(TriState::Entailed),
        _ => Ok(TriState::Contradicted),
    }
}

pub fn states_to_bytes(states: &[StateVal]) -> Vec<u8> {
    states.iter().map(|s| s.as_u8()).collect()
}

pub fn bytes_to_states(bytes: &[u8]) -> Result<Vec<StateVal>, WorldError> {
    bytes.iter().map(|&b| StateVal::from_u8(b)).collect()
}

pub fn obs_to_i8(obs: &[ObsVal]) -> Vec<i8> {
    obs.iter().map(|o| o.as_i8()).collect()
}

pub fn i8_to_obs(bytes: &[i8]) -> Result<Vec<ObsVal>, WorldError> {
    bytes.iter().map(|&b| ObsVal::from_i8(b)).collect()
}

/// Authority classification for support events (`WORLD-AND-EPISODE-SCHEMA.md`).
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

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContinuityTriplet {
    pub group_id: String,
    pub phase_a_prompt: String,
    pub phase_b_prompt: String,
    pub phase_c_prompt: String,
    pub expected_c_after_restore: Vec<u8>,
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
    pub support_events: Vec<SupportEvent>,
    #[serde(default)]
    pub feedback_events: Vec<FeedbackEvent>,
    pub query: QueryItem,
    #[serde(default)]
    pub continuity_triplet: Option<ContinuityTriplet>,
    pub evaluator_only: EvaluatorOnly,
}
