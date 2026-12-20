//! Assertion ledger, admitted evidence, and guarded admission (contract section 11).
//!
//! Assertions and admitted evidence are separate stores. `ASSERT` records an assertion and admits
//! nothing (defect D09 would collapse the two). Evidence enters only through `admit`, which checks
//! everything before any mutation. Admission is replay-idempotent per (context, receipt).

use std::collections::BTreeMap;

use crate::algebra::Status;
use crate::canon::tagged;
use crate::error::{Class, Error};
use crate::ident::check_identifier;
use crate::registry::Registry;
use crate::validate::{validate_closed, ClosedProposition};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AssertionRecord {
    pub id: String,
    pub canonical: String,
    pub generation: u64,
    pub provenance: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AdmittedRecord {
    /// Context-local evidence sequence, starting at 1.
    pub sequence: u64,
    /// Canonical ground atom (the evidence key).
    pub key: String,
    pub positive: bool,
    pub receipt: String,
    pub source: String,
    pub generation: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Receipt {
    digest: String,
    sequence: u64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ContextState {
    assertions: Vec<AssertionRecord>,
    admitted: Vec<AdmittedRecord>,
    receipts: BTreeMap<String, Receipt>,
    evidence_generation: u64,
}

impl ContextState {
    pub fn evidence_generation(&self) -> u64 {
        self.evidence_generation
    }

    pub fn assertions(&self) -> &[AssertionRecord] {
        &self.assertions
    }

    pub fn admitted(&self) -> &[AdmittedRecord] {
        &self.admitted
    }

    /// Receipt keys with their content digests, in key order. Inspection only.
    pub fn receipts(&self) -> Vec<(&str, &str)> {
        self.receipts
            .iter()
            .map(|(k, r)| (k.as_str(), r.digest.as_str()))
            .collect()
    }

    /// Status of one ground key using only records with sequence at most `at`.
    pub fn status(&self, key: &str, at: u64) -> Status {
        let mut s = Status::UNKNOWN;
        for r in &self.admitted {
            if r.sequence > at {
                break;
            }
            if r.key == key {
                if r.positive {
                    s.pos = true;
                } else {
                    s.neg = true;
                }
            }
        }
        s
    }
}

/// One admission request. Grouped to keep the guarded operation's inputs in one value.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AdmitRequest<'a> {
    pub context: &'a str,
    pub receipt: &'a str,
    pub positive: bool,
    pub atom: &'a str,
    pub generation: u64,
    pub source: &'a str,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Admission {
    Accepted { sequence: u64 },
    Replayed { sequence: u64 },
}

/// Trusted harness capability (GR-00 hardening amendment 02, section 4). `Store::admit` requires one.
///
/// It is obtained only through [`TrustedHarness::acquire`], the documented trust root of the K0
/// harness. It is a type-level boundary, not a credential and not authentication: the crate cannot
/// authenticate its caller. The `owner:<label>` source text is recorded in receipts as a label only.
/// Ordinary `prepare_assertion`, `record_assertion`, `ask` and `find` never take a capability.
///
/// ```compile_fail,E0061
/// use grimoire_k0::{Registry, Store};
/// use grimoire_k0::store::AdmitRequest;
/// let reg = Registry::new();
/// let mut store = Store::default();
/// // Admission without a TrustedHarness does not type-check.
/// let _ = store.admit(&reg, &AdmitRequest { context: "c", receipt: "r", positive: true,
///     atom: "(true)", generation: 0, source: "owner:x" });
/// ```
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrustedHarness {
    label: String,
}

impl TrustedHarness {
    /// Acquires the capability for one harness run. The label is recorded for audit only.
    pub fn acquire(label: &str) -> TrustedHarness {
        TrustedHarness {
            label: label.to_string(),
        }
    }

    pub fn label(&self) -> &str {
        &self.label
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Store {
    contexts: BTreeMap<String, ContextState>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Source {
    Owner(String),
    Assertion(String),
}

fn bad_source() -> Error {
    Error::new(Class::AdmissionRejected, "BAD_SOURCE")
}

fn parse_source(text: &str) -> Result<Source, Error> {
    if let Some(label) = text.strip_prefix("owner:") {
        check_identifier(label).map_err(|_| bad_source())?;
        return Ok(Source::Owner(label.to_string()));
    }
    if let Some(id) = text.strip_prefix("assertion:") {
        check_identifier(id).map_err(|_| bad_source())?;
        return Ok(Source::Assertion(id.to_string()));
    }
    Err(bad_source())
}

fn receipt_digest(
    context: &str,
    receipt: &str,
    positive: bool,
    canonical: &str,
    source: &str,
    generation: u64,
) -> String {
    let polarity = if positive { "positive" } else { "negative" };
    tagged(
        "grimoire.receipt.v2",
        &format!("{context}\n{receipt}\n{polarity}\n{canonical}\n{source}\n{generation}"),
    )
}

impl Store {
    pub fn context(&self, ctx: &str) -> Option<&ContextState> {
        self.contexts.get(ctx)
    }

    /// Validates an assertion at the latest published generation, without any state change.
    pub fn prepare_assertion(
        reg: &Registry,
        ctx: &str,
        src: &str,
    ) -> Result<ClosedProposition, Error> {
        validate_closed(src, reg.snapshot(reg.latest())?, ctx)
    }

    /// Records a prepared assertion. Admits no evidence. Returns the assertion identifier `A<n>`.
    pub fn record_assertion(&mut self, cp: &ClosedProposition, provenance: &str) -> String {
        let state = self.contexts.entry(cp.context().to_string()).or_default();
        let id = format!("A{}", state.assertions.len() + 1);
        state.assertions.push(AssertionRecord {
            id: id.clone(),
            canonical: cp.canonical().to_string(),
            generation: cp.generation(),
            provenance: provenance.to_string(),
        });
        id
    }

    /// Guarded admission. Every check runs before the first mutation.
    ///
    /// The atom must be a closed `REL` or `TYPE` proposition (`NOT_GROUND_ATOMIC`). The source is
    /// `owner:<label>` or `assertion:<id>`. An assertion source must exist in the same context, with
    /// the same registry generation and the same canonical proposition (`SOURCE_MISMATCH`).
    /// A receipt key already seen with the same content digest is `REPLAYED`. With a different
    /// digest it is `RECEIPT_CONFLICT`. Requires a [`TrustedHarness`] (amendment 02, section 4).
    pub fn admit(
        &mut self,
        _harness: &TrustedHarness,
        reg: &Registry,
        req: &AdmitRequest<'_>,
    ) -> Result<Admission, Error> {
        let AdmitRequest {
            context: ctx,
            receipt,
            positive,
            atom: atom_src,
            generation,
            source: source_text,
        } = *req;
        check_identifier(receipt)
            .map_err(|_| Error::new(Class::AdmissionRejected, "BAD_RECEIPT"))?;
        let atom = validate_closed(atom_src, reg.snapshot(generation)?, ctx)?;
        if !matches!(
            atom.prop(),
            crate::ir::Prop::Rel { .. } | crate::ir::Prop::Type { .. }
        ) {
            return Err(Error::new(Class::AdmissionRejected, "NOT_GROUND_ATOMIC"));
        }
        let source = parse_source(source_text)?;
        if let Source::Assertion(id) = &source {
            let matched = self
                .contexts
                .get(ctx)
                .and_then(|s| s.assertions.iter().find(|a| a.id == *id))
                .is_some_and(|a| {
                    a.generation == atom.generation() && a.canonical == atom.canonical()
                });
            if !matched {
                return Err(Error::new(Class::AdmissionRejected, "SOURCE_MISMATCH"));
            }
        }
        let digest = receipt_digest(
            ctx,
            receipt,
            positive,
            atom.canonical(),
            source_text,
            atom.generation(),
        );
        let state = self.contexts.entry(ctx.to_string()).or_default();
        if let Some(seen) = state.receipts.get(receipt) {
            return if seen.digest == digest {
                Ok(Admission::Replayed {
                    sequence: seen.sequence,
                })
            } else {
                Err(Error::new(Class::AdmissionRejected, "RECEIPT_CONFLICT"))
            };
        }
        let sequence = state.evidence_generation + 1;
        state.admitted.push(AdmittedRecord {
            sequence,
            key: atom.canonical().to_string(),
            positive,
            receipt: receipt.to_string(),
            source: source_text.to_string(),
            generation: atom.generation(),
        });
        state
            .receipts
            .insert(receipt.to_string(), Receipt { digest, sequence });
        state.evidence_generation = sequence;
        Ok(Admission::Accepted { sequence })
    }
}
