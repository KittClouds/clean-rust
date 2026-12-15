//! Assertion ledger. History is append-only. Admitted evidence is a derived view over it.
//! Contract: `GR00-ARCHITECTURE-V01.md` section 3, `GR00-MATH-CONTRACT-V01.md` section 3.

use std::collections::BTreeMap;

use crate::algebra::Evidence;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Polarity {
    Positive,
    Negative,
}

/// One history entry. Entries are never removed or rewritten.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Record {
    pub sequence: u64,
    pub context: String,
    pub polarity: Polarity,
    pub predicate: String,
    pub arguments: Vec<String>,
}

#[derive(Debug, Default)]
pub struct Ledger {
    history: Vec<Record>,
    admitted: BTreeMap<(String, String, Vec<String>), Evidence>,
}

impl Ledger {
    /// Appends an assertion and updates the admitted view. Returns the sequence number.
    pub fn record(
        &mut self,
        context: &str,
        polarity: Polarity,
        predicate: &str,
        arguments: &[String],
    ) -> u64 {
        let sequence = self.history.len() as u64 + 1;
        self.history.push(Record {
            sequence,
            context: context.to_string(),
            polarity,
            predicate: predicate.to_string(),
            arguments: arguments.to_vec(),
        });
        let key = (
            context.to_string(),
            predicate.to_string(),
            arguments.to_vec(),
        );
        let current = self
            .admitted
            .get(&key)
            .copied()
            .unwrap_or(Evidence::UNKNOWN);
        let updated = match polarity {
            Polarity::Positive => Evidence::new(true, current.neg),
            Polarity::Negative => Evidence::new(current.pos, true),
        };
        self.admitted.insert(key, updated);
        sequence
    }

    /// Admitted evidence for a grounded atom. Absence gives UNKNOWN.
    pub fn evidence(&self, context: &str, predicate: &str, arguments: &[String]) -> Evidence {
        self.admitted
            .get(&(
                context.to_string(),
                predicate.to_string(),
                arguments.to_vec(),
            ))
            .copied()
            .unwrap_or(Evidence::UNKNOWN)
    }

    pub fn history(&self) -> &[Record] {
        &self.history
    }
}
