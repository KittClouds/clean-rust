use crate::capsule::{
    atomic_restore, serialize_capsule, AuthoritySection, CapsuleError, CapsuleHeaderMeta,
    REQUIRED_GENERATION_AUTHORITY, VERIFICATION_SCOPE_RESEARCH_HOLD,
};
use crate::lang::{parse_prompt, ParsedPrompt};
use crate::world::{
    bytes_to_states, eval_relational_query, execute_ast_with_mapping, expand_partial_obs,
    i8_to_obs, obs_to_i8, states_to_bytes, ContainerMeta, Episode, FormalOp, InstructionAst,
    ObsVal, PrimKind, QueryItem, QueryKind, SourceAuthority, StateVal, SupportEvent, TriState,
    VerbProgram, WorldError,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt;

pub const CAPSULE_SCHEMA_ID: &str = "alpine_ettin.ae01.exact_s0/1";

/// Deterministic enumeration of all 4! = 24 bijections into {Copy, Move, Swap, Clear}.
pub const PERM_24: [[PrimKind; 4]; 24] = {
    const P: [PrimKind; 4] = [PrimKind::Copy, PrimKind::Move, PrimKind::Swap, PrimKind::Clear];
    let mut out = [[PrimKind::Copy; 4]; 24];
    let mut idx = 0;
    let mut a = 0;
    while a < 4 {
        let mut b = 0;
        while b < 4 {
            if b != a {
                let mut c = 0;
                while c < 4 {
                    if c != a && c != b {
                        let mut d = 0;
                        while d < 4 {
                            if d != a && d != b && d != c {
                                out[idx] = [P[a], P[b], P[c], P[d]];
                                idx += 1;
                            }
                            d += 1;
                        }
                    }
                    c += 1;
                }
            }
            b += 1;
        }
        a += 1;
    }
    out
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SupportStatus {
    Identifiable,
    PartialSupport,
    AmbiguousSupport,
    NoSupport,
    ConflictingSupport,
}

/// Exact 24-bit version space over all 4! bijections of 4 nonce verbs to {Copy, Move, Swap, Clear},
/// paired with an exact Bayesian log-likelihood posterior under declared flip noise `eps_noise`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct L0VersionSpace {
    pub verbs: Vec<String>,
    pub mask: u32,
    pub log_likelihoods: Vec<f64>,
    pub eps_noise: f64,
    pub informative_lawful_count: usize,
    pub noisy_count: usize,
    pub arity_incompatible_mask: u32,
}

impl L0VersionSpace {
    pub fn new(verbs: Vec<String>, eps_noise: f64) -> Self {
        Self {
            verbs,
            mask: (1u32 << 24) - 1,
            log_likelihoods: vec![0.0; 24],
            eps_noise: eps_noise.clamp(0.0, 0.49),
            informative_lawful_count: 0,
            noisy_count: 0,
            arity_incompatible_mask: (1u32 << 24) - 1,
        }
    }

    pub fn bijection_mapping(&self, perm_idx: usize) -> HashMap<String, VerbProgram> {
        let perm = PERM_24[perm_idx];
        let mut map = HashMap::new();
        for (i, v) in self.verbs.iter().take(4).enumerate() {
            map.insert(v.clone(), VerbProgram::primitive(perm[i]));
        }
        map
    }

    /// Update exact 24-bit mask with a lawful observation.
    pub fn update_lawful(
        &mut self,
        ast_candidates: &[InstructionAst],
        initial_obs: &[ObsVal],
        final_obs: &[ObsVal],
    ) -> Result<(), WorldError> {
        if self.verbs.len() > 4 {
            return Ok(());
        }
        let init_worlds = expand_partial_obs(initial_obs)?;
        self.informative_lawful_count += 1;
        for perm_idx in 0..24 {
            if ((self.mask >> perm_idx) & 1) == 0 {
                continue;
            }
            let mapping = self.bijection_mapping(perm_idx);
            let mut consistent = false;
            'outer: for ast in ast_candidates {
                if !ast_arities_match_mapping(ast, &mapping) {
                    continue;
                }
                for w in &init_worlds {
                    if let Ok(out) = execute_ast_with_mapping(w, ast, &mapping) {
                        if obs_matches_state(final_obs, &out) {
                            consistent = true;
                            break 'outer;
                        }
                    }
                }
            }
            if !consistent {
                self.mask &= !(1u32 << perm_idx);
                self.log_likelihoods[perm_idx] = 0.0;
            }
        }
        Ok(())
    }

    /// Update Bayesian log-likelihoods under declared per-slot flip noise `eps_noise`.
    pub fn update_noisy(
        &mut self,
        ast_candidates: &[InstructionAst],
        initial_obs: &[ObsVal],
        final_obs: &[ObsVal],
    ) -> Result<(), WorldError> {
        if self.verbs.len() > 4 {
            return Ok(());
        }
        let eps = if self.eps_noise > 0.0 {
            self.eps_noise
        } else {
            0.10
        };
        let init_worlds = expand_partial_obs(initial_obs)?;
        self.noisy_count += 1;

        for perm_idx in 0..24 {
            if ((self.arity_incompatible_mask >> perm_idx) & 1) == 0 {
                continue;
            }
            let mapping = self.bijection_mapping(perm_idx);
            let mut best_ll = f64::NEG_INFINITY;
            let mut arity_ok = false;

            for ast in ast_candidates {
                if !ast_arities_match_mapping(ast, &mapping) {
                    continue;
                }
                arity_ok = true;
                for w in &init_worlds {
                    if let Ok(out) = execute_ast_with_mapping(w, ast, &mapping) {
                        let mut ll = 0.0f64;
                        for (c, &obs) in final_obs.iter().enumerate() {
                            if obs == ObsVal::Unknown {
                                continue;
                            }
                            if obs.matches(out[c]) {
                                ll += (1.0 - eps).ln();
                            } else {
                                ll += (eps / 6.0).ln();
                            }
                        }
                        if ll > best_ll {
                            best_ll = ll;
                        }
                    }
                }
            }
            if !arity_ok {
                self.arity_incompatible_mask &= !(1u32 << perm_idx);
                self.log_likelihoods[perm_idx] = 0.0;
            } else if best_ll.is_finite() {
                self.log_likelihoods[perm_idx] += best_ll;
            }
        }
        Ok(())
    }

    pub fn consistent_count(&self) -> usize {
        self.mask.count_ones() as usize
    }

    pub fn status(&self) -> SupportStatus {
        if self.noisy_count > 0 {
            let p = self.posterior();
            let max_p = p.iter().copied().fold(0.0f64, f64::max);
            if max_p == 0.0 {
                return SupportStatus::ConflictingSupport;
            }
            let near_max = p.iter().filter(|&&x| x >= max_p * 0.999).count();
            return if near_max == 1 && max_p > 0.5 {
                SupportStatus::Identifiable
            } else {
                SupportStatus::PartialSupport
            };
        }
        match self.consistent_count() {
            0 => SupportStatus::ConflictingSupport,
            1 => SupportStatus::Identifiable,
            24 if self.informative_lawful_count == 0 => SupportStatus::NoSupport,
            24 => SupportStatus::AmbiguousSupport,
            _ => SupportStatus::PartialSupport,
        }
    }

    /// Normalized 24-way Bayesian posterior over permutations.
    pub fn posterior(&self) -> [f64; 24] {
        let mut probs = [0.0f64; 24];
        let active_mask = if self.noisy_count > 0 {
            self.mask & self.arity_incompatible_mask
        } else {
            self.mask
        };
        let mut max_ll = f64::NEG_INFINITY;
        for i in 0..24 {
            if ((active_mask >> i) & 1) == 1 && self.log_likelihoods[i].is_finite() {
                if self.log_likelihoods[i] > max_ll {
                    max_ll = self.log_likelihoods[i];
                }
            }
        }
        if !max_ll.is_finite() {
            return probs;
        }
        let mut sum = 0.0f64;
        for i in 0..24 {
            if ((active_mask >> i) & 1) == 1 && self.log_likelihoods[i].is_finite() {
                let w = (self.log_likelihoods[i] - max_ll).exp();
                probs[i] = w;
                sum += w;
            }
        }
        if sum > 0.0 {
            for p in &mut probs {
                *p /= sum;
            }
        }
        probs
    }
}

