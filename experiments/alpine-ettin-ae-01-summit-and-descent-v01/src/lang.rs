use crate::world::{
    ActionCall, Clause, Condition, ContainerMeta, InstructionAst, StateVal,
};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TemplateFamily {
    #[serde(rename = "TPL_A")]
    TplA,
    #[serde(rename = "TPL_B")]
    TplB,
}

impl TemplateFamily {
    pub fn as_str(self) -> &'static str {
        match self {
            TemplateFamily::TplA => "TPL_A",
            TemplateFamily::TplB => "TPL_B",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TplStyle {
    Auto(usize),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderedPrompt {
    pub prompt_text: String,
    pub d1_spans: Vec<[usize; 2]>,
    pub d2_handles: Vec<u8>,
    pub d3_ast: InstructionAst,
    pub is_ambiguous_reference: bool,
    pub template_variant: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedPrompt {
    pub ast_candidates: Vec<InstructionAst>,
    pub is_ambiguous: bool,
    pub bound_handles: Vec<u8>,
    pub spans: Vec<[usize; 2]>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParseError(pub String);

impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "parse error: {}", self.0)
    }
}

impl std::error::Error for ParseError {}

#[derive(Debug, Clone)]
struct VerbForms {
    base: String,
    gerund: String,
    past: String,
}

impl VerbForms {
    fn from_verb(verb: &str) -> Self {
        let lower = verb.to_ascii_lowercase();
        let stem = doubled_stem(&lower);
        Self {
            base: lower,
            gerund: format!("{stem}ing"),
            past: format!("{stem}ed"),
        }
    }
}

fn is_vowel(b: u8) -> bool {
    matches!(b, b'a' | b'e' | b'i' | b'o' | b'u')
}

fn doubled_stem(verb: &str) -> String {
    let bytes = verb.as_bytes();
    if bytes.len() >= 3 {
        let last = bytes[bytes.len() - 1];
        let prev = bytes[bytes.len() - 2];
        let prev2 = bytes[bytes.len() - 3];
        let doubler = matches!(last, b'b' | b'd' | b'f' | b'g' | b'm' | b'n' | b'p' | b't');
        if doubler && is_vowel(prev) && !is_vowel(prev2) {
            let mut s = verb.to_string();
            s.push(last as char);
            return s;
        }
    }
    verb.to_string()
}

const NOUNS: [&str; 4] = ["crate", "vessel", "vault", "box"];

fn is_surface_unique(containers: &[ContainerMeta], surface: &str) -> bool {
    containers.iter().filter(|c| c.surface == surface).count() == 1
}

fn render_entity(
    containers: &[ContainerMeta],
    handle: u8,
    allow_ambiguous: bool,
    use_possessive_noun: bool,
    variant: usize,
) -> (String, bool) {
    let c = &containers[handle as usize];
    let unique = is_surface_unique(containers, &c.surface);
    if !unique {
        if allow_ambiguous {
            return (c.surface.clone(), true);
        }
        let noun = NOUNS[variant % NOUNS.len()];
        return (format!("{}'s {} {}", c.surface, c.role_tag, noun), false);
    }
    if use_possessive_noun {
        let noun = NOUNS[variant % NOUNS.len()];
        (format!("{}'s {}", c.surface, noun), false)
    } else {
        (c.surface.clone(), false)
    }
}

fn join_entities(entities: &[String]) -> String {
    match entities.len() {
        1 => entities[0].clone(),
        2 => format!("{} and {}", entities[0], entities[1]),
        3 => format!("{}, {}, and {}", entities[0], entities[1], entities[2]),
        4 => format!(
            "{}, {}, {}, and {}",
            entities[0], entities[1], entities[2], entities[3]
        ),
        _ => entities.join(", "),
    }
}

fn render_action_active(
    action: &ActionCall,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    possessive: bool,
    variant: usize,
) -> (String, bool) {
    let mut amb = false;
    let mut ents = Vec::with_capacity(action.args.len());
    for (idx, &h) in action.args.iter().enumerate() {
        let allow_amb = ambiguous_handle == Some(h);
        let (s, is_a) = render_entity(containers, h, allow_amb, possessive, variant + idx);
        amb |= is_a;
        ents.push(s);
    }
    let body = match ents.len() {
        1 => format!("{} {}", action.verb, ents[0]),
        2 => match variant % 3 {
            0 => format!("{} {} into {}", action.verb, ents[0], ents[1]),
            1 => format!("{} {} and {}", action.verb, ents[0], ents[1]),
            _ => format!("{} {} with {}", action.verb, ents[0], ents[1]),
        },
        _ => format!("{} {}", action.verb, join_entities(&ents)),
    };
    (body, amb)
}

fn render_action_gerund(
    action: &ActionCall,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    possessive: bool,
    variant: usize,
) -> (String, bool) {
    let forms = VerbForms::from_verb(&action.verb);
    let mut amb = false;
    let mut ents = Vec::with_capacity(action.args.len());
    for (idx, &h) in action.args.iter().enumerate() {
        let allow_amb = ambiguous_handle == Some(h);
        let (s, is_a) = render_entity(containers, h, allow_amb, possessive, variant + idx);
        amb |= is_a;
        ents.push(s);
    }
    let body = match ents.len() {
        1 => format!("{} {}", forms.gerund, ents[0]),
        2 => match variant % 2 {
            0 => format!("{} {} into {}", forms.gerund, ents[0], ents[1]),
            _ => format!("{} {} and {}", forms.gerund, ents[0], ents[1]),
        },
        _ => format!("{} {}", forms.gerund, ents.join(", ")),
    };
    (body, amb)
}

fn render_action_passive(
    action: &ActionCall,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    possessive: bool,
    variant: usize,
    is_style: bool,
) -> (String, bool) {
    let forms = VerbForms::from_verb(&action.verb);
    let mut amb = false;
    let mut ents = Vec::with_capacity(action.args.len());
    for (idx, &h) in action.args.iter().enumerate() {
        let allow_amb = ambiguous_handle == Some(h);
        let (s, is_a) = render_entity(containers, h, allow_amb, possessive, variant + idx);
        amb |= is_a;
        ents.push(s);
    }
    let body = match ents.len() {
        1 => {
            if is_style {
                format!("{} is {}", ents[0], forms.past)
            } else {
                format!("let {} be {}", ents[0], forms.past)
            }
        }
        2 => {
            if is_style {
                if variant % 2 == 0 {
                    format!("{} is {} with {}", ents[0], forms.past, ents[1])
                } else {
                    format!("{} is {} into {}", ents[0], forms.past, ents[1])
                }
            } else if variant % 2 == 0 {
                format!("let {} and {} be {}", ents[0], ents[1], forms.past)
            } else {
                format!("let {} be {} into {}", ents[0], forms.past, ents[1])
            }
        }
        _ => {
            let joined = join_entities(&ents);
            if is_style {
                format!("{joined} are {}", forms.past)
            } else {
                format!("let {joined} be {}", forms.past)
            }
        }
    };
    (body, amb)
}

fn render_cond_clause(
    cond: &Condition,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    possessive: bool,
    variant: usize,
    use_should: bool,
) -> (Option<String>, bool) {
    let ent = |h: u8| {
        let allow_amb = ambiguous_handle == Some(h);
        render_entity(containers, h, allow_amb, possessive, variant)
    };
    match *cond {
        Condition::Always => (None, false),
        Condition::IfEmpty { handle } => {
            let (e, amb) = ent(handle);
            let txt = if use_should {
                format!("should {e} be empty")
            } else {
                format!("if {e} is empty")
            };
            (Some(txt), amb)
        }
        Condition::UnlessEmpty { handle } => {
            let (e, amb) = ent(handle);
            (Some(format!("unless {e} is empty")), amb)
        }
        Condition::IfHolds { handle, sym } => {
            let (e, amb) = ent(handle);
            let sname = StateVal::from_u8(sym).map(|s| s.name()).unwrap_or("alpha");
            let txt = if use_should {
                format!("should {e} hold {sname}")
            } else {
                format!("if {e} holds {sname}")
            };
            (Some(txt), amb)
        }
        Condition::UnlessHolds { handle, sym } => {
            let (e, amb) = ent(handle);
            let sname = StateVal::from_u8(sym).map(|s| s.name()).unwrap_or("alpha");
            (Some(format!("unless {e} holds {sname}")), amb)
        }
    }
}

fn capitalize_first(s: &str) -> String {
    let mut chars = s.chars();
    match chars.next() {
        None => String::new(),
        Some(c) => format!("{}{}", c.to_uppercase(), chars.as_str()),
    }
}

/// Collect physical handles in AST order for D2 diagnostics.
pub fn collect_ast_handles(ast: &InstructionAst) -> Vec<u8> {
    let mut seen = BTreeSet::new();
    let mut out = Vec::new();
    let mut push_h = |h: u8| {
        if seen.insert(h) {
            out.push(h);
        }
    };
    for cl in &ast.clauses {
        match cl.condition {
            Condition::Always => {}
            Condition::IfEmpty { handle }
            | Condition::UnlessEmpty { handle }
            | Condition::IfHolds { handle, .. }
            | Condition::UnlessHolds { handle, .. } => push_h(handle),
        }
        for &h in &cl.action.args {
            push_h(h);
        }
        if let Some(alt) = &cl.otherwise {
            for &h in &alt.args {
                push_h(h);
            }
        }
    }
    out
}

/// Compute D1 character spans for nonce verbs and container surfaces in `text`.
pub fn compute_d1_spans(
    text: &str,
    containers: &[ContainerMeta],
    nonce_verbs: &[String],
) -> Vec<[usize; 2]> {
    let mut targets: Vec<String> = Vec::new();
    for v in nonce_verbs {
        let forms = VerbForms::from_verb(v);
        targets.push(forms.base);
        targets.push(forms.gerund);
        targets.push(forms.past);
    }
    for c in containers {
        targets.push(c.surface.to_ascii_lowercase());
    }
    targets.sort_by(|a, b| b.len().cmp(&a.len()));
    targets.dedup();

    let lower = text.to_ascii_lowercase();
    let mut spans = Vec::new();
    let mut i = 0;
    let bytes = lower.as_bytes();
    while i < bytes.len() {
        if !bytes[i].is_ascii_alphanumeric() {
            i += 1;
            continue;
        }
        let start = i;
        while i < bytes.len() && bytes[i].is_ascii_alphanumeric() {
            i += 1;
        }
        let word = &lower[start..i];
        if targets.iter().any(|t| t == word) {
            let char_start = text[..start].chars().count();
            let char_end = char_start + text[start..i].chars().count();
            spans.push([char_start, char_end]);
        }
    }
    spans
}

/// Render an `InstructionAst` into natural controlled English under `TPL_A` or `TPL_B`.
/// `ast.clauses` must already be in resolved execution order (`Before C1, C2` => `[C2, C1]`).
pub fn render_ast(
    ast: &InstructionAst,
    containers: &[ContainerMeta],
    nonce_verbs: &[String],
    family: TemplateFamily,
    ambiguous_handle: Option<u8>,
    variant: usize,
) -> Result<RenderedPrompt, ParseError> {
    if ast.clauses.is_empty() || ast.clauses.len() > 2 {
        return Err(ParseError("render_ast supports 1 or 2 clauses".into()));
    }
    let mut is_amb = false;
    let (raw_text, tpl_var) = match family {
        TemplateFamily::TplA => render_tpl_a(ast, containers, ambiguous_handle, variant, &mut is_amb)?,
        TemplateFamily::TplB => render_tpl_b(ast, containers, ambiguous_handle, variant, &mut is_amb)?,
    };
    let prompt_text = format!("{}.", capitalize_first(raw_text.trim_end_matches('.')));
    let d1_spans = compute_d1_spans(&prompt_text, containers, nonce_verbs);
    let d2_handles = collect_ast_handles(ast);
    Ok(RenderedPrompt {
        prompt_text,
        d1_spans,
        d2_handles,
        d3_ast: ast.clone(),
        is_ambiguous_reference: is_amb,
        template_variant: tpl_var,
    })
}

fn render_tpl_a(
    ast: &InstructionAst,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    variant: usize,
    is_amb: &mut bool,
) -> Result<(String, String), ParseError> {
    if ast.clauses.len() == 1 {
        let cl = &ast.clauses[0];
        if cl.action.negated && matches!(cl.condition, Condition::Always) && cl.otherwise.is_none() {
            let mut act = cl.action.clone();
            act.negated = false;
            let (body, amb) = render_action_active(&act, containers, ambiguous_handle, false, variant);
            *is_amb |= amb;
            let txt = if variant % 2 == 0 {
                format!("never {body}")
            } else {
                format!("do not {body}")
            };
            return Ok((txt, "TPL_A_NEG".into()));
        }
        if let Some(alt) = &cl.otherwise {
            let (cond_s, c_amb) =
                render_cond_clause(&cl.condition, containers, ambiguous_handle, false, variant, false);
            let (a1, a1_amb) =
                render_action_active(&cl.action, containers, ambiguous_handle, false, variant);
            let (a2, a2_amb) =
                render_action_active(alt, containers, ambiguous_handle, false, variant + 1);
            *is_amb |= c_amb | a1_amb | a2_amb;
            let ctxt = cond_s.ok_or_else(|| ParseError("otherwise requires condition".into()))?;
            return Ok((format!("{ctxt}, {a1}; otherwise {a2}"), "TPL_A_IF_ELSE".into()));
        }
        if !matches!(cl.condition, Condition::Always) {
            let (cond_s, c_amb) =
                render_cond_clause(&cl.condition, containers, ambiguous_handle, false, variant, false);
            let (a1, a1_amb) =
                render_action_active(&cl.action, containers, ambiguous_handle, false, variant);
            *is_amb |= c_amb | a1_amb;
            let ctxt = cond_s.unwrap();
            return Ok((format!("{ctxt}, {a1}"), "TPL_A_IF_ONLY".into()));
        }
        let (a1, a1_amb) =
            render_action_active(&cl.action, containers, ambiguous_handle, false, variant);
        *is_amb |= a1_amb;
        return Ok((a1, "TPL_A_SINGLE".into()));
    }

    // Two sequential clauses [C1, C2] in execution order.
    let c1 = &ast.clauses[0];
    let c2 = &ast.clauses[1];
    if c1.otherwise.is_some() || c2.otherwise.is_some() {
        return Err(ParseError("TPL_A sequential clauses cannot have otherwise".into()));
    }
    let (s2, a2_amb) = render_action_active(&c2.action, containers, ambiguous_handle, false, variant + 1);
    *is_amb |= a2_amb;
    let c2_full = if let (Some(cs), ca) =
        render_cond_clause(&c2.condition, containers, ambiguous_handle, false, variant + 1, false)
    {
        *is_amb |= ca;
        format!("{cs}, {s2}")
    } else {
        s2
    };

    if matches!(c1.condition, Condition::Always) && !c1.action.negated && variant % 2 == 1 {
        let (g1, a1_amb) =
            render_action_gerund(&c1.action, containers, ambiguous_handle, false, variant);
        *is_amb |= a1_amb;
        return Ok((format!("after {g1}, {c2_full}"), "TPL_A_AFTER".into()));
    }
    let (s1, a1_amb) = render_action_active(&c1.action, containers, ambiguous_handle, false, variant);
    *is_amb |= a1_amb;
    Ok((format!("first {s1}, then {c2_full}"), "TPL_A_SEQ".into()))
}

fn render_tpl_b(
    ast: &InstructionAst,
    containers: &[ContainerMeta],
    ambiguous_handle: Option<u8>,
    variant: usize,
    is_amb: &mut bool,
) -> Result<(String, String), ParseError> {
    let possessive = variant % 3 == 0;
    if ast.clauses.len() == 1 {
        let cl = &ast.clauses[0];
        if cl.action.negated && matches!(cl.condition, Condition::Always) && cl.otherwise.is_none() {
            let (g, amb) =
                render_action_gerund(&cl.action, containers, ambiguous_handle, possessive, variant);
            *is_amb |= amb;
            return Ok((format!("refrain from {g}"), "TPL_B_REFRAIN".into()));
        }
        if let Some(alt) = &cl.otherwise {
            let use_should = matches!(cl.condition, Condition::IfEmpty { .. } | Condition::IfHolds { .. });
            let (cond_s, c_amb) = render_cond_clause(
                &cl.condition,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                use_should,
            );
            let (a1, a1_amb) = render_action_passive(
                &cl.action,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                false,
            );
            let (a2, a2_amb) = render_action_passive(
                alt,
                containers,
                ambiguous_handle,
                possessive,
                variant + 1,
                false,
            );
            *is_amb |= c_amb | a1_amb | a2_amb;
            let ctxt = cond_s.ok_or_else(|| ParseError("otherwise requires condition".into()))?;
            return Ok((
                format!("{ctxt}, {a1}; failing that, {a2}"),
                "TPL_B_SHOULD_FAILING".into(),
            ));
        }
        if matches!(
            cl.condition,
            Condition::UnlessEmpty { .. } | Condition::UnlessHolds { .. }
        ) {
            let (cond_s, c_amb) = render_cond_clause(
                &cl.condition,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                false,
            );
            let (a1, a1_amb) = render_action_passive(
                &cl.action,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                false,
            );
            *is_amb |= c_amb | a1_amb;
            return Ok((
                format!("{a1} {}", cond_s.unwrap()),
                "TPL_B_LET_UNLESS".into(),
            ));
        }
        if !matches!(cl.condition, Condition::Always) {
            let (cond_s, c_amb) = render_cond_clause(
                &cl.condition,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                true,
            );
            let (a1, a1_amb) = render_action_passive(
                &cl.action,
                containers,
                ambiguous_handle,
                possessive,
                variant,
                false,
            );
            *is_amb |= c_amb | a1_amb;
            return Ok((format!("{}, {a1}", cond_s.unwrap()), "TPL_B_SHOULD_SINGLE".into()));
        }
        let (a1, a1_amb) = render_action_passive(
            &cl.action,
            containers,
            ambiguous_handle,
            possessive,
            variant,
            false,
        );
        *is_amb |= a1_amb;
        return Ok((a1, "TPL_B_PASSIVE_SINGLE".into()));
    }

    // Two clauses in execution order [first_exec, second_exec].
    // Fronted Before / Prior to C2, C1 executes [C1, C2] => C1 is ast.clauses[0], C2 is ast.clauses[1]!
    let first_exec = &ast.clauses[0];
    let second_exec = &ast.clauses[1];
    if first_exec.otherwise.is_some() || second_exec.otherwise.is_some() {
        return Err(ParseError("TPL_B Before cannot contain otherwise".into()));
    }
    let (gerund_second, g_amb) =
        render_action_gerund(&second_exec.action, containers, ambiguous_handle, possessive, variant + 1);
    *is_amb |= g_amb;

    if variant % 2 == 0 {
        let (passive_first, p_amb) = render_action_passive(
            &first_exec.action,
            containers,
            ambiguous_handle,
            possessive,
            variant,
            false,
        );
        *is_amb |= p_amb;
        let prefix = if variant % 4 == 0 { "prior to" } else { "before" };
        let tail = match first_exec.condition {
            Condition::UnlessEmpty { .. } | Condition::UnlessHolds { .. } => {
                let (cs, ca) = render_cond_clause(
                    &first_exec.condition,
                    containers,
                    ambiguous_handle,
                    possessive,
                    variant,
                    false,
                );
                *is_amb |= ca;
                format!(" {}", cs.unwrap())
            }
            Condition::Always => String::new(),
            _ => return Err(ParseError("unsupported condition in TPL_B_BEFORE".into())),
        };
        Ok((
            format!("{prefix} {gerund_second}, {passive_first}{tail}"),
            "TPL_B_BEFORE_PASSIVE".into(),
        ))
    } else {
        let (passive_first, p_amb) = render_action_passive(
            &first_exec.action,
            containers,
            ambiguous_handle,
            possessive,
            variant,
            true,
        );
        *is_amb |= p_amb;
        let tail = match first_exec.condition {
            Condition::UnlessEmpty { .. } | Condition::UnlessHolds { .. } => {
                let (cs, ca) = render_cond_clause(
                    &first_exec.condition,
                    containers,
                    ambiguous_handle,
                    possessive,
                    variant,
                    false,
                );
                *is_amb |= ca;
                format!(" {}", cs.unwrap())
            }
            Condition::Always => String::new(),
            _ => return Err(ParseError("unsupported condition in TPL_B_ENSURE_BEFORE".into())),
        };
        Ok((
            format!("ensure {passive_first}{tail} before {gerund_second}"),
            "TPL_B_ENSURE_BEFORE".into(),
        ))
    }
}

/// Parse controlled English raw `prompt_text` using ONLY public `containers` and `nonce_verbs`.
/// Never inspects any `parsed_hint_*` or `evaluator_only` fields.
pub fn parse_prompt(
    prompt_text: &str,
    containers: &[ContainerMeta],
    nonce_verbs: &[String],
) -> Result<ParsedPrompt, ParseError> {
    let trimmed = prompt_text.trim().trim_end_matches('.').trim();
    if trimmed.is_empty() {
        return Err(ParseError("empty prompt".into()));
    }
    let verb_table: Vec<VerbForms> = nonce_verbs.iter().map(|v| VerbForms::from_verb(v)).collect();
    let ast_candidates = parse_sentence_candidates(trimmed, containers, &verb_table)?;
    let is_ambiguous = ast_candidates.len() > 1;
    let bound_handles = if let Some(first) = ast_candidates.first() {
        collect_ast_handles(first)
    } else {
        Vec::new()
    };
    let spans = compute_d1_spans(prompt_text, containers, nonce_verbs);
    Ok(ParsedPrompt {
        ast_candidates,
        is_ambiguous,
        bound_handles,
        spans,
    })
}

fn parse_sentence_candidates(
    s: &str,
    containers: &[ContainerMeta],
    verbs: &[VerbForms],
) -> Result<Vec<InstructionAst>, ParseError> {
    let lower = s.to_ascii_lowercase();

    // 1. If/Should ... ; otherwise / failing that, ...
    if let Some((left, right)) = split_once_any(&lower, &["; otherwise ", "; failing that, "]) {
        let (cond_part, then_part) = left
            .split_once(',')
            .ok_or_else(|| ParseError("missing comma in conditional".into()))?;
        let conds = parse_condition_candidates(cond_part.trim(), containers)?;
        let then_acts = parse_action_candidates(then_part.trim(), containers, verbs, false)?;
        let else_acts = parse_action_candidates(right.trim(), containers, verbs, false)?;
        let mut out = Vec::new();
        for c in &conds {
            for a1 in &then_acts {
                for a2 in &else_acts {
                    out.push(InstructionAst {
                        clauses: vec![Clause {
                            condition: c.clone(),
                            action: a1.clone(),
                            otherwise: Some(a2.clone()),
                        }],
                    });
                }
            }
        }
        return Ok(out);
    }

    // 2. Prior to / Before <gerund>, <passive/active> [unless <cond>]
    for prefix in &["prior to ", "before "] {
        if let Some(rest) = lower.strip_prefix(prefix) {
            for (idx, ch) in rest.char_indices() {
                if ch == ',' {
                    let first_gerund = rest[..idx].trim();
                    let second_part = rest[idx + 1..].trim();
                    if let (Ok(c_second), Ok(c_first_clauses)) = (
                        parse_action_candidates(first_gerund, containers, verbs, false),
                        parse_single_clause_candidates(second_part, containers, verbs),
                    ) {
                        // Before C_second, C_first => execution order [C_first, C_second]
                        let mut out = Vec::new();
                        for cf in &c_first_clauses {
                            for cs in &c_second {
                                out.push(InstructionAst {
                                    clauses: vec![
                                        cf.clone(),
                                        Clause {
                                            condition: Condition::Always,
                                            action: cs.clone(),
                                            otherwise: None,
                                        },
                                    ],
                                });
                            }
                        }
                        return Ok(out);
                    }
                }
            }
            return Err(ParseError(format!("could not split Before/Prior to: {s}")));
        }
    }

    // 3. Ensure <passive> [unless ...] before <gerund>
    if let Some(rest) = lower.strip_prefix("ensure ") {
        if let Some((first_part, second_gerund)) = rest.split_once(" before ") {
            let c_first_clauses = parse_single_clause_candidates(first_part.trim(), containers, verbs)?;
            let c_second = parse_action_candidates(second_gerund.trim(), containers, verbs, false)?;
            let mut out = Vec::new();
            for cf in &c_first_clauses {
                for cs in &c_second {
                    out.push(InstructionAst {
                        clauses: vec![
                            cf.clone(),
                            Clause {
                                condition: Condition::Always,
                                action: cs.clone(),
                                otherwise: None,
                            },
                        ],
                    });
                }
            }
            return Ok(out);
        }
    }

    // 4. First <C1>, then <C2>
    if let Some(rest) = lower.strip_prefix("first ") {
        if let Some((p1, p2)) = rest.split_once(", then ") {
            let c1 = parse_single_clause_candidates(p1.trim(), containers, verbs)?;
            let c2 = parse_single_clause_candidates(p2.trim(), containers, verbs)?;
            let mut out = Vec::new();
            for a in &c1 {
                for b in &c2 {
                    out.push(InstructionAst {
                        clauses: vec![a.clone(), b.clone()],
                    });
                }
            }
            return Ok(out);
        }
    }

    // 5. After <gerund>, <C2>
    if let Some(rest) = lower.strip_prefix("after ") {
        // Split at the comma that precedes a valid second clause (handles multi-arg commas in C1!)
        for (idx, ch) in rest.char_indices() {
            if ch == ',' {
                let p1 = rest[..idx].trim();
                let p2 = rest[idx + 1..].trim();
                if let (Ok(c1), Ok(c2)) = (
                    parse_action_candidates(p1, containers, verbs, false),
                    parse_single_clause_candidates(p2, containers, verbs),
                ) {
                    let mut out = Vec::new();
                    for a in &c1 {
                        for b in &c2 {
                            out.push(InstructionAst {
                                clauses: vec![
                                    Clause {
                                        condition: Condition::Always,
                                        action: a.clone(),
                                        otherwise: None,
                                    },
                                    b.clone(),
                                ],
                            });
                        }
                    }
                    return Ok(out);
                }
            }
        }
        return Err(ParseError(format!("could not split After clause: {s}")));
    }

    // 6. Single clause (including Negation, If/Should/Unless prefix, or trailing unless)
    let clauses = parse_single_clause_candidates(&lower, containers, verbs)?;
    Ok(clauses
        .into_iter()
        .map(|cl| InstructionAst { clauses: vec![cl] })
        .collect())
}

fn split_once_any<'a>(s: &'a str, seps: &[&str]) -> Option<(&'a str, &'a str)> {
    for sep in seps {
        if let Some((l, r)) = s.split_once(sep) {
            return Some((l, r));
        }
    }
    None
}

fn parse_single_clause_candidates(
    s: &str,
    containers: &[ContainerMeta],
    verbs: &[VerbForms],
) -> Result<Vec<Clause>, ParseError> {
    let s = s.trim();
    // Trailing "unless <cond>"
    if let Some((act_part, cond_tail)) = s.split_once(" unless ") {
        let cond_str = format!("unless {cond_tail}");
        let conds = parse_condition_candidates(&cond_str, containers)?;
        let acts = parse_action_candidates(act_part.trim(), containers, verbs, false)?;
        let mut out = Vec::new();
        for c in &conds {
            for a in &acts {
                out.push(Clause {
                    condition: c.clone(),
                    action: a.clone(),
                    otherwise: None,
                });
            }
        }
        return Ok(out);
    }

    // Leading "if ...," / "unless ...," / "should ...,"
    if s.starts_with("if ") || s.starts_with("unless ") || s.starts_with("should ") {
        if let Some((cond_part, act_part)) = s.split_once(',') {
            let conds = parse_condition_candidates(cond_part.trim(), containers)?;
            let acts = parse_action_candidates(act_part.trim(), containers, verbs, false)?;
            let mut out = Vec::new();
            for c in &conds {
                for a in &acts {
                    out.push(Clause {
                        condition: c.clone(),
                        action: a.clone(),
                        otherwise: None,
                    });
                }
            }
            return Ok(out);
        }
    }

    // Negations
    for neg_pfx in &["never ", "do not ", "refrain from "] {
        if let Some(rest) = s.strip_prefix(neg_pfx) {
            let acts = parse_action_candidates(rest.trim(), containers, verbs, true)?;
            return Ok(acts
                .into_iter()
                .map(|a| Clause {
                    condition: Condition::Always,
                    action: a,
                    otherwise: None,
                })
                .collect());
        }
    }

    let acts = parse_action_candidates(s, containers, verbs, false)?;
    Ok(acts
        .into_iter()
        .map(|a| Clause {
            condition: Condition::Always,
            action: a,
            otherwise: None,
        })
        .collect())
}

fn parse_condition_candidates(
    s: &str,
    containers: &[ContainerMeta],
) -> Result<Vec<Condition>, ParseError> {
    let s = s.trim();
    if let Some(rest) = s.strip_prefix("if ") {
        return parse_cond_body(rest, false, containers);
    }
    if let Some(rest) = s.strip_prefix("should ") {
        return parse_cond_body(rest, false, containers);
    }
    if let Some(rest) = s.strip_prefix("unless ") {
        return parse_cond_body(rest, true, containers);
    }
    Err(ParseError(format!("unrecognized condition: {s}")))
}

fn parse_cond_body(
    body: &str,
    negated_unless: bool,
    containers: &[ContainerMeta],
) -> Result<Vec<Condition>, ParseError> {
    if let Some(ent) = body
        .strip_suffix(" is empty")
        .or_else(|| body.strip_suffix(" be empty"))
    {
        let handles = resolve_entity_phrase(ent.trim(), containers)?;
        return Ok(handles
            .into_iter()
            .map(|h| {
                if negated_unless {
                    Condition::UnlessEmpty { handle: h }
                } else {
                    Condition::IfEmpty { handle: h }
                }
            })
            .collect());
    }
    if let Some((ent, sym_str)) = body
        .split_once(" holds ")
        .or_else(|| body.split_once(" hold "))
    {
        let handles = resolve_entity_phrase(ent.trim(), containers)?;
        let sym = StateVal::from_name(sym_str.trim())
            .ok_or_else(|| ParseError(format!("unknown symbol in condition: {sym_str}")))?
            .as_u8();
        return Ok(handles
            .into_iter()
            .map(|h| {
                if negated_unless {
                    Condition::UnlessHolds { handle: h, sym }
                } else {
                    Condition::IfHolds { handle: h, sym }
                }
            })
            .collect());
    }
    Err(ParseError(format!("unrecognized condition body: {body}")))
}

fn parse_action_candidates(
    s: &str,
    containers: &[ContainerMeta],
    verbs: &[VerbForms],
    negated: bool,
) -> Result<Vec<ActionCall>, ParseError> {
    let s = s.trim();
    let s = s.strip_prefix("ensure ").unwrap_or(s).trim();

    // Passive "let <ents> be <pp> [into/with <ent>]"
    if let Some(rest) = s.strip_prefix("let ") {
        if let Some((subj, after_be)) = rest.split_once(" be ") {
            return parse_passive_tail(subj.trim(), after_be.trim(), containers, verbs, negated);
        }
    }

    // Passive "<ents> is/are <pp> [into/with <ent>]"
    if let Some((subj, after_is)) = s
        .split_once(" is ")
        .or_else(|| s.split_once(" are "))
    {
        return parse_passive_tail(subj.trim(), after_is.trim(), containers, verbs, negated);
    }

    // Active / Gerund: "<verb_or_gerund> <arg_phrase>"
    let (first_tok, rest) = s
        .split_once(' ')
        .ok_or_else(|| ParseError(format!("expected verb and args in `{s}`")))?;
    let verb = lookup_verb_token(first_tok.trim(), verbs)
        .ok_or_else(|| ParseError(format!("unknown verb token `{first_tok}`")))?;
    let arg_lists = parse_arg_list(rest.trim(), containers)?;
    Ok(arg_lists
        .into_iter()
        .map(|args| ActionCall {
            verb: verb.clone(),
            args,
            negated,
        })
        .collect())
}

fn parse_passive_tail(
    subj: &str,
    after_be: &str,
    containers: &[ContainerMeta],
    verbs: &[VerbForms],
    negated: bool,
) -> Result<Vec<ActionCall>, ParseError> {
    let mut parts = after_be.splitn(2, ' ');
    let pp_tok = parts.next().unwrap_or("").trim();
    let verb = lookup_verb_token(pp_tok, verbs)
        .ok_or_else(|| ParseError(format!("unknown passive participle `{pp_tok}`")))?;

    let mut combined = subj.to_string();
    if let Some(tail) = parts.next() {
        let tail = tail.trim();
        let obj = tail
            .strip_prefix("into ")
            .or_else(|| tail.strip_prefix("with "))
            .unwrap_or(tail)
            .trim();
        if !obj.is_empty() {
            combined = format!("{combined} and {obj}");
        }
    }
    let arg_lists = parse_arg_list(&combined, containers)?;
    Ok(arg_lists
        .into_iter()
        .map(|args| ActionCall {
            verb: verb.clone(),
            args,
            negated,
        })
        .collect())
}

fn lookup_verb_token(tok: &str, verbs: &[VerbForms]) -> Option<String> {
    let t = tok.to_ascii_lowercase();
    for vf in verbs {
        if vf.base == t || vf.gerund == t || vf.past == t {
            return Some(vf.base.clone());
        }
    }
    None
}

fn parse_arg_list(s: &str, containers: &[ContainerMeta]) -> Result<Vec<Vec<u8>>, ParseError> {
    // Normalize connectors: " into ", " with ", ", and ", " and ", ","
    let norm = s
        .replace(" into ", "|")
        .replace(" with ", "|")
        .replace(", and ", "|")
        .replace(" and ", "|")
        .replace(',', "|");
    let pieces: Vec<&str> = norm
        .split('|')
        .map(|p| p.trim())
        .filter(|p| !p.is_empty())
        .collect();
    if pieces.is_empty() || pieces.len() > 4 {
        return Err(ParseError(format!("invalid arg count in `{s}`")));
    }

    let mut options: Vec<Vec<u8>> = vec![Vec::new()];
    for piece in pieces {
        let handles = resolve_entity_phrase(piece, containers)?;
        let mut next = Vec::new();
        for prefix in &options {
            for &h in &handles {
                if !prefix.contains(&h) {
                    let mut cloned = prefix.clone();
                    cloned.push(h);
                    next.push(cloned);
                }
            }
        }
        options = next;
    }
    if options.is_empty() {
        return Err(ParseError(format!("no valid distinct handles for `{s}`")));
    }
    Ok(options)
}

fn resolve_entity_phrase(phrase: &str, containers: &[ContainerMeta]) -> Result<Vec<u8>, ParseError> {
    let lower = phrase.trim().to_ascii_lowercase();
    let (surf_part, role_opt) = if let Some((left, right)) = lower.split_once("'s ") {
        let words: Vec<&str> = right.split_whitespace().collect();
        let role = if words.len() >= 2 && NOUNS.contains(&words[words.len() - 1]) {
            Some(words[0])
        } else if words.len() == 1 && !NOUNS.contains(&words[0]) {
            Some(words[0])
        } else {
            None
        };
        (left.trim(), role)
    } else {
        (lower.as_str(), None)
    };

    let mut matches = Vec::new();
    for c in containers {
        if c.surface.to_ascii_lowercase() == surf_part {
            if let Some(role) = role_opt {
                if c.role_tag.to_ascii_lowercase() == role {
                    matches.push(c.handle);
                }
            } else {
                matches.push(c.handle);
            }
        }
    }
    if matches.is_empty() {
        return Err(ParseError(format!("unknown entity phrase `{phrase}`")));
    }
    Ok(matches)
}
