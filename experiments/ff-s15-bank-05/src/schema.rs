//! Public-only ABI for BANK_V4_COMPAT_V1 and BANK_V5_INQUIRY_V1.
//! Unknown fields, duplicate keys, hidden fields, and malformed bindings fail closed.
use anyhow::{Result, bail, ensure};
use serde::{
    Deserialize, Deserializer,
    de::{self, MapAccess, SeqAccess, Visitor},
};
use serde_json::{Map, Value};
use std::{collections::BTreeMap, fmt};

pub const SCHEMA_V4_COMPAT: &str = "BANK_V4_COMPAT_V1";
pub const SCHEMA_V5_INQUIRY: &str = "BANK_V5_INQUIRY_V1";
pub const CONV_CANONICAL: &str = "CANONICAL_TYPED_V1";
pub const CONV_WITHHELD: &str = "WITHHELD_TYPED_V1";
pub const MAX_SLOTS: usize = 24;

pub struct Strict(pub Value);
impl<'de> Deserialize<'de> for Strict {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value = Strict;
            fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
                write!(f, "unique-key JSON")
            }
            fn visit_bool<E: de::Error>(self, v: bool) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_i64<E: de::Error>(self, v: i64) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_u64<E: de::Error>(self, v: u64) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_f64<E: de::Error>(self, v: f64) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_str<E: de::Error>(self, v: &str) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_string<E: de::Error>(self, v: String) -> Result<Strict, E> {
                Ok(Strict(v.into()))
            }
            fn visit_unit<E: de::Error>(self) -> Result<Strict, E> {
                Ok(Strict(Value::Null))
            }
            fn visit_seq<A: SeqAccess<'de>>(self, mut a: A) -> Result<Strict, A::Error> {
                let mut out = Vec::new();
                while let Some(v) = a.next_element::<Strict>()? {
                    out.push(v.0);
                }
                Ok(Strict(Value::Array(out)))
            }
            fn visit_map<A: MapAccess<'de>>(self, mut a: A) -> Result<Strict, A::Error> {
                let mut out = Map::new();
                while let Some((k, v)) = a.next_entry::<String, Strict>()? {
                    if out.insert(k, v.0).is_some() {
                        return Err(de::Error::custom("DUPLICATE_KEY"));
                    }
                }
                Ok(Strict(Value::Object(out)))
            }
        }
        d.deserialize_any(V)
    }
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Action {
    pub id: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub preconditions: Vec<(usize, String, u8)>,
    pub permission: Vec<(usize, String, u8)>,
    pub effects: Vec<(usize, u8)>,
    pub environment_cost: u32,
    pub policy_cost: u32,
    #[serde(deserialize_with = "required_binding")]
    pub binding: Option<Binding>,
}

