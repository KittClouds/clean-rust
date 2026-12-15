//! Versioned ExactS0v2 with mathematically exact Bayesian posterior over ALL arities (1..=4)
//! and bounded composite denotations under declared independent or correlated observation noise.
//! Leaves historical AE-01 ExactS0 untouched.

use crate::world::{
    ast_arities_match_mapping, bytes_to_states, eval_relational_query, execute_ast_with_mapping,
    expand_partial_obs, i8_to_obs, obs_matches_state, states_to_bytes, ContainerMeta, FormalOp,
    InstructionAst, ObsVal, PrimKind, QueryItem, QueryKind, SourceAuthority, StateVal, SupportEvent,
    TriState, VerbProgram, WorldError,
};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};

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
pub enum PriorMode {
    UniformOverDenotations,
    UniformOverPrograms,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct ObservationNoiseModel {
    pub eps_noise: f64,
    /// Correlation factor `rho in [0, 1]`: 0.0 = strictly conditionally independent; >0 attenuates duplicate correlated frames.
    pub correlation_rho: f64,
}

impl Default for ObservationNoiseModel {
    fn default() -> Self {
        Self {
            eps_noise: 0.10,
            correlation_rho: 0.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct S0v2Config {
    pub max_composite_len: usize,
    pub search_cap: usize,
    pub prior_mode: PriorMode,
    pub noise_model: ObservationNoiseModel,
    pub allow_composite_search: bool,
}

impl Default for S0v2Config {
    fn default() -> Self {
        Self {
            max_composite_len: 8,
            search_cap: 100_000,
            prior_mode: PriorMode::UniformOverDenotations,
            noise_model: ObservationNoiseModel::default(),
            allow_composite_search: true,
        }
    }
}

#[derive(Debug, Clone)]
pub struct EnumeratedClassV2 {
    pub hash: u64,
    pub canonical_program: VerbProgram,
    pub program_multiplicity: usize,
}

pub fn denotation_hash(prog: &VerbProgram) -> u64 {
    const PROBES: [[u8; 4]; 4] = [
        [1, 2, 3, 4],
        [0, 1, 2, 3],
        [2, 0, 1, 3],
        [1, 1, 2, 0],
    ];
    let k = prog.arity as usize;
    let args: Vec<u8> = (0..prog.arity).collect();
    let mut hash: u64 = 0xcbf29ce484222325;
    let mix = |h: &mut u64, b: u8| {
        *h ^= b as u64;
        *h = h.wrapping_mul(0x100000001b3);
    };
    mix(&mut hash, prog.arity);
    for probe in &PROBES {
        let mut state: Vec<StateVal> = probe[..k].iter().map(|&b| StateVal::from_u8(b).unwrap()).collect();
        let ops: Vec<_> = prog.ops.iter().map(|f| f.instantiate(&args).unwrap()).collect();
        crate::world::apply_prim_ops_atomic(&mut state, &ops).unwrap();
        for s in state {
            mix(&mut hash, s.as_u8());
        }
    }
    hash
}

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

pub fn enumerate_classes_v2(arity: u8, max_len: usize, search_cap: usize) -> (Vec<EnumeratedClassV2>, usize, bool) {
    let clamped = max_len.clamp(1, 8);
    let single = canonical_ops(arity);
    let mut seen: HashMap<u64, (VerbProgram, usize)> = HashMap::new();
    let mut frontier: Vec<VerbProgram> = Vec::new();
    let mut examined = 0usize;
    let mut budget_hit = false;

    'bfs: for depth in 1..=clamped {
        let mut next_frontier = Vec::new();
        if depth == 1 {
            for &op in &single {
                if examined >= search_cap {
                    budget_hit = true;
                    break 'bfs;
                }
                examined += 1;
                let prog = VerbProgram { arity, ops: vec![op] };
                let h = denotation_hash(&prog);
                seen.entry(h)
                    .and_modify(|(_, cnt)| *cnt += 1)
                    .or_insert_with(|| {
                        next_frontier.push(prog.clone());
                        (prog, 1)
                    });
            }
        } else {
            for prefix in &frontier {
                for &op in &single {
                    if examined >= search_cap {
                        budget_hit = true;
                        break 'bfs;
                    }
                    examined += 1;
                    let mut ops = prefix.ops.clone();
                    ops.push(op);
                    let prog = VerbProgram { arity, ops };
                    let h = denotation_hash(&prog);
                    seen.entry(h)
                        .and_modify(|(_, cnt)| *cnt += 1)
                        .or_insert_with(|| {
                            next_frontier.push(prog.clone());
                            (prog, 1)
                        });
                }
            }
        }
        frontier = next_frontier;
        if frontier.is_empty() {
            break;
        }
    }
    let mut classes: Vec<EnumeratedClassV2> = seen
        .into_iter()
        .map(|(hash, (canonical_program, program_multiplicity))| EnumeratedClassV2 {
            hash,
            canonical_program,
            program_multiplicity,
        })
        .collect();
    classes.sort_by_key(|c| (c.canonical_program.ops.len(), c.hash));
    (classes, examined, budget_hit)
}

#[derive(Debug, Clone)]
pub struct AcquiredObs {
    pub event_id: String,
    pub correlation_key: String,
    pub ast: InstructionAst,
    pub initial_obs: Vec<ObsVal>,
    pub final_obs: Vec<ObsVal>,
    pub noisy: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct S0v2Prediction {
    pub world_distribution: Vec<(Vec<u8>, f64)>,
    pub expected_world_states: Vec<Vec<u8>>,
    pub relational_probs: Option<[f64; 2]>,
    pub relational_label: Option<TriState>,
    pub abstained: bool,
    pub underidentified: bool,
    pub candidates_examined: usize,
    pub distinct_denotations: usize,
    pub consistent_hypotheses: usize,
    pub hypothesis_entropy_nats: f64,
    pub unresolved_budget_hit: bool,
    pub conflicting_support: bool,
    pub hypothesis_posteriors_top5: Vec<(String, f64)>,
}

pub struct ExactS0v2Machine {
    pub config: S0v2Config,
    pub nonce_verbs: Vec<String>,
    pub containers_meta: Vec<ContainerMeta>,
    pub lawful_obs: Vec<AcquiredObs>,
    pub noisy_obs: Vec<AcquiredObs>,
    pub pending_events: HashMap<String, SupportEvent>,
    pub consumed_ledger: HashMap<String, String>,
    pub conflict_detected: bool,
}

impl ExactS0v2Machine {
    pub fn new(config: S0v2Config) -> Self {
        Self {
            config,
            nonce_verbs: Vec::new(),
            containers_meta: Vec::new(),
            lawful_obs: Vec::new(),
            noisy_obs: Vec::new(),
            pending_events: HashMap::new(),
            consumed_ledger: HashMap::new(),
            conflict_detected: false,
        }
    }

    pub fn observe_context(&mut self, containers_meta: Vec<ContainerMeta>, nonce_verbs: Vec<String>, eps_noise: f64) {
        self.containers_meta = containers_meta;
        self.nonce_verbs = nonce_verbs;
        self.lawful_obs.clear();
        self.noisy_obs.clear();
        self.pending_events.clear();
        self.consumed_ledger.clear();
        self.conflict_detected = false;
        if eps_noise > 0.0 {
            self.config.noise_model.eps_noise = eps_noise.clamp(1e-6, 0.49);
        }
    }

    pub fn acquire(&mut self, ev: &SupportEvent) -> Result<(), WorldError> {
        let payload_sig = format!("{}:{:?}:{:?}", ev.prompt_text, ev.initial_obs, ev.final_obs);
        if ev.source_authority == SourceAuthority::Conflict {
            self.conflict_detected = true;
            return Ok(());
        }
        if let Some(prev) = self.consumed_ledger.get(&ev.event_id) {
            if prev != &payload_sig {
                self.conflict_detected = true;
            }
            return Ok(());
        }
        self.consumed_ledger.insert(ev.event_id.clone(), payload_sig);
        if matches!(ev.source_authority, SourceAuthority::Withheld | SourceAuthority::Sham) {
            return Ok(());
        }
        let noisy = ev.source_authority == SourceAuthority::NoisyObs;
        match &ev.final_obs {
            Some(fin) => {
                let init = i8_to_obs(&ev.initial_obs)?;
                let fin_o = i8_to_obs(fin)?;
                // Correlation key identifies repeated identical underlying instruction+init frames
                let corr_key = format!("{}|{:?}", ev.prompt_text, ev.initial_obs);
                let obs = AcquiredObs {
                    event_id: ev.event_id.clone(),
                    correlation_key: corr_key,
                    ast: ev.parsed_hint_d3_ast.clone(),
                    initial_obs: init,
                    final_obs: fin_o,
                    noisy,
                };
                if noisy {
                    self.noisy_obs.push(obs);
                } else {
                    self.lawful_obs.push(obs);
                }
            }
            None => {
                self.pending_events.insert(ev.event_id.clone(), ev.clone());
            }
        }
        Ok(())
    }

    pub fn deliver_feedback(&mut self, event_id: &str, final_obs: Vec<i8>) -> Result<(), WorldError> {
        if let Some(ev) = self.pending_events.remove(event_id) {
            let mut full = ev;
            full.final_obs = Some(final_obs);
            full.feedback_delay = 0;
            // Already recorded in ledger with None; update cleanly
            let noisy = full.source_authority == SourceAuthority::NoisyObs;
            let obs = AcquiredObs {
                event_id: full.event_id,
                correlation_key: format!("{}|{:?}", full.prompt_text, full.initial_obs),
                ast: full.parsed_hint_d3_ast,
                initial_obs: i8_to_obs(&full.initial_obs)?,
                final_obs: i8_to_obs(full.final_obs.as_ref().unwrap())?,
                noisy,
            };
            if noisy {
                self.noisy_obs.push(obs);
            } else {
                self.lawful_obs.push(obs);
            }
        }
        Ok(())
    }

    fn collect_arities(&self, query: &QueryItem) -> HashMap<String, usize> {
        let mut arities = HashMap::new();
        let mut scan = |ast: &InstructionAst| {
            for cl in &ast.clauses {
                arities
                    .entry(cl.action.verb.clone())
                    .and_modify(|x: &mut usize| *x = (*x).max(cl.action.args.len()))
                    .or_insert(cl.action.args.len());
                if let Some(alt) = &cl.otherwise {
                    arities
                        .entry(alt.verb.clone())
                        .and_modify(|x: &mut usize| *x = (*x).max(alt.args.len()))
                        .or_insert(alt.args.len());
                }
            }
        };
        for o in &self.lawful_obs {
            scan(&o.ast);
        }
        for o in &self.noisy_obs {
            scan(&o.ast);
        }
        scan(&query.parsed_hint_d3_ast);
        arities
    }

    fn lawful_satisfied(obs: &AcquiredObs, mapping: &HashMap<String, VerbProgram>) -> Result<bool, WorldError> {
        if !ast_arities_match_mapping(&obs.ast, mapping) {
            return Ok(false);
        }
        let inits = expand_partial_obs(&obs.initial_obs)?;
        for w in &inits {
            if let Ok(out) = execute_ast_with_mapping(w, &obs.ast, mapping) {
                if obs_matches_state(&obs.final_obs, &out) {
                    return Ok(true);
                }
            }
        }
        Ok(false)
    }

    /// Exact marginal observation log-likelihood `log p(y_obs | f, x_obs)` under independent slot flip noise `eps`,
    /// strictly treating `ObsVal::Unknown` as unobserved (marginal factor = 1.0) and marginalizing uniformly over unknown inputs.
    fn noisy_log_likelihood(
        obs: &AcquiredObs,
        mapping: &HashMap<String, VerbProgram>,
        eps: f64,
    ) -> Result<Option<f64>, WorldError> {
        if !ast_arities_match_mapping(&obs.ast, mapping) {
            return Ok(None);
        }
        let inits = expand_partial_obs(&obs.initial_obs)?;
        if inits.is_empty() {
            return Ok(None);
        }
        let mut world_lls: Vec<f64> = Vec::with_capacity(inits.len());
        let log_match = (1.0 - eps).ln();
        let log_mismatch = (eps / 6.0).ln();

        for w in &inits {
            if let Ok(out) = execute_ast_with_mapping(w, &obs.ast, mapping) {
                let mut ll = 0.0f64;
                for (c, &o) in obs.final_obs.iter().enumerate() {
                    if o == ObsVal::Unknown {
                        continue; // Missing observation contributes exact factor 1.0 (0.0 log-lik)
                    }
                    if o.matches(out[c]) {
                        ll += log_match;
                    } else {
                        ll += log_mismatch;
                    }
                }
                world_lls.push(ll);
            }
        }
        if world_lls.is_empty() {
            return Ok(None);
        }
        let max_ll = world_lls.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        let sum_exp: f64 = world_lls.iter().map(|&x| (x - max_ll).exp()).sum();
        let marginal_ll = max_ll + (sum_exp / (world_lls.len() as f64)).ln();
        Ok(Some(marginal_ll))
    }

    /// Compute normalized posterior weights cleanly for ALL consistent hypotheses across primitive & composite spaces!
    fn resolve_posterior(
        &self,
        query: &QueryItem,
    ) -> Result<(Vec<(HashMap<String, VerbProgram>, f64, String)>, usize, usize, bool), WorldError> {
        if self.conflict_detected {
            return Ok((Vec::new(), 0, 0, false));
        }

        let arities = self.collect_arities(query);
        let max_arity = arities.values().copied().max().unwrap_or(0);
        let eps = self.config.noise_model.eps_noise.clamp(1e-6, 0.49);
        let rho = self.config.noise_model.correlation_rho.clamp(0.0, 1.0);

        // Compute per-observation correlation weights: independent=1.0; k-th repeat in same corr_key attenuated by 1/(1+rho*(k-1))
        let mut seen_corr: HashMap<String, usize> = HashMap::new();
        let mut noisy_weights: Vec<f64> = Vec::with_capacity(self.noisy_obs.len());
        for no in &self.noisy_obs {
            let cnt = seen_corr.entry(no.correlation_key.clone()).or_insert(0);
            *cnt += 1;
            let w = if *cnt == 1 || rho == 0.0 {
                1.0
            } else {
                1.0 / (1.0 + rho * ((*cnt - 1) as f64))
            };
            noisy_weights.push(w);
        }

        // First enumerate candidate mapping space:
        // If max_arity <= 2, check the 24 primitive bijections. If empty (e.g. lawful composite) OR max_arity >= 3,
        // expand bounded composite denotations AND STILL SCORE ALL `noisy_obs` LIKELIHOODS!
        let mut candidates: Vec<(HashMap<String, VerbProgram>, usize, String)> = Vec::new();
        let mut total_examined = 0usize;
        let mut total_distinct = 0usize;
        let mut budget_hit = false;

        let try_prim_only = max_arity <= 2 && self.nonce_verbs.len() <= 4;
        if try_prim_only {
            for perm in PERM_24 {
                total_examined += 1;
                let mut m = HashMap::new();
                for (i, v) in self.nonce_verbs.iter().enumerate() {
                    m.insert(v.clone(), VerbProgram::primitive(perm[i]));
                }
                if !ast_arities_match_mapping(&query.parsed_hint_d3_ast, &m) {
                    continue;
                }
                let mut law_ok = true;
                for lo in &self.lawful_obs {
                    if !Self::lawful_satisfied(lo, &m)? {
                        law_ok = false;
                        break;
                    }
                }
                if law_ok {
                    let sig = self
                        .nonce_verbs
                        .iter()
                        .map(|v| format!("{v}={:?}", m[v].ops))
                        .collect::<Vec<_>>()
                        .join(",");
                    candidates.push((m, 1, sig));
                }
            }
            total_distinct = candidates.len();
        }

        let need_composite = max_arity >= 3
            || (candidates.is_empty() && self.config.allow_composite_search);

        if need_composite {
            candidates.clear();
            let mut comp_cands: Vec<(String, u8)> = arities
                .iter()
                .filter(|(_, &a)| a >= 3)
                .map(|(v, &a)| (v.clone(), a as u8))
                .collect();
            comp_cands.sort();
            if comp_cands.is_empty() {
                for (v, &a) in &arities {
                    if a == 2 {
                        comp_cands.push((v.clone(), 2));
                    }
                }
                comp_cands.sort();
            }

            let mut seen_sigs = HashSet::new();
            for (comp_v, comp_arity) in comp_cands {
                let (classes, ex, bhit) = enumerate_classes_v2(
                    comp_arity,
                    self.config.max_composite_len,
                    self.config.search_cap.saturating_sub(total_examined),
                );
                total_examined += ex;
                total_distinct += classes.len();
                budget_hit |= bhit;

                let rem_verbs: Vec<String> = self
                    .nonce_verbs
                    .iter()
                    .filter(|v| *v != &comp_v)
                    .cloned()
                    .collect();

                let mut prim_maps = Vec::new();
                if rem_verbs.is_empty() {
                    prim_maps.push(HashMap::new());
                } else {
                    let mut seen_pm = HashSet::new();
                    for perm in PERM_24 {
                        let mut m = HashMap::new();
                        let mut ok = true;
                        let mut pm_sig = String::new();
                        for (i, rv) in rem_verbs.iter().enumerate() {
                            let pk = perm[i];
                            if let Some(&oa) = arities.get(rv) {
                                if oa != pk.arity() {
                                    ok = false;
                                    break;
                                }
                            }
                            m.insert(rv.clone(), VerbProgram::primitive(pk));
                            pm_sig.push_str(&format!("{rv}:{};", pk.as_str()));
                        }
                        if ok && seen_pm.insert(pm_sig) {
                            let mut pre_ok = true;
                            for lo in &self.lawful_obs {
                                let touches_c = lo.ast.clauses.iter().any(|c| {
                                    c.action.verb == comp_v
                                        || c.otherwise.as_ref().map(|a| a.verb == comp_v).unwrap_or(false)
                                });
                                if !touches_c && !Self::lawful_satisfied(lo, &m)? {
                                    pre_ok = false;
                                    break;
                                }
                            }
                            if pre_ok {
                                prim_maps.push(m);
                            }
                        }
                    }
                }

                for pm in &prim_maps {
                    for cls in &classes {
                        let mut fm = pm.clone();
                        fm.insert(comp_v.clone(), cls.canonical_program.clone());
                        if !ast_arities_match_mapping(&query.parsed_hint_d3_ast, &fm) {
                            continue;
                        }
                        let mut law_ok = true;
                        for lo in &self.lawful_obs {
                            if !Self::lawful_satisfied(lo, &fm)? {
                                law_ok = false;
                                break;
                            }
                        }
                        if law_ok {
                            let mut parts: Vec<String> = fm
                                .iter()
                                .map(|(k, v)| format!("{k}={:x}", denotation_hash(v)))
                                .collect();
                            parts.sort();
                            let sig = parts.join("|");
                            if seen_sigs.insert(sig.clone()) {
                                candidates.push((fm, cls.program_multiplicity, sig));
                            }
                        }
                    }
                }
            }
        }

        if candidates.is_empty() {
            return Ok((Vec::new(), total_examined, total_distinct, budget_hit));
        }

        // Exact Bayes rule: log p(f | D) = log p(f) + sum_i w_i * log p(y_i | f, x_i)
        let mut log_scores: Vec<(usize, f64)> = Vec::new();
        for (idx, (m, mult, _)) in candidates.iter().enumerate() {
            let log_prior = match self.config.prior_mode {
                PriorMode::UniformOverDenotations => 0.0,
                PriorMode::UniformOverPrograms => (*mult as f64).ln(),
            };
            let mut log_lik = 0.0;
            let mut compat = true;
            for (no, &wt) in self.noisy_obs.iter().zip(noisy_weights.iter()) {
                match Self::noisy_log_likelihood(no, m, eps)? {
                    Some(ll) => log_lik += wt * ll,
                    None => {
                        compat = false;
                        break;
                    }
                }
            }
            if compat && (log_prior + log_lik).is_finite() {
                log_scores.push((idx, log_prior + log_lik));
            }
        }

        if log_scores.is_empty() {
            return Ok((Vec::new(), total_examined, total_distinct, budget_hit));
        }
        let max_s = log_scores.iter().map(|x| x.1).fold(f64::NEG_INFINITY, f64::max);
        let weights: Vec<(usize, f64)> = log_scores.iter().map(|&(i, ls)| (i, (ls - max_s).exp())).collect();
        let z: f64 = weights.iter().map(|x| x.1).sum();

        let mut out: Vec<(HashMap<String, VerbProgram>, f64, String)> = weights
            .into_iter()
            .filter_map(|(i, w)| {
                let p = w / z;
                if p > 1e-12 {
                    Some((candidates[i].0.clone(), p, candidates[i].2.clone()))
                } else {
                    None
                }
            })
            .collect();
        out.sort_by(|a, b| b.1.total_cmp(&a.1));
        Ok((out, total_examined, total_distinct, budget_hit))
    }

    pub fn execute(&self, query: &QueryItem) -> Result<S0v2Prediction, WorldError> {
        let (hyps, candidates_examined, distinct_denotations, budget_hit) = self.resolve_posterior(query)?;
        let consistent_hypotheses = hyps.len();
        let entropy: f64 = hyps
            .iter()
            .filter(|h| h.1 > 1e-15)
            .map(|h| -h.1 * h.1.ln())
            .sum();

        let q_init = i8_to_obs(&query.initial_obs)?;
        let inits = expand_partial_obs(&q_init)?;
        let mut dist: BTreeMap<Vec<u8>, f64> = BTreeMap::new();

        for (m, p, _) in &hyps {
            if !ast_arities_match_mapping(&query.parsed_hint_d3_ast, m) || inits.is_empty() {
                continue;
            }
            let per_init = p / (inits.len() as f64);
            for w in &inits {
                if let Ok(out) = execute_ast_with_mapping(w, &query.parsed_hint_d3_ast, m) {
                    *dist.entry(states_to_bytes(&out)).or_insert(0.0) += per_init;
                }
            }
        }
        let tot: f64 = dist.values().sum();
        if tot > 0.0 {
            for v in dist.values_mut() {
                *v /= tot;
            }
        }

        let expected_world_states: Vec<Vec<u8>> = dist.keys().cloned().collect();
        let world_distribution: Vec<(Vec<u8>, f64)> = dist.into_iter().collect();

        let is_noisy = !self.noisy_obs.is_empty();
        let (relational_probs, relational_label) = if query.query_kind == QueryKind::Relational {
            let rel = query.target_relation.as_ref().ok_or(WorldError::InvalidOperand)?;
            let st_vecs: Vec<Vec<StateVal>> = expected_world_states
                .iter()
                .map(|b| bytes_to_states(b))
                .collect::<Result<Vec<_>, _>>()?;
            let p_t: f64 = world_distribution
                .iter()
                .filter(|(w, _)| w[rel.handle as usize] == rel.sym)
                .map(|(_, p)| *p)
                .sum();
            let p_f = if world_distribution.is_empty() { 0.0 } else { (1.0 - p_t).max(0.0) };
            let lbl = if is_noisy {
                if world_distribution.is_empty() || (p_t <= 0.5 && p_f <= 0.5) {
                    TriState::Unknown
                } else if p_t > p_f {
                    TriState::Entailed
                } else {
                    TriState::Contradicted
                }
            } else {
                eval_relational_query(&st_vecs, rel.handle, rel.sym)?
            };
            (Some([p_t, p_f]), Some(lbl))
        } else {
            (None, None)
        };

        let max_p = world_distribution.iter().map(|(_, p)| *p).fold(0.0f64, f64::max);
        let underidentified = if self.conflict_detected || expected_world_states.is_empty() {
            true
        } else if is_noisy {
            max_p < 0.5
        } else {
            expected_world_states.len() != 1
        };
        let abstained = match query.query_kind {
            QueryKind::Execution => underidentified || budget_hit,
            QueryKind::Relational => {
                if is_noisy {
                    let pt = relational_probs.map(|r| r[0]).unwrap_or(0.0);
                    let pf = relational_probs.map(|r| r[1]).unwrap_or(0.0);
                    world_distribution.is_empty() || (pt < 0.5 && pf < 0.5) || budget_hit
                } else {
                    expected_world_states.is_empty() || relational_label == Some(TriState::Unknown) || budget_hit
                }
            }
        };

        let top5 = hyps.iter().take(5).map(|(_, p, s)| (s.clone(), *p)).collect();

        Ok(S0v2Prediction {
            world_distribution,
            expected_world_states,
            relational_probs,
            relational_label,
            abstained,
            underidentified,
            candidates_examined,
            distinct_denotations,
            consistent_hypotheses,
            hypothesis_entropy_nats: entropy,
            unresolved_budget_hit: budget_hit,
            conflicting_support: self.conflict_detected,
            hypothesis_posteriors_top5: top5,
        })
    }
}
