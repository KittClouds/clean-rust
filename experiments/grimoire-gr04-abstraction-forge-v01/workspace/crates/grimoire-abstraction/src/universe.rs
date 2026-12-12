//! The bounded expanded-program universe shared by every arm (A1 section 2). Membership is a
//! property of the expanded program alone, so no library changes what is admissible.

use grimoire_k0::types::Type;

use crate::node::{Node, T};

#[derive(Debug, Clone, Default)]
pub struct Universe {
    /// Predicates `NAME@VERSION` with their roles.
    pub preds: Vec<(String, Vec<(String, Type)>)>,
    /// Ground terms (entity references and literals).
    pub terms: Vec<T>,
    /// Negation is admitted over atoms only.
    pub negation: bool,
    pub and: bool,
    pub or: bool,
    /// Quantifier domains; all have entity members.
    pub domains: Vec<String>,
    pub max_quantifiers: usize,
    /// Largest inline component cost of a member.
    pub max_size: usize,
    pub max_operands: usize,
}

impl Universe {
    /// Every argument tuple of the given types from the ground terms and `depth` bound variables.
    pub fn tuples(&self, types: &[Type], depth: usize) -> Vec<Vec<T>> {
        let mut out = vec![Vec::new()];
        for ty in types {
            let choices: Vec<T> = self
                .terms
                .iter()
                .filter(|t| t.ty() == *ty)
                .cloned()
                .chain((0..depth).filter(|_| *ty == Type::Entity).map(|i| T::Var(i, Type::Entity)))
                .collect();
            out = out
                .into_iter()
                .flat_map(|prefix| {
                    choices.iter().map(move |c| {
                        let mut p = prefix.clone();
                        p.push(c.clone());
                        p
                    })
                })
                .collect();
        }
        out
    }

    pub fn atoms(&self, depth: usize) -> Vec<Node> {
        let mut out = Vec::new();
        for (pred, roles) in &self.preds {
            let types: Vec<Type> = roles.iter().map(|r| r.1).collect();
            for tuple in self.tuples(&types, depth) {
                out.push(Node::Rel {
                    pred: pred.clone(),
                    args: roles.iter().map(|r| r.0.clone()).zip(tuple).collect(),
                });
            }
        }
        out
    }

    pub fn admits_atom(&self, n: &Node, depth: usize) -> bool {
        match n {
            Node::Rel { pred, args } => {
                self.preds.iter().any(|p| p.0 == *pred)
                    && args.iter().all(|(_, t)| match t {
                        T::Var(i, _) => *i < depth,
                        T::Param(..) => false,
                        ground => self.terms.contains(ground),
                    })
            }
            _ => false,
        }
    }
}
