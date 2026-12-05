use super::{Atom, Facet, Finding, Predicate, Side};

fn unique(atoms: &[Atom], side: Side, predicate: Predicate) -> Option<&Atom> {
    let mut rows = atoms
        .iter()
        .filter(|row| row.side == side && row.predicate == predicate);
    let first = rows.next()?;
    rows.all(|row| row.arguments == first.arguments && row.negative == first.negative)
        .then_some(first)
}

fn arg<'a>(atom: &'a Atom, role: &str) -> &'a str {
    atom.arguments
        .iter()
        .find(|(name, _)| *name == role)
        .map_or("", |(_, value)| value)
}

fn record(facet: Facet, outcome: &'static str, statement: String, atoms: &[&Atom]) -> Finding {
    Finding {
        facet,
        outcome,
        statement,
        claim_ids: atoms.iter().map(|atom| atom.id).collect(),
    }
}

pub(super) fn finding(facet: Facet, subject: &str, atoms: &[Atom]) -> Finding {
    let before = |kind| unique(atoms, Side::Before, kind);
    let after = |kind| unique(atoms, Side::After, kind);
    match facet {
        Facet::Implementation => {
            if let (None, Some(header), Some(path), Some(limit), Some(gate)) = (
                before(Predicate::FirstProducer),
                after(Predicate::FirstProducer),
                after(Predicate::ProducerPath),
                after(Predicate::FutureCapture),
                after(Predicate::DatasetGate),
            ) {
                return record(
                    facet,
                    "REPORTED_CHANGE",
                    format!(
                        "The later record reports a first end-to-end producer for {subject}. It accepts {} in {}. The {} freezes {}, appends {}, commits {} and opens {}. This opens future task capture only.",
                        arg(path, "eligible_memberships"),
                        arg(path, "surface"),
                        arg(path, "actor"),
                        arg(path, "freezes"),
                        arg(path, "appends"),
                        arg(path, "commits"),
                        arg(path, "opens"),
                    ),
                    &[header, path, limit, gate],
                );
            }
        }
        Facet::DatasetReadiness => {
            if let Some(gate) = after(Predicate::DatasetGate) {
                let mut witnesses = vec![gate];
                let mut statement = format!(
                    "The reported dataset gate still requires {}. Whether it passed remains unestablished by this change record.",
                    arg(gate, "requirements"),
                );
                if let Some(count) = before(Predicate::HistoricalCensus) {
                    witnesses.push(count);
                    statement.push_str(&format!(
                        " The earlier audit records {} for {}. Current census and deployment remain unestablished.",
                        arg(count, "count"), arg(count, "population"),
                    ));
                }
                return record(facet, "UNESTABLISHED", statement, &witnesses);
            }
        }
        Facet::Prerequisites => {
            if let (Some(requirements), Some(contract), Some(trainer), Some(boundary)) = (
                before(Predicate::PromotionPrerequisites),
                after(Predicate::ModelContract),
                after(Predicate::IsolatedTrainer),
                after(Predicate::IntegrationBoundary),
            ) {
                return record(
                    facet,
                    "REPORTED_CHANGE",
                    format!(
                        "The earlier record required {}. The later record reports that {} supplies the model contract and {} demonstrates {}. The integration remains bounded by the separately stated scope.",
                        arg(requirements, "requirements"),
                        arg(contract, "artifact"),
                        arg(trainer, "trainer"),
                        arg(trainer, "capability"),
                    ),
                    &[requirements, contract, trainer, boundary],
                );
            }
        }
        Facet::Integration => {
            if let (Some(old), Some(new), Some(old_adoption), Some(new_adoption), Some(scope)) = (
                before(Predicate::IntegrationBoundary),
                after(Predicate::IntegrationBoundary),
                before(Predicate::Adoption),
                after(Predicate::Adoption),
                after(Predicate::WorkloadScope),
            ) && old.arguments == new.arguments
                && old_adoption.arguments == new_adoption.arguments
            {
                let mut witnesses = vec![old, new, old_adoption, new_adoption, scope];
                witnesses.extend(after(Predicate::WorkloadExclusion));
                return record(
                    facet,
                    "NO_SUPPORTED_CHANGE",
                    format!(
                        "Both records describe {subject} as {}, with {} outside that boundary. The recorded adoption remains scoped to {}.",
                        arg(new, "inside"),
                        arg(new, "outside"),
                        arg(scope, "scope"),
                    ),
                    &witnesses,
                );
            }
        }
        Facet::Construction => {
            if let (Some(proposal), Some(disposition), Some(limits)) = (
                before(Predicate::ProposedBuild),
                after(Predicate::ConstructionDisposition),
                after(Predicate::ConstructionVisibility),
            ) {
                let mut witnesses = vec![proposal, disposition, limits];
                witnesses.extend(before(Predicate::ConstructionTarget));
                witnesses.extend(atoms.iter().filter(|a| {
                    a.side == Side::After
                        && a.predicate == Predicate::ReceiptField
                        && matches!(
                            arg(a, "field"),
                            "FULL_CORPUS_BUILD_COMPLETE"
                                | "ALL_SERIALIZED_ROOT_REPLAY"
                                | "FULL_CLEAN_RECONSTRUCTION"
                        )
                }));
                return record(
                    facet,
                    "REPORTED_CHANGE",
                    format!(
                        "The earlier record proposes construction for {subject}. The later record reports a {} and attainment of the full {} construction target.",
                        arg(disposition, "status"),
                        arg(disposition, "attained_target"),
                    ),
                    &witnesses,
                );
            }
        }
        Facet::QualificationLimits => {
            if let Some(visible) = after(Predicate::ConstructionVisibility) {
                let mut witnesses = vec![visible];
                witnesses.extend(after(Predicate::VerificationAttribution));
                witnesses.extend(atoms.iter().filter(|a| {
                    a.side == Side::After
                        && a.predicate == Predicate::ReceiptField
                        && matches!(
                            arg(a, "field"),
                            "OBSERVER_MODEL_CONTACT"
                                | "EXTERNAL_RELEASED_ROWS_IMPORTED"
                                | "UNTOUCHED_CONFIRMATION_ELIGIBLE"
                        )
                }));
                return record(
                    facet,
                    "BOUNDED_BY_SOURCE",
                    format!(
                        "The report describes {} and zero learned-model results. Its transfer scope is {}. External release or governing approval remains unestablished.",
                        arg(visible, "visibility"),
                        arg(visible, "transfer_scope"),
                    ),
                    &witnesses,
                );
            }
        }
    }
    record(
        facet,
        "UNESTABLISHED",
        "This facet lacks a complete, unambiguous set of interpreted source statements.".into(),
        &[],
    )
}