fn ast_arities_match_mapping(ast: &InstructionAst, mapping: &HashMap<String, VerbProgram>) -> bool {
    for cl in &ast.clauses {
        if let Some(p) = mapping.get(&cl.action.verb) {
            if cl.action.args.len() != p.arity as usize {
                return false;
            }
        } else {
            return false;
        }
        if let Some(alt) = &cl.otherwise {
            if let Some(p) = mapping.get(&alt.verb) {
                if alt.args.len() != p.arity as usize {
                    return false;
                }
            } else {
                return false;
            }
        }
    }
    true
}

pub fn obs_matches_state(obs: &[ObsVal], state: &[StateVal]) -> bool {
    if obs.len() != state.len() {
        return false;
    }
    obs.iter().zip(state.iter()).all(|(o, s)| o.matches(*s))
}

/// Canonical multi-world probes for exact denotational equivalence quotienting over `1..=4` formal slots.
pub fn denotation_hash(prog: &VerbProgram) -> u64 {
    const PROBES: [[u8; 4]; 4] = [
        [1, 2, 3, 4], // All distinct non-empty: uniquely determines slot-origin routing!
        [0, 1, 2, 3],
        [2, 0, 1, 3],
        [1, 1, 2, 0],
    ];
    let k = prog.arity as usize;
    let args: Vec<u8> = (0..prog.arity).collect();
    let mut hash: u64 = 0xcbf29ce484222325;
    let fnv_mix = |h: &mut u64, byte: u8| {
        *h ^= byte as u64;
        *h = h.wrapping_mul(0x100000001b3);
    };
    fnv_mix(&mut hash, prog.arity);
    for probe in &PROBES {
        let mut state: Vec<StateVal> = probe[..k]
            .iter()
            .map(|&b| StateVal::from_u8(b).unwrap())
            .collect();
        let ops: Vec<_> = prog
            .ops
            .iter()
            .map(|f| f.instantiate(&args).unwrap())
            .collect();
        crate::world::apply_prim_ops_atomic(&mut state, &ops).unwrap();
        for s in state {
            fnv_mix(&mut hash, s.as_u8());
        }
    }
    hash
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EnumeratorSummary {
    pub arity: u8,
    pub max_len: usize,
    pub search_cap: usize,
    pub candidates_examined: usize,
    pub distinct_denotations: usize,
    pub consistent_hypotheses: usize,
    pub unresolved_budget_hit: bool,
    pub underidentified: bool,
}

#[derive(Debug, Clone)]
pub struct EnumeratedDenotation {
    pub hash: u64,
    pub canonical_program: VerbProgram,
}

/// Bounded program enumerator modulo denotational equivalence over canonical multi-world probes.
pub struct ExactProgramEnumerator;

impl ExactProgramEnumerator {
    pub fn canonical_ops(arity: u8) -> Vec<FormalOp> {
        let mut ops = Vec::new();
        for a in 0..arity {
            ops.push(FormalOp::Clear(a));
        }
        for a in 0..arity {
            for b in 0..arity {
                if a != b {
                    ops.push(FormalOp::Copy(a, b));
                }
            }
        }
        for a in 0..arity {
            for b in 0..arity {
                if a != b {
                    ops.push(FormalOp::Move(a, b));
                }
            }
        }
        for a in 0..arity {
            for b in (a + 1)..arity {
                ops.push(FormalOp::Swap(a, b));
            }
        }
        ops
    }

    /// Enumerate distinct denotational classes up to `max_len` (1..=8), enforcing `search_cap`.
    pub fn enumerate(
        arity: u8,
        max_len: usize,
        search_cap: usize,
    ) -> (Vec<EnumeratedDenotation>, EnumeratorSummary) {
        let clamped_len = max_len.clamp(1, 8);
        let single_ops = Self::canonical_ops(arity);
        let mut seen: HashMap<u64, VerbProgram> = HashMap::new();
        let mut frontier: Vec<VerbProgram> = Vec::new();
        let mut candidates_examined = 0usize;
        let mut unresolved_budget_hit = false;

        'bfs: for depth in 1..=clamped_len {
            let mut next_frontier = Vec::new();
            if depth == 1 {
                for &op in &single_ops {
                    if candidates_examined >= search_cap {
                        unresolved_budget_hit = true;
                        break 'bfs;
                    }
                    candidates_examined += 1;
                    let prog = VerbProgram {
                        arity,
                        ops: vec![op],
                    };
                    let h = denotation_hash(&prog);
                    if !seen.contains_key(&h) {
                        seen.insert(h, prog.clone());
                        next_frontier.push(prog);
                    }
                }
            } else {
                for prefix in &frontier {
                    for &op in &single_ops {
                        if candidates_examined >= search_cap {
                            unresolved_budget_hit = true;
                            break 'bfs;
                        }
                        candidates_examined += 1;
                        let mut ops = prefix.ops.clone();
                        ops.push(op);
                        let prog = VerbProgram { arity, ops };
                        let h = denotation_hash(&prog);
                        if !seen.contains_key(&h) {
                            seen.insert(h, prog.clone());
                            next_frontier.push(prog);
                        }
                    }
                }
            }
            frontier = next_frontier;
            if frontier.is_empty() {
                break;
            }
        }

        let mut classes: Vec<EnumeratedDenotation> = seen
            .into_iter()
            .map(|(hash, canonical_program)| EnumeratedDenotation {
                hash,
                canonical_program,
            })
            .collect();
        classes.sort_by_key(|d| (d.canonical_program.ops.len(), d.hash));

        let distinct_denotations = classes.len();
        let summary = EnumeratorSummary {
            arity,
            max_len: clamped_len,
            search_cap,
            candidates_examined,
            distinct_denotations,
            consistent_hypotheses: distinct_denotations,
            unresolved_budget_hit,
            underidentified: distinct_denotations > 1,
        };
        (classes, summary)
    }

    /// Filter enumerated denotation classes against multi-world `(initial_obs, final_obs)` support for a single target verb.
    pub fn filter_single_verb(
        verb: &str,
        arity: u8,
        max_len: usize,
        search_cap: usize,
        examples: &[(Vec<ObsVal>, Vec<ObsVal>, Vec<u8>)],
    ) -> Result<(Vec<VerbProgram>, EnumeratorSummary), WorldError> {
        let (classes, mut summary) = Self::enumerate(arity, max_len, search_cap);
        let mut consistent = Vec::new();
        for cls in classes {
            let mut map = HashMap::new();
            map.insert(verb.to_string(), cls.canonical_program.clone());
            let mut ok = true;
            for (init_obs, fin_obs, args) in examples {
                let worlds = expand_partial_obs(init_obs)?;
                let ast = InstructionAst {
                    clauses: vec![crate::world::Clause {
                        condition: crate::world::Condition::Always,
                        action: crate::world::ActionCall {
                            verb: verb.to_string(),
                            args: args.clone(),
                            negated: false,
                        },
                        otherwise: None,
                    }],
                };
                let mut matched = false;
                for w in &worlds {
                    if let Ok(out) = execute_ast_with_mapping(w, &ast, &map) {
                        if obs_matches_state(fin_obs, &out) {
                            matched = true;
                            break;
                        }
                    }
                }
                if !matched {
                    ok = false;
                    break;
                }
            }
            if ok {
                consistent.push(cls.canonical_program);
            }
        }
        summary.consistent_hypotheses = consistent.len();
        summary.underidentified = consistent.len() != 1;
        Ok((consistent, summary))
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct S0Config {
    pub max_composite_len: usize,
    pub search_cap: usize,
    pub eps_noise: f64,
    pub allow_composite_search: bool,
}

impl Default for S0Config {
    fn default() -> Self {
        Self {
            max_composite_len: 4,
            search_cap: 50_000,
            eps_noise: 0.0,
            allow_composite_search: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AcquireOutcome {
    ConsumedImmediate,
    QueuedPendingFeedback,
    IgnoredAuthority(SourceAuthority),
    ReplayIgnored,
    ReplayConflict,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum S0Error {
    World(WorldError),
    Parse(String),
    MissingContext,
    UnknownPendingEvent(String),
    Capsule(CapsuleError),
}

impl fmt::Display for S0Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            S0Error::World(e) => write!(f, "world error: {e}"),
            S0Error::Parse(e) => write!(f, "parse error: {e}"),
            S0Error::MissingContext => write!(f, "episode context not observed"),
            S0Error::UnknownPendingEvent(id) => write!(f, "unknown pending event: {id}"),
            S0Error::Capsule(e) => write!(f, "capsule error: {e}"),
        }
    }
}

impl std::error::Error for S0Error {}

impl From<WorldError> for S0Error {
    fn from(v: WorldError) -> Self {
        S0Error::World(v)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct AcquiredObservation {
    event_id: String,
    ast_candidates: Vec<InstructionAst>,
    initial_obs: Vec<ObsVal>,
    final_obs: Vec<ObsVal>,
    is_noisy: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PendingFeedbackItem {
    event_id: String,
    ast_candidates: Vec<InstructionAst>,
    initial_obs: Vec<ObsVal>,
    is_noisy: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct S0Prediction {
    pub world_distribution: Vec<(Vec<u8>, f64)>,
    pub expected_world_states: Vec<Vec<u8>>,
    pub relational_probs: Option<[f64; 2]>,
    pub relational_label: Option<TriState>,
    pub abstained: bool,
    pub underidentified: bool,
    pub candidates_examined: usize,
    pub distinct_denotations: usize,
    pub consistent_hypotheses: usize,
    pub unresolved_budget_hit: bool,
    pub is_ambiguous_query: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct S0StateInspection {
    pub support_status: SupportStatus,
    pub l0_mask: u32,
    pub l0_consistent_count: usize,
    pub l0_posterior: [f64; 24],
    pub pending_feedback_len: usize,
    pub consumed_events_len: usize,
    pub lawful_observations_len: usize,
    pub noisy_observations_len: usize,
    pub replay_ignored_count: usize,
    pub replay_conflict_count: usize,
    pub continuation_cursor: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct MachineExecState {
    containers_meta: Vec<ContainerMeta>,
    nonce_verbs: Vec<String>,
    l0_vs: Option<L0VersionSpace>,
    lawful_observations: Vec<AcquiredObservation>,
    noisy_observations: Vec<AcquiredObservation>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct MachineDevState {
    pending_feedback: Vec<PendingFeedbackItem>,
    continuation_cursor: usize,
    event_consumption_ledger: BTreeMap<String, String>,
    replay_ignored_count: usize,
    replay_conflict_count: usize,
}

/// Stateful exact S0 specimen supporting full lifecycle:
/// `instantiate -> observe -> acquire -> execute -> inspect_state -> fork -> extract_capsule -> restore_capsule -> resume_acquisition -> reset_episode`.
#[derive(Debug, Clone)]
pub struct ExactS0Machine {
    pub config: S0Config,
    pub parent_gen: String,
    exec_state: MachineExecState,
    dev_state: MachineDevState,
}

impl ExactS0Machine {
    pub fn instantiate(config: S0Config) -> Self {
        Self {
            config,
            parent_gen: "gen0".to_string(),
            exec_state: MachineExecState {
                containers_meta: Vec::new(),
                nonce_verbs: Vec::new(),
                l0_vs: None,
                lawful_observations: Vec::new(),
                noisy_observations: Vec::new(),
            },
            dev_state: MachineDevState {
                pending_feedback: Vec::new(),
                continuation_cursor: 0,
                event_consumption_ledger: BTreeMap::new(),
                replay_ignored_count: 0,
                replay_conflict_count: 0,
            },
        }
    }

    pub fn observe(&mut self, containers: Vec<ContainerMeta>, nonce_verbs: Vec<String>) {
        self.observe_with_noise(containers, nonce_verbs, self.config.eps_noise);
    }

    pub fn observe_with_noise(
        &mut self,
        containers: Vec<ContainerMeta>,
        nonce_verbs: Vec<String>,
        eps_noise: f64,
    ) {
        self.reset_episode();
        self.exec_state.containers_meta = containers;
        self.exec_state.nonce_verbs = nonce_verbs.clone();
        self.exec_state.l0_vs = Some(L0VersionSpace::new(nonce_verbs, eps_noise));
    }

    pub fn reset_episode(&mut self) {
        self.exec_state = MachineExecState {
            containers_meta: Vec::new(),
            nonce_verbs: Vec::new(),
            l0_vs: None,
            lawful_observations: Vec::new(),
            noisy_observations: Vec::new(),
        };
        self.dev_state = MachineDevState {
            pending_feedback: Vec::new(),
            continuation_cursor: 0,
            event_consumption_ledger: BTreeMap::new(),
            replay_ignored_count: 0,
            replay_conflict_count: 0,
        };
    }

    pub fn fork(&self) -> Self {
        self.clone()
    }

    fn event_payload_hash(event: &SupportEvent) -> String {
        #[derive(Serialize)]
        struct CanonicalPayload<'a> {
            seq_idx: usize,
            source_authority: SourceAuthority,
            prompt_text: &'a str,
            initial_obs: &'a [i8],
            final_obs: &'a Option<Vec<i8>>,
            feedback_delay: u8,
        }
        let payload = CanonicalPayload {
            seq_idx: event.seq_idx,
            source_authority: event.source_authority,
            prompt_text: &event.prompt_text,
            initial_obs: &event.initial_obs,
            final_obs: &event.final_obs,
            feedback_delay: event.feedback_delay,
        };
        let bytes = serde_json::to_vec(&payload).unwrap();
        let digest: [u8; 32] = Sha256::digest(&bytes).into();
        crate::capsule::hex_encode(&digest)
    }

    pub fn acquire(&mut self, event: &SupportEvent) -> Result<AcquireOutcome, S0Error> {
        if self.exec_state.l0_vs.is_none() {
            return Err(S0Error::MissingContext);
        }
        let phash = Self::event_payload_hash(event);
        if let Some(prev) = self.dev_state.event_consumption_ledger.get(&event.event_id) {
            if prev == &phash {
                self.dev_state.replay_ignored_count += 1;
                return Ok(AcquireOutcome::ReplayIgnored);
            } else {
                self.dev_state.replay_conflict_count += 1;
                return Ok(AcquireOutcome::ReplayConflict);
            }
        }

        // Ignore non-authoritative sources (Withheld, Sham) without updating version space.
        if matches!(
            event.source_authority,
            SourceAuthority::Withheld | SourceAuthority::Sham
        ) {
            self.dev_state
                .event_consumption_ledger
                .insert(event.event_id.clone(), phash);
            self.dev_state.continuation_cursor += 1;
            return Ok(AcquireOutcome::IgnoredAuthority(event.source_authority));
        }

        // Strictly parse raw prompt_text without touching parsed_hint_* or evaluator_only!
        let parsed = parse_prompt(
            &event.prompt_text,
            &self.exec_state.containers_meta,
            &self.exec_state.nonce_verbs,
        )
        .map_err(|e| S0Error::Parse(e.0))?;
        let init_obs = i8_to_obs(&event.initial_obs)?;
        let is_noisy = event.source_authority == SourceAuthority::NoisyObs;

        self.dev_state
            .event_consumption_ledger
            .insert(event.event_id.clone(), phash);
        self.dev_state.continuation_cursor += 1;

        if let Some(fin_i8) = &event.final_obs {
            let fin_obs = i8_to_obs(fin_i8)?;
            self.apply_observation(
                event.event_id.clone(),
                parsed.ast_candidates,
                init_obs,
                fin_obs,
                is_noisy,
            )?;
            Ok(AcquireOutcome::ConsumedImmediate)
        } else {
            self.dev_state.pending_feedback.push(PendingFeedbackItem {
                event_id: event.event_id.clone(),
                ast_candidates: parsed.ast_candidates,
                initial_obs: init_obs,
                is_noisy,
            });
            Ok(AcquireOutcome::QueuedPendingFeedback)
        }
    }

    pub fn resume_acquisition(&mut self, event: &SupportEvent) -> Result<AcquireOutcome, S0Error> {
        self.acquire(event)
    }

    pub fn deliver_feedback(&mut self, event_id: &str, final_obs: Vec<i8>) -> Result<(), S0Error> {
        let pos = self
            .dev_state
            .pending_feedback
            .iter()
            .position(|p| p.event_id == event_id)
            .ok_or_else(|| S0Error::UnknownPendingEvent(event_id.to_string()))?;
        let item = self.dev_state.pending_feedback.remove(pos);
        let fin_obs = i8_to_obs(&final_obs)?;
        self.apply_observation(
            item.event_id,
            item.ast_candidates,
            item.initial_obs,
            fin_obs,
            item.is_noisy,
        )?;
        Ok(())
    }

    fn apply_observation(
        &mut self,
        event_id: String,
        ast_candidates: Vec<InstructionAst>,
        initial_obs: Vec<ObsVal>,
        final_obs: Vec<ObsVal>,
        is_noisy: bool,
    ) -> Result<(), S0Error> {
        let l0 = self.exec_state.l0_vs.as_mut().ok_or(S0Error::MissingContext)?;
        if is_noisy {
            l0.update_noisy(&ast_candidates, &initial_obs, &final_obs)?;
            self.exec_state.noisy_observations.push(AcquiredObservation {
                event_id,
                ast_candidates,
                initial_obs,
                final_obs,
                is_noisy: true,
            });
        } else {
            l0.update_lawful(&ast_candidates, &initial_obs, &final_obs)?;
            self.exec_state.lawful_observations.push(AcquiredObservation {
                event_id,
                ast_candidates,
                initial_obs,
                final_obs,
                is_noisy: false,
            });
        }
        Ok(())
    }

    pub fn inspect_state(&self) -> S0StateInspection {
        let (status, mask, count, posterior) = if let Some(l0) = &self.exec_state.l0_vs {
            (l0.status(), l0.mask, l0.consistent_count(), l0.posterior())
        } else {
            (SupportStatus::NoSupport, 0, 0, [0.0; 24])
        };
        S0StateInspection {
            support_status: status,
            l0_mask: mask,
            l0_consistent_count: count,
            l0_posterior: posterior,
            pending_feedback_len: self.dev_state.pending_feedback.len(),
            consumed_events_len: self.dev_state.event_consumption_ledger.len(),
            lawful_observations_len: self.exec_state.lawful_observations.len(),
            noisy_observations_len: self.exec_state.noisy_observations.len(),
            replay_ignored_count: self.dev_state.replay_ignored_count,
            replay_conflict_count: self.dev_state.replay_conflict_count,
            continuation_cursor: self.dev_state.continuation_cursor,
        }
    }

    pub fn extract_capsule(
        &self,
        hmac_key: &[u8; 32],
        capability_id: &str,
        parent_gen: &str,
        manifest_id: &str,
    ) -> Result<Vec<u8>, CapsuleError> {
        let header = CapsuleHeaderMeta {
            capability_id: capability_id.to_string(),
            parent_gen: parent_gen.to_string(),
            schema_id: CAPSULE_SCHEMA_ID.to_string(),
            exec_op: "exact_s0_exec_v1".to_string(),
            upd_op: "exact_s0_upd_v1".to_string(),
            manifest_id: manifest_id.to_string(),
            verification_scope: VERIFICATION_SCOPE_RESEARCH_HOLD,
        };
        let execution = serde_json::json!({
            "config": self.config,
            "exec_state": self.exec_state,
            "learned_params": [1.0f32, 0.0f32],
        });
        let development = serde_json::to_value(&self.dev_state).map_err(|e| {
            CapsuleError::InvalidJson {
                section: "DEVELOPMENT",
                err: e.to_string(),
            }
        })?;
        let authority = AuthoritySection {
            evidence_manifest_identity: manifest_id.to_string(),
            permitted_operation_contract: "RESEARCH_EXEC_AND_DEV_ONLY".to_string(),
            expected_parent_gen: parent_gen.to_string(),
            generation_authority: REQUIRED_GENERATION_AUTHORITY.to_string(),
            state_only_verified: true,
        };
        serialize_capsule(&header, &execution, &development, &authority, hmac_key)
    }

    pub fn restore_capsule(
        &mut self,
        bytes: &[u8],
        hmac_key: &[u8; 32],
        expected_parent_gen: &str,
    ) -> Result<(), CapsuleError> {
        atomic_restore(
            self,
            bytes,
            hmac_key,
            expected_parent_gen,
            CAPSULE_SCHEMA_ID,
            |machine, verified| {
                let cfg_val = verified.execution.get("config").ok_or_else(|| {
                    CapsuleError::InvalidJson {
                        section: "EXECUTION",
                        err: "missing config".into(),
                    }
                })?;
                let exec_val = verified.execution.get("exec_state").ok_or_else(|| {
                    CapsuleError::InvalidJson {
                        section: "EXECUTION",
                        err: "missing exec_state".into(),
                    }
                })?;
                let new_cfg: S0Config =
                    serde_json::from_value(cfg_val.clone()).map_err(|e| CapsuleError::InvalidJson {
                        section: "EXECUTION",
                        err: e.to_string(),
                    })?;
                let new_exec: MachineExecState =
                    serde_json::from_value(exec_val.clone()).map_err(|e| CapsuleError::InvalidJson {
                        section: "EXECUTION",
                        err: e.to_string(),
                    })?;
                let new_dev: MachineDevState = serde_json::from_value(verified.development.clone())
                    .map_err(|e| CapsuleError::InvalidJson {
                        section: "DEVELOPMENT",
                        err: e.to_string(),
                    })?;

                machine.config = new_cfg;
                machine.parent_gen = verified.header.parent_gen.clone();
                machine.exec_state = new_exec;
                machine.dev_state = new_dev;
                Ok(())
            },
        )?;
        Ok(())
    }

    fn collect_observed_arities(&self, parsed_query: &ParsedPrompt) -> HashMap<String, usize> {
        let mut arities = HashMap::new();
        let mut scan_ast = |ast: &InstructionAst| {
            for cl in &ast.clauses {
                arities.entry(cl.action.verb.clone()).or_insert(cl.action.args.len());
                if let Some(alt) = &cl.otherwise {
                    arities.entry(alt.verb.clone()).or_insert(alt.args.len());
                }
            }
        };
        for obs in &self.exec_state.lawful_observations {
            for ast in &obs.ast_candidates {
                scan_ast(ast);
            }
        }
        for obs in &self.exec_state.noisy_observations {
            for ast in &obs.ast_candidates {
                scan_ast(ast);
            }
        }
        for ast in &parsed_query.ast_candidates {
            scan_ast(ast);
        }
        arities
    }

    fn observation_satisfied(
        obs: &AcquiredObservation,
        mapping: &HashMap<String, VerbProgram>,
    ) -> Result<bool, WorldError> {
        let init_worlds = expand_partial_obs(&obs.initial_obs)?;
        for ast in &obs.ast_candidates {
            if !ast_arities_match_mapping(ast, mapping) {
                continue;
            }
            for w in &init_worlds {
                if let Ok(out) = execute_ast_with_mapping(w, ast, mapping) {
                    if obs_matches_state(&obs.final_obs, &out) {
                        return Ok(true);
                    }
                }
            }
        }
        Ok(false)
    }

    fn resolve_hypotheses(
        &self,
        parsed_query: &ParsedPrompt,
    ) -> Result<(Vec<(HashMap<String, VerbProgram>, f64)>, usize, usize, bool), S0Error> {
        let l0 = self.exec_state.l0_vs.as_ref().ok_or(S0Error::MissingContext)?;
        let observed_arities = self.collect_observed_arities(parsed_query);
        let max_arity = observed_arities.values().copied().max().unwrap_or(0);

        // Fast path: L0 / L2 primitive space when all verbs have arity <= 2 and L0 version space has support.
        let need_composite = max_arity >= 3
            || (l0.consistent_count() == 0
                && self.exec_state.noisy_observations.is_empty()
                && self.config.allow_composite_search);

        if !need_composite {
            if !self.exec_state.noisy_observations.is_empty() {
                let post = l0.posterior();
                let mut hyps = Vec::new();
                for (idx, &p) in post.iter().enumerate() {
                    if p > 1e-12 {
                        hyps.push((l0.bijection_mapping(idx), p));
                    }
                }
                return Ok((hyps, 24, 24, false));
            }
            let mask = l0.mask;
            let count = mask.count_ones() as usize;
            let mut hyps = Vec::with_capacity(count);
            let w = if count > 0 { 1.0 / (count as f64) } else { 0.0 };
            for idx in 0..24 {
                if ((mask >> idx) & 1) == 1 {
                    hyps.push((l0.bijection_mapping(idx), w));
                }
            }
            return Ok((hyps, 24, 24, false));
        }

        // Composite search path via ExactProgramEnumerator.
        let mut composite_candidates: Vec<(String, u8)> = observed_arities
            .iter()
            .filter(|(_, &a)| a >= 3)
            .map(|(v, &a)| (v.clone(), a as u8))
            .collect();
        composite_candidates.sort_by(|a, b| a.0.cmp(&b.0));

        if composite_candidates.is_empty() {
            // Try each arity-2 verb observed as potential composite.
            for (v, &a) in &observed_arities {
                if a == 2 {
                    composite_candidates.push((v.clone(), 2));
                }
            }
            composite_candidates.sort_by(|a, b| a.0.cmp(&b.0));
        }

        let mut total_examined = 0usize;
        let mut total_distinct = 0usize;
        let mut budget_hit = false;
        let mut seen_mapping_sigs: HashSet<String> = HashSet::new();
        let mut out_hyps: Vec<(HashMap<String, VerbProgram>, f64)> = Vec::new();

        for (comp_verb, comp_arity) in composite_candidates {
            let (classes, summary) = ExactProgramEnumerator::enumerate(
                comp_arity,
                self.config.max_composite_len,
                self.config.search_cap.saturating_sub(total_examined),
            );
            total_examined += summary.candidates_examined;
            total_distinct += summary.distinct_denotations;
            budget_hit |= summary.unresolved_budget_hit;

            // Remaining verbs (<= 3) mapped injectively to {Copy, Move, Swap, Clear}.
            let rem_verbs: Vec<String> = self
                .exec_state
                .nonce_verbs
                .iter()
                .filter(|v| *v != &comp_verb)
                .cloned()
                .collect();

            let mut prim_assignments: Vec<HashMap<String, VerbProgram>> = Vec::new();
            if rem_verbs.is_empty() {
                prim_assignments.push(HashMap::new());
            } else {
                let mut seen_prim_sigs = HashSet::new();
                for perm in PERM_24 {
                    let mut m = HashMap::new();
                    let mut arity_ok = true;
                    let mut sig = String::new();
                    for (i, rv) in rem_verbs.iter().enumerate() {
                        let pk = perm[i];
                        if let Some(&oa) = observed_arities.get(rv) {
                            if oa != pk.arity() {
                                arity_ok = false;
                                break;
                            }
                        }
                        m.insert(rv.clone(), VerbProgram::primitive(pk));
                        sig.push_str(rv);
                        sig.push(':');
                        sig.push_str(pk.as_str());
                        sig.push(';');
                    }
                    if arity_ok && seen_prim_sigs.insert(sig) {
                        // Quick pre-filter on observations that don't reference comp_verb.
                        let mut pre_ok = true;
                        for obs in &self.exec_state.lawful_observations {
                            let touches_comp = obs.ast_candidates.iter().any(|ast| {
                                ast.clauses.iter().any(|c| {
                                    c.action.verb == comp_verb
                                        || c.otherwise
                                            .as_ref()
                                            .map(|a| a.verb == comp_verb)
                                            .unwrap_or(false)
                                })
                            });
                            if !touches_comp && !Self::observation_satisfied(obs, &m)? {
                                pre_ok = false;
                                break;
                            }
                        }
                        if pre_ok {
                            prim_assignments.push(m);
                        }
                    }
                }
            }

            for prim_map in &prim_assignments {
                for cls in &classes {
                    let mut full_map = prim_map.clone();
                    full_map.insert(comp_verb.clone(), cls.canonical_program.clone());
                    let mut all_ok = true;
                    for obs in &self.exec_state.lawful_observations {
                        if !Self::observation_satisfied(obs, &full_map)? {
                            all_ok = false;
                            break;
                        }
                    }
                    if all_ok {
                        let mut sig_parts: Vec<String> = full_map
                            .iter()
                            .map(|(k, v)| format!("{k}={:x}", denotation_hash(v)))
                            .collect();
                        sig_parts.sort();
                        let sig = sig_parts.join("|");
                        if seen_mapping_sigs.insert(sig) {
                            out_hyps.push((full_map, 1.0));
                        }
                    }
                }
            }

            if total_examined >= self.config.search_cap {
                break;
            }
        }

        if !out_hyps.is_empty() {
            let w = 1.0 / (out_hyps.len() as f64);
            for (_, prob) in &mut out_hyps {
                *prob = w;
            }
        }
        Ok((out_hyps, total_examined, total_distinct, budget_hit))
    }

    pub fn execute(&self, query: &QueryItem) -> Result<S0Prediction, S0Error> {
        if self.exec_state.l0_vs.is_none() {
            return Err(S0Error::MissingContext);
        }
        let parsed = parse_prompt(
            &query.prompt_text,
            &self.exec_state.containers_meta,
            &self.exec_state.nonce_verbs,
        )
        .map_err(|e| S0Error::Parse(e.0))?;

        let (hyps, candidates_examined, distinct_denotations, unresolved_budget_hit) =
            self.resolve_hypotheses(&parsed)?;
        let consistent_hypotheses = hyps.len();

        let query_init_obs = i8_to_obs(&query.initial_obs)?;
        let init_worlds = expand_partial_obs(&query_init_obs)?;

        let mut dist: BTreeMap<Vec<u8>, f64> = BTreeMap::new();
        for (mapping, weight) in &hyps {
            let valid_asts: Vec<&InstructionAst> = parsed
                .ast_candidates
                .iter()
                .filter(|ast| ast_arities_match_mapping(ast, mapping))
                .collect();
            if valid_asts.is_empty() || init_worlds.is_empty() {
                continue;
            }
            let per_branch = weight / ((valid_asts.len() * init_worlds.len()) as f64);
            for ast in valid_asts {
                for w in &init_worlds {
                    if let Ok(out) = execute_ast_with_mapping(w, ast, mapping) {
                        *dist.entry(states_to_bytes(&out)).or_insert(0.0) += per_branch;
                    }
                }
            }
        }

        let total_mass: f64 = dist.values().sum();
        if total_mass > 0.0 {
            for p in dist.values_mut() {
                *p /= total_mass;
            }
        }

        let expected_world_states: Vec<Vec<u8>> = dist.keys().cloned().collect();
        let world_distribution: Vec<(Vec<u8>, f64)> = dist.into_iter().collect();

        let (relational_probs, relational_label) = if query.query_kind == QueryKind::Relational {
            let rel = query.target_relation.as_ref().ok_or_else(|| {
                S0Error::Parse("RELATIONAL query missing target_relation".into())
            })?;
            let state_vecs: Vec<Vec<StateVal>> = expected_world_states
                .iter()
                .map(|b| bytes_to_states(b))
                .collect::<Result<Vec<_>, _>>()?;
            let label = eval_relational_query(&state_vecs, rel.handle, rel.sym)?;
            let p_true: f64 = world_distribution
                .iter()
                .filter(|(w, _)| w[rel.handle as usize] == rel.sym)
                .map(|(_, p)| *p)
                .sum();
            let p_false = if world_distribution.is_empty() {
                0.0
            } else {
                (1.0 - p_true).max(0.0)
            };
            (Some([p_true, p_false]), Some(label))
        } else {
            (None, None)
        };

        let is_noisy_mode = !self.exec_state.noisy_observations.is_empty();
        let max_world_prob = world_distribution
            .iter()
            .map(|(_, p)| *p)
            .fold(0.0f64, f64::max);
        let underidentified = if is_noisy_mode {
            max_world_prob < 0.5
        } else {
            expected_world_states.len() != 1 || parsed.is_ambiguous
        };
        let abstained = match query.query_kind {
            QueryKind::Execution => {
                if is_noisy_mode {
                    world_distribution.is_empty() || max_world_prob < 0.5 || unresolved_budget_hit
                } else {
                    expected_world_states.len() != 1 || unresolved_budget_hit
                }
            }
            QueryKind::Relational => {
                if is_noisy_mode {
                    let p_true = relational_probs.map(|r| r[0]).unwrap_or(0.0);
                    let p_false = relational_probs.map(|r| r[1]).unwrap_or(0.0);
                    world_distribution.is_empty()
                        || (p_true < 0.5 && p_false < 0.5)
                        || unresolved_budget_hit
                } else {
                    expected_world_states.is_empty()
                        || relational_label == Some(TriState::Unknown)
                        || unresolved_budget_hit
                }
            }
        };

        Ok(S0Prediction {
            world_distribution,
            expected_world_states,
            relational_probs,
            relational_label,
            abstained,
            underidentified,
            candidates_examined,
            distinct_denotations,
            consistent_hypotheses,
            unresolved_budget_hit,
            is_ambiguous_query: parsed.is_ambiguous,
        })
    }
}

/// Strictly non-operational evaluator ceiling helper.
/// Never invoked by `ExactS0Machine` or any operational specimen.
pub struct HiddenTruthOracle;

impl HiddenTruthOracle {
    pub fn evaluate_ground_truth(ep: &Episode) -> Result<Vec<Vec<u8>>, WorldError> {
        let mut mapping = HashMap::new();
        for (verb, def_name) in &ep.evaluator_only.hidden_mapping {
            if let Some(pk) = PrimKind::from_str(def_name) {
                mapping.insert(verb.clone(), VerbProgram::primitive(pk));
            } else if def_name == "COMPOSITE" {
                if let Some(comp) = &ep.evaluator_only.hidden_composite_def {
                    mapping.insert(verb.clone(), comp.clone());
                }
            }
        }
        let parsed = parse_prompt(&ep.query.prompt_text, &ep.containers_meta, &ep.nonce_verbs)
            .map_err(|e| WorldError::InvalidProgram(e.0))?;
        let init_obs = i8_to_obs(&ep.query.initial_obs)?;
        let init_worlds = expand_partial_obs(&init_obs)?;

        let mut set: std::collections::BTreeSet<Vec<u8>> = std::collections::BTreeSet::new();
        for ast in &parsed.ast_candidates {
            for w in &init_worlds {
                if let Ok(out) = execute_ast_with_mapping(w, ast, &mapping) {
                    set.insert(states_to_bytes(&out));
                }
            }
        }
        Ok(set.into_iter().collect())
    }

    pub fn verify_episode_labels(ep: &Episode) -> Result<bool, WorldError> {
        let mut machine = ExactS0Machine::instantiate(S0Config {
            max_composite_len: 8,
            search_cap: 100_000,
            eps_noise: ep.eps_noise,
            allow_composite_search: true,
        });
        machine.observe_with_noise(
            ep.containers_meta.clone(),
            ep.nonce_verbs.clone(),
            ep.eps_noise,
        );
        let mut delivered: HashSet<String> = HashSet::new();
        for ev in &ep.support_events {
            let _ = machine.acquire(ev);
            for fb in &ep.feedback_events {
                if fb.deliver_after_seq <= ev.seq_idx && delivered.insert(fb.event_id.clone()) {
                    let _ = machine.deliver_feedback(&fb.event_id, fb.final_obs.clone());
                }
            }
        }
        for fb in &ep.feedback_events {
            if delivered.insert(fb.event_id.clone()) {
                let _ = machine.deliver_feedback(&fb.event_id, fb.final_obs.clone());
            }
        }
        let pred = machine.execute(&ep.query).map_err(|e| match e {
            S0Error::World(w) => w,
            other => WorldError::InvalidProgram(other.to_string()),
        })?;
        Ok(pred.expected_world_states == ep.evaluator_only.expected_world_states)
    }
}

pub fn make_obs_from_u8(vals: &[u8]) -> Result<Vec<i8>, WorldError> {
    let states = bytes_to_states(vals)?;
    let obs: Vec<ObsVal> = states.into_iter().map(ObsVal::from_state).collect();
    Ok(obs_to_i8(&obs))
}
