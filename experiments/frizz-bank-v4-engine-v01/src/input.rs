//! Public-only ABI. Unknown fields and duplicate keys fail closed.
use anyhow::{Result, bail, ensure};
use serde::{
    Deserialize, Deserializer,
    de::{self, MapAccess, SeqAccess, Visitor},
};
use serde_json::{Map, Value};
use std::{collections::BTreeMap, fmt};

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
#[serde(deny_unknown_fields)]
pub struct Frame {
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
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Row {
    pub root_id: String,
    pub view: u8,
    pub input_text: String,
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
    let f: Frame = serde_json::from_value(value)?;
    f.validate()?;
    Ok(f)
}
impl Frame {
    pub fn validate(&self) -> Result<()> {
        let n = self.slots.len();
        ensure!(
            (1..=16).contains(&n) && self.domains.len() == n,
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
                    r.kind.is_none() || r.kind.as_deref() == Some("bool"),
                    "UNSUPPORTED_API_TYPE"
                );
            }
        }
        // Geometry/graph descriptors are descriptive; the supplied operators define transitions.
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
                    r.options.as_ref().is_none_or(|xs| xs.contains(v))
                        && (r.kind.as_deref() != Some("bool") || v.is_boolean())
                })
            })
    }
}