fn required_binding<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Binding>, D::Error> {
    Option::<Binding>::deserialize(d)
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Binding {
    pub method: String,
    pub arguments: BTreeMap<String, Value>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Schema {
    pub method: String,
    pub required: BTreeMap<String, Rule>,
    pub additional_properties: bool,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Rule {
    #[serde(rename = "enum")]
    pub options: Option<Vec<Value>>,
    #[serde(rename = "type")]
    pub kind: Option<String>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Clock {
    pub slot: usize,
    pub maximum: u8,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scheduled {
    pub at: u8,
    pub when: Vec<(usize, String, u8)>,
    pub effects: Vec<(usize, u8)>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Geometry {
    pub side: usize,
    pub walls: Vec<u8>,
}

#[derive(Clone, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RequestBinding {
    SlotValue {
        slot: usize,
    },
    SlotMap {
        slot: usize,
        mapping: BTreeMap<String, u8>,
    },
    Predicate {
        slots: Vec<usize>,
        clauses: Vec<(usize, String, u8)>,
    },
    CaseTable {
        slots: Vec<usize>,
        table: Vec<(Vec<u8>, u8)>,
    },
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RequestSpec {
    pub id: String,
    pub cost: u32,
    pub reply_domain: Vec<u8>,
    pub binding: RequestBinding,
    #[serde(default)]
    pub permission: Vec<(usize, String, u8)>,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Frame {
    pub schema_profile: Option<String>,
    pub convention: Option<String>,
    pub lane: String,
    pub slots: Vec<String>,
    pub domains: Vec<Vec<u8>>,
    pub goal: Vec<(usize, String, u8)>,
    pub actions: Vec<Action>,
    pub observation: BTreeMap<String, u8>,
    pub complete_slots: Vec<String>,
    pub offered_actions: Vec<String>,
    pub validity: Option<String>,
    pub clock: Option<Clock>,
    #[serde(default)]
    pub scheduled: Vec<Scheduled>,
    pub api_schema: Option<Schema>,
    pub geometry: Option<Geometry>,
    pub graph_edges: Option<Vec<(u8, u8)>>,
    pub requests: Option<Vec<RequestSpec>>,
    pub budget: Option<u32>,
    pub depth_cap: Option<u32>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Row {
    pub root_id: String,
    pub view: u8,
    pub input_text: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WithheldFrame {
    schema_profile: String,
    convention: String,
    lane: String,
    symbol_table: SymbolTable,
    declarations: Declarations,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SymbolTable {
    slots: Vec<(String, usize, String)>,
    actions: Vec<(String, String)>,
    requests: Vec<(String, String)>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Declarations {
    slot_domains: Vec<(String, Vec<u8>)>,
    observed: Vec<(String, u8)>,
    goal_clauses: Vec<(String, String, u8)>,
    action_specs: Vec<WithheldAction>,
    offered_refs: Vec<String>,
    request_specs: Vec<WithheldRequest>,
    budget: u32,
    depth_cap: u32,
    validity: Option<String>,
    clock: Option<WithheldClock>,
    #[serde(default)]
    scheduled: Vec<WithheldScheduled>,
    api_schema: Option<Schema>,
    geometry: Option<Geometry>,
    graph_edges: Option<Vec<(u8, u8)>>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WithheldAction {
    #[serde(rename = "ref")]
    act_ref: String,
    #[serde(rename = "type")]
    kind: String,
    preconditions: Vec<(String, String, u8)>,
    permission: Vec<(String, String, u8)>,
    effects: Vec<(String, u8)>,
    environment_cost: u32,
    policy_cost: u32,
    #[serde(deserialize_with = "required_binding")]
    binding: Option<Binding>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WithheldClock {
    slot_ref: String,
    maximum: u8,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WithheldScheduled {
    at: u8,
    when: Vec<(String, String, u8)>,
    effects: Vec<(String, u8)>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WithheldRequest {
    #[serde(rename = "ref")]
    req_ref: String,
    cost: u32,
    reply_domain: Vec<u8>,
    binding: WithheldRequestBinding,
    #[serde(default)]
    permission: Vec<(String, String, u8)>,
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum WithheldRequestBinding {
    SlotValue {
        slot_ref: String,
    },
    SlotMap {
        slot_ref: String,
        mapping: BTreeMap<String, u8>,
    },
    Predicate {
        slot_refs: Vec<String>,
        clauses: Vec<(String, String, u8)>,
    },
    CaseTable {
        slot_refs: Vec<String>,
        table: Vec<(Vec<u8>, u8)>,
    },
}

fn decode_withheld(value: Value) -> Result<Frame> {
    let wf: WithheldFrame = serde_json::from_value(value)?;
    ensure!(wf.convention == CONV_WITHHELD, "CONVENTION_MISMATCH");
    ensure!(wf.schema_profile == SCHEMA_V5_INQUIRY, "WITHHELD_PROFILE");

    let n = wf.symbol_table.slots.len();
    ensure!((1..=MAX_SLOTS).contains(&n), "STATE_WIDTH");
    let mut slots = vec![String::new(); n];
    let mut slot_seen = vec![false; n];
    let mut slot_map = hashbrown::HashMap::new();
    for (sym, idx, name) in &wf.symbol_table.slots {
        ensure!(*idx < n && !slot_seen[*idx], "SYMBOL_SLOT_INDEX");
        ensure!(slot_map.insert(sym.clone(), *idx).is_none(), "SYMBOL_SLOT_DUP");
        slot_seen[*idx] = true;
        slots[*idx] = name.clone();
    }

    let mut act_map = hashbrown::HashMap::new();
    for (sym, id) in &wf.symbol_table.actions {
        ensure!(act_map.insert(sym.clone(), id.clone()).is_none(), "SYMBOL_ACTION_DUP");
    }

    let mut req_map = hashbrown::HashMap::new();
    for (sym, id) in &wf.symbol_table.requests {
        ensure!(req_map.insert(sym.clone(), id.clone()).is_none(), "SYMBOL_REQUEST_DUP");
    }

    let resolve_slot = |s: &str| -> Result<usize> {
        slot_map
            .get(s)
            .copied()
            .ok_or_else(|| anyhow::anyhow!("UNKNOWN_SLOT_SYMBOL"))
    };

    let mut domains = vec![Vec::new(); n];
    let mut dom_seen = vec![false; n];
    for (sym, dom) in wf.declarations.slot_domains {
        let idx = resolve_slot(&sym)?;
        ensure!(!dom_seen[idx], "DUP_SLOT_DOMAIN");
        dom_seen[idx] = true;
        domains[idx] = dom;
    }
    ensure!(dom_seen.iter().all(|x| *x), "MISSING_SLOT_DOMAIN");

    let mut observation = BTreeMap::new();
    let mut complete_nums = Vec::new();
    for (sym, val) in wf.declarations.observed {
        let idx = resolve_slot(&sym)?;
        ensure!(
            observation.insert(idx.to_string(), val).is_none(),
            "DUP_OBSERVED_SLOT"
        );
        complete_nums.push(idx);
    }
    complete_nums.sort_unstable();
    let complete_slots = complete_nums.into_iter().map(|i| i.to_string()).collect();

    let decode_clauses = |cs: Vec<(String, String, u8)>| -> Result<Vec<(usize, String, u8)>> {
        cs.into_iter()
            .map(|(s, op, v)| Ok((resolve_slot(&s)?, op, v)))
            .collect()
    };
    let decode_effects = |es: Vec<(String, u8)>| -> Result<Vec<(usize, u8)>> {
        es.into_iter()
            .map(|(s, v)| Ok((resolve_slot(&s)?, v)))
            .collect()
    };

    let goal = decode_clauses(wf.declarations.goal_clauses)?;
    let mut actions = Vec::with_capacity(wf.declarations.action_specs.len());
    for wa in wf.declarations.action_specs {
        let id = act_map
            .get(&wa.act_ref)
            .cloned()
            .ok_or_else(|| anyhow::anyhow!("UNKNOWN_ACTION_SYMBOL"))?;
        actions.push(Action {
            id,
            kind: wa.kind,
            preconditions: decode_clauses(wa.preconditions)?,
            permission: decode_clauses(wa.permission)?,
            effects: decode_effects(wa.effects)?,
            environment_cost: wa.environment_cost,
            policy_cost: wa.policy_cost,
            binding: wa.binding,
        });
    }
    actions.sort_by(|a, b| a.id.cmp(&b.id));

    let mut offered_actions = Vec::with_capacity(wf.declarations.offered_refs.len());
    for sym in wf.declarations.offered_refs {
        let id = act_map
            .get(&sym)
            .cloned()
            .ok_or_else(|| anyhow::anyhow!("UNKNOWN_OFFERED_SYMBOL"))?;
        offered_actions.push(id);
    }

    let mut requests = Vec::with_capacity(wf.declarations.request_specs.len());
    for wr in wf.declarations.request_specs {
        let id = req_map
            .get(&wr.req_ref)
            .cloned()
            .ok_or_else(|| anyhow::anyhow!("UNKNOWN_REQUEST_SYMBOL"))?;
        let binding = match wr.binding {
            WithheldRequestBinding::SlotValue { slot_ref } => RequestBinding::SlotValue {
                slot: resolve_slot(&slot_ref)?,
            },
            WithheldRequestBinding::SlotMap { slot_ref, mapping } => RequestBinding::SlotMap {
                slot: resolve_slot(&slot_ref)?,
                mapping,
            },
            WithheldRequestBinding::Predicate { slot_refs, clauses } => RequestBinding::Predicate {
                slots: slot_refs
                    .iter()
                    .map(|s| resolve_slot(s))
                    .collect::<Result<Vec<_>>>()?,
                clauses: decode_clauses(clauses)?,
            },
            WithheldRequestBinding::CaseTable { slot_refs, table } => RequestBinding::CaseTable {
                slots: slot_refs
                    .iter()
                    .map(|s| resolve_slot(s))
                    .collect::<Result<Vec<_>>>()?,
                table,
            },
        };
        requests.push(RequestSpec {
            id,
            cost: wr.cost,
            reply_domain: wr.reply_domain,
            binding,
            permission: decode_clauses(wr.permission)?,
        });
    }
    requests.sort_by(|a, b| a.id.cmp(&b.id));

    let clock = match wf.declarations.clock {
        Some(c) => Some(Clock {
            slot: resolve_slot(&c.slot_ref)?,
            maximum: c.maximum,
        }),
        None => None,
    };
    let mut scheduled = Vec::with_capacity(wf.declarations.scheduled.len());
    for ws in wf.declarations.scheduled {
        scheduled.push(Scheduled {
            at: ws.at,
            when: decode_clauses(ws.when)?,
            effects: decode_effects(ws.effects)?,
        });
    }

    Ok(Frame {
        schema_profile: Some(wf.schema_profile),
        convention: Some(wf.convention),
        lane: wf.lane,
        slots,
        domains,
        goal,
        actions,
        observation,
        complete_slots,
        offered_actions,
        validity: wf.declarations.validity,
        clock,
        scheduled,
        api_schema: wf.declarations.api_schema,
        geometry: wf.declarations.geometry,
        graph_edges: wf.declarations.graph_edges,
        requests: Some(requests),
        budget: Some(wf.declarations.budget),
        depth_cap: Some(wf.declarations.depth_cap),
    })
}

pub fn parse(text: &str, view: u8) -> Result<Frame> {
    let value = match view {
        0 => serde_json::from_str::<Strict>(text)?.0,
        1 => {
            let mut map = Map::new();
            for line in text.lines() {
                let (k, v) = line
                    .split_once('\t')
                    .ok_or_else(|| anyhow::anyhow!("TYPED_LINE"))?;
                ensure!(
                    map.insert(k.into(), serde_json::from_str::<Strict>(v)?.0)
                        .is_none(),
                    "DUPLICATE_KEY"
                );
            }
            Value::Object(map)
        }
        _ => bail!("UNKNOWN_RENDERER"),
    };
    let is_withheld = value
        .get("convention")
        .and_then(|v| v.as_str())
        .is_some_and(|c| c == CONV_WITHHELD);
    let f = if is_withheld {
        decode_withheld(value)?
    } else {
        serde_json::from_value(value)?
    };
    f.validate()?;
    Ok(f)
}

impl Frame {
    pub fn effective_profile(&self) -> &str {
        self.schema_profile.as_deref().unwrap_or(SCHEMA_V4_COMPAT)
    }

    pub fn validate(&self) -> Result<()> {
        let profile = self.effective_profile();
        ensure!(
            profile == SCHEMA_V4_COMPAT || profile == SCHEMA_V5_INQUIRY,
            "UNKNOWN_SCHEMA_PROFILE"
        );
        if let Some(conv) = &self.convention {
            ensure!(
                conv == CONV_CANONICAL || conv == CONV_WITHHELD,
                "UNKNOWN_CONVENTION"
            );
        }
        let n = self.slots.len();
        let max_w = if profile == SCHEMA_V4_COMPAT {
            16
        } else {
            MAX_SLOTS
        };
        ensure!(
            (1..=max_w).contains(&n) && self.domains.len() == n,
            "STATE_WIDTH"
        );
        ensure!(self.actions.len() <= u16::MAX as usize, "ACTION_CAP");
        let mut names = hashbrown::HashSet::new();
        for name in &self.slots {
            ensure!(names.insert(name), "DUPLICATE_SLOT");
        }
        for d in &self.domains {
            ensure!(
                !d.is_empty()
                    && d.iter().copied().collect::<hashbrown::HashSet<_>>().len() == d.len(),
                "DOMAIN"
            );
        }
        let clause = |cs: &[(usize, String, u8)]| -> Result<()> {
            for (s, op, _) in cs {
                ensure!(*s < n && (op == "eq" || op == "ne"), "CLAUSE_ABI");
            }
            Ok(())
        };
        let effects = |es: &[(usize, u8)]| -> Result<()> {
            for (s, v) in es {
                ensure!(*s < n && self.domains[*s].contains(v), "EFFECT_DOMAIN");
            }
            Ok(())
        };
        clause(&self.goal)?;
        let mut ids = hashbrown::HashSet::new();
        for a in &self.actions {
            ensure!(
                ids.insert(&a.id) && !a.id.is_empty() && !a.kind.is_empty(),
                "ACTION_ID"
            );
            ensure!(a.environment_cost > 0, "NONPOSITIVE_ENVIRONMENT_COST");
            clause(&a.preconditions)?;
            clause(&a.permission)?;
            effects(&a.effects)?;
            ensure!(
                a.binding.is_none() || self.api_schema.is_some(),
                "MISSING_API_SCHEMA"
            );
        }
        let mut offered = hashbrown::HashSet::new();
        for id in &self.offered_actions {
            ensure!(ids.contains(id) && offered.insert(id), "OFFERED_ID");
        }
        let mut visible = Vec::new();
        for (k, v) in &self.observation {
            let s = k.parse::<usize>()?;
            ensure!(
                s < n && k == &s.to_string() && self.domains[s].contains(v),
                "OBSERVATION_DOMAIN"
            );
            visible.push(s);
        }
        visible.sort_unstable();
        ensure!(
            self.complete_slots == visible.iter().map(ToString::to_string).collect::<Vec<_>>(),
            "VISIBLE_MASK"
        );
        match self.validity.as_deref() {
            None => (),
            Some("distinct") => ensure!(n == 2, "DISTINCT_WIDTH"),
            Some("distinct_01") => ensure!(n >= 2, "DISTINCT01_WIDTH"),
            Some("sudoku4") => ensure!(
                n == 16 && self.domains.iter().flatten().all(|v| *v <= 4),
                "SUDOKU_WIDTH"
            ),
            _ => bail!("UNKNOWN_VALIDITY"),
        }
        if let Some(c) = &self.clock {
            ensure!(
                c.slot < n && self.domains[c.slot].contains(&c.maximum),
                "CLOCK_ABI"
            );
        }
        ensure!(
            self.scheduled.is_empty() || self.clock.is_some(),
            "SCHEDULE_WITHOUT_CLOCK"
        );
        for e in &self.scheduled {
            clause(&e.when)?;
            effects(&e.effects)?;
        }
        if let Some(s) = &self.api_schema {
            ensure!(!s.additional_properties, "UNSUPPORTED_OPEN_SCHEMA");
            for r in s.required.values() {
                ensure!(
                    matches!(r.kind.as_deref(), None | Some("bool") | Some("str") | Some("int")),
                    "UNSUPPORTED_API_TYPE"
                );
            }
        }
        if let Some(g) = &self.geometry {
            ensure!(
                g.side > 0 && g.walls.iter().all(|v| (*v as usize) < g.side * g.side),
                "GEOMETRY"
            );
        }
        if let Some(es) = &self.graph_edges {
            ensure!(
                es.iter()
                    .all(|(a, b)| self.domains[0].contains(a) && self.domains[0].contains(b)),
                "GRAPH_DESCRIPTOR"
            );
        }
        if profile == SCHEMA_V4_COMPAT {
            ensure!(
                self.requests.is_none() && self.budget.is_none() && self.depth_cap.is_none(),
                "V5_FIELDS_IN_V4_COMPAT"
            );
        } else {
            let reqs = self
                .requests
                .as_ref()
                .ok_or_else(|| anyhow::anyhow!("MISSING_REQUESTS"))?;
            ensure!(
                self.budget.is_some() && self.depth_cap.is_some(),
                "MISSING_BUDGET_OR_DEPTH_CAP"
            );
            let mut req_ids = hashbrown::HashSet::new();
            for r in reqs {
                ensure!(!r.id.is_empty() && req_ids.insert(&r.id), "REQUEST_ID");
                ensure!(r.cost > 0, "NONPOSITIVE_REQUEST_COST");
                ensure!(
                    !r.reply_domain.is_empty()
                        && r.reply_domain
                            .iter()
                            .copied()
                            .collect::<hashbrown::HashSet<_>>()
                            .len()
                            == r.reply_domain.len(),
                    "REQUEST_REPLY_DOMAIN"
                );
                clause(&r.permission)?;
                match &r.binding {
                    RequestBinding::SlotValue { slot } => {
                        ensure!(*slot < n, "REQUEST_SLOT");
                        for v in &self.domains[*slot] {
                            ensure!(r.reply_domain.contains(v), "REQUEST_REPLY_COVERAGE");
                        }
                    }
                    RequestBinding::SlotMap { slot, mapping } => {
                        ensure!(*slot < n, "REQUEST_SLOT");
                        for v in &self.domains[*slot] {
                            let mv = mapping
                                .get(&v.to_string())
                                .ok_or_else(|| anyhow::anyhow!("REQUEST_MAP_INCOMPLETE"))?;
                            ensure!(r.reply_domain.contains(mv), "REQUEST_REPLY_COVERAGE");
                        }
                    }
                    RequestBinding::Predicate { slots, clauses } => {
                        ensure!(slots.iter().all(|s| *s < n), "REQUEST_SLOT");
                        clause(clauses)?;
                        ensure!(
                            r.reply_domain.contains(&0) && r.reply_domain.contains(&1),
                            "REQUEST_PREDICATE_DOMAIN"
                        );
                    }
                    RequestBinding::CaseTable { slots, table } => {
                        ensure!(slots.iter().all(|s| *s < n), "REQUEST_SLOT");
                        for (k, v) in table {
                            ensure!(
                                k.len() == slots.len() && r.reply_domain.contains(v),
                                "REQUEST_CASE_TABLE"
                            );
                        }
                    }
                }
            }
        }
        Ok(())
    }

    pub fn binding_valid(&self, a: &Action) -> bool {
        let Some(b) = &a.binding else {
            return true;
        };
        let s = self.api_schema.as_ref().unwrap();
        b.method == s.method
            && b.arguments.len() == s.required.len()
            && s.required.iter().all(|(k, r)| {
                b.arguments.get(k).is_some_and(|v| {
                    let enum_ok = r.options.as_ref().is_none_or(|xs| xs.contains(v));
                    let type_ok = match r.kind.as_deref() {
                        None => true,
                        Some("bool") => v.is_boolean(),
                        Some("str") => v.is_string(),
                        Some("int") => v.is_i64() || v.is_u64(),
                        _ => false,
                    };
                    enum_ok && type_ok
                })
            })
    }
}
