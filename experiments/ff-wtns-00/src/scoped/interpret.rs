use super::{Atom, Commitment, Predicate, Side, layout};
use crate::markdown::contains_phrase;

pub(super) struct Interpreter<'a> {
    subject: &'a str,
    subject_heading: bool,
    construction_report: bool,
    proposed_schedule: bool,
    producer_report: bool,
    narrow_adoption: bool,
}

struct Emit<'a> {
    atoms: &'a mut Vec<Atom>,
    span: usize,
    side: Side,
}

impl Emit<'_> {
    fn atom(
        &mut self,
        predicate: Predicate,
        commitment: Commitment,
        negative: bool,
        arguments: &[(&'static str, &str)],
    ) {
        self.atoms.push(Atom {
            id: self.atoms.len(),
            evidence_span_id: self.span,
            side: self.side,
            predicate,
            commitment,
            negative,
            arguments: arguments
                .iter()
                .map(|(role, value)| (*role, (*value).into()))
                .collect(),
        });
    }

    fn statement(&mut self, predicate: Predicate, arguments: &[(&'static str, &str)]) {
        self.atom(predicate, Commitment::SourceAssertion, false, arguments);
    }
}

fn sentence_end(text: &str) -> &str {
    text.split_once(". ")
        .map_or(text.trim_end_matches('.'), |(head, _)| head)
}

fn rest_after<'a>(text: &'a str, marker: &str) -> Option<&'a str> {
    text.split_once(marker).map(|(_, tail)| tail)
}

impl<'a> Interpreter<'a> {
    pub(super) fn new(subject: &'a str, subject_heading: bool) -> Self {
        Self {
            subject,
            subject_heading,
            construction_report: false,
            proposed_schedule: false,
            producer_report: false,
            narrow_adoption: false,
        }
    }

    pub(super) fn extract(
        &mut self,
        raw: &str,
        kind: layout::Kind,
        side: Side,
        span: usize,
        atoms: &mut Vec<Atom>,
    ) {
        let mut output = Emit { atoms, span, side };
        if kind == layout::Kind::StatusBlock && self.construction_report {
            for (key, value) in raw.lines().filter_map(layout::status_line) {
                output.atom(
                    Predicate::ReceiptField,
                    Commitment::ReportedReceipt,
                    value == "false",
                    &[("field", key), ("value", value)],
                );
            }
            return;
        }
        // A candidate-only config retains its documentary scope. This is
        // evidence about the described configuration, not a live read.
        if kind == layout::Kind::Literal && self.producer_related_config(raw) {
            output.statement(
                Predicate::CandidateProjection,
                &[
                    ("commit_policy", "candidate_only"),
                    ("no_topology_commit", "true"),
                    ("no_topology_writes", "true"),
                ],
            );
            return;
        }
        if kind != layout::Kind::Prose {
            return;
        }
        if self.proposed_schedule
            && raw.starts_with("| Partition |")
            && let Some(header) = raw.lines().next()
            && let Some(lanes) = rest_after(header, "Families across ")
                .and_then(|text| text.split_once(" lanes").map(|(lanes, _)| lanes))
            && !lanes.is_empty()
            && lanes.bytes().all(|c| c.is_ascii_digit())
            && let Some(row) = raw.lines().find(|line| line.starts_with("| **Total** |"))
            && let [_, _, _, families, views, ""] =
                row.split('|').map(str::trim).collect::<Vec<_>>()[..]
            && let Some((roots, views)) = views.trim_matches('*').split_once(" roots and ")
        {
            output.atom(
                Predicate::ProposedScale,
                Commitment::Proposed,
                false,
                &[
                    ("families", families.trim_matches('*')),
                    ("roots", roots),
                    ("primary_views", views),
                    ("lane_count", lanes),
                ],
            );
            self.proposed_schedule = false;
        }
        let mut prose = String::with_capacity(raw.len());
        for word in raw.split_whitespace() {
            if !prose.is_empty() {
                prose.push(' ');
            }
            prose.push_str(word);
        }
        let clause = prose.as_str();
        self.implementation(clause, &mut output);
        self.integration(clause, &mut output);
        self.construction(clause, &mut output);
    }

    fn producer_related_config(&self, raw: &str) -> bool {
        let mut lines = raw.lines().map(str::trim);
        let joined = lines
            .by_ref()
            .filter(|line| {
                matches!(
                    *line,
                    "commitPolicy = candidate_only"
                        | "noTopologyCommit = true"
                        | "noTopologyWrites = true"
                )
            })
            .collect::<Vec<_>>();
        joined
            == [
                "commitPolicy = candidate_only",
                "noTopologyCommit = true",
                "noTopologyWrites = true",
            ]
    }

    fn implementation(&mut self, text: &str, out: &mut Emit<'_>) {
        if let Some(path) = text
            .strip_prefix(self.subject)
            .and_then(|tail| tail.strip_prefix(" now has its first end-to-end producer."))
        {
            self.producer_report = true;
            out.statement(Predicate::FirstProducer, &[("subject", self.subject)]);
            let path = path.trim_start();
            if let Some((roles, steps)) = path.split_once(" can be accepted in ")
                && !roles.is_empty()
                && let Some((surface, mechanism)) = steps.split_once("; the ")
                && let Some((actor, operations)) = mechanism.split_once(" freezes ")
                && let Some((group, rest)) = operations.split_once(", appends ")
                && let Some((receipt, rest)) = rest.split_once(", commits ")
                && let Some((membership, horizon)) = rest.split_once(", and opens ")
                && !actor.is_empty()
            {
                out.statement(
                    Predicate::ProducerPath,
                    &[
                        ("eligible_memberships", roles),
                        ("surface", surface),
                        ("actor", actor),
                        ("freezes", group),
                        ("appends", receipt),
                        ("commits", membership),
                        ("opens", sentence_end(horizon)),
                    ],
                );
            }
            if text.contains("This opens future task capture only.") {
                out.statement(
                    Predicate::FutureCapture,
                    &[("scope", "future task capture only")],
                );
            }
        }
        if self.producer_report
            && let Some(requirements) =
                rest_after(text, "The frozen dataset gate still depends on ")
        {
            out.atom(
                Predicate::DatasetGate,
                Commitment::Requirement,
                false,
                &[("requirements", sentence_end(requirements))],
            );
        }
        if let Some(scope) = text
            .strip_prefix("No ")
            .and_then(|tail| tail.strip_suffix(" currently passes the launch gate."))
        {
            out.atom(
                Predicate::LaunchGate,
                Commitment::HistoricalMeasurement,
                true,
                &[("population", scope)],
            );
        }
        if let Some((task, qualification)) = text
            .strip_prefix("The preferred first task remains **")
            .and_then(|tail| tail.split_once("**, but "))
            && task == self.subject
        {
            out.statement(
                Predicate::PreferredTask,
                &[
                    ("task", task),
                    ("qualification", sentence_end(qualification)),
                ],
            );
        }
        if let Some((population, count)) = text
            .strip_prefix("Live authoritative ")
            .and_then(|tail| tail.split_once(": "))
            && population.ends_with("assignments")
        {
            let count = sentence_end(count);
            if count == "zero" || count.bytes().all(|c| c.is_ascii_digit()) {
                out.atom(
                    Predicate::HistoricalCensus,
                    Commitment::HistoricalMeasurement,
                    false,
                    &[("population", population), ("count", count)],
                );
            }
        }
        if let Some((producer, workflow)) =
            text.split_once(" and its first real producer are now implemented")
            && producer.starts_with("Phoenix Native ")
            && let Some((operator, capture)) = rest_after(workflow, "New ")
                .and_then(|tail| tail.split_once(" append their decision receipt before "))
            && let Some((before, after)) =
                capture.split_once(" and a censored execution observation after ")
        {
            out.statement(
                Predicate::ReceiptProducer,
                &[
                    ("producer", producer),
                    ("operator", operator),
                    ("decision_recorded_before", before),
                    ("censored_observation_after", sentence_end(after)),
                ],
            );
        }
        if let Some(objects) =
            rest_after(text, "not the historical counts above: no ").and_then(|tail| {
                tail.split_once(" was backfilled.")
                    .map(|(objects, _)| objects)
            })
        {
            out.atom(
                Predicate::NoBackfill,
                Commitment::SourceAssertion,
                true,
                &[("objects", objects)],
            );
        }
        if let Some(requirement) =
            rest_after(text, "Reward-complete research rows remain locked until ")
        {
            out.atom(
                Predicate::RewardGate,
                Commitment::Requirement,
                false,
                &[("requirement", sentence_end(requirement))],
            );
        }
        if let Some(obligation) = rest_after(
            text,
            "Graph-truth commit outcomes are authoritative. Episode continuity classes and projections are currently compiler candidates. Operator review signals represent a human preference unless ",
        ) {
            out.atom(
                Predicate::PreferenceAuthority,
                Commitment::Requirement,
                false,
                &[
                    ("authoritative", "graph-truth commit outcomes"),
                    ("projection", "compiler candidates"),
                    ("preference_unless", sentence_end(obligation)),
                ],
            );
        }
    }

    fn integration(&mut self, text: &str, out: &mut Emit<'_>) {
        if let Some((product, scope)) = text
            .strip_prefix("Adopt **")
            .and_then(|tail| tail.strip_suffix('.'))
            .and_then(|tail| tail.split_once("** for "))
            && contains_phrase(product, self.subject)
        {
            self.narrow_adoption = true;
            out.atom(
                Predicate::Adoption,
                Commitment::DecisionRecorded,
                false,
                &[("product", product), ("scope", scope)],
            );
        }
        if self.narrow_adoption
            && let Some(scope) = text.strip_prefix("This is a narrow decision for ")
        {
            out.statement(Predicate::WorkloadScope, &[("scope", sentence_end(scope))]);
            if let Some(exclusions) = rest_after(scope, "It is not a claim that ")
                && let Some(requirement) = rest_after(exclusions, "Those require ")
            {
                out.atom(
                    Predicate::WorkloadExclusion,
                    Commitment::Requirement,
                    true,
                    &[
                        ("excluded_claim", sentence_end(exclusions)),
                        ("requirement", sentence_end(requirement)),
                    ],
                );
            }
        }
        let Some(boundary) = text
            .strip_prefix(self.subject)
            .and_then(|tail| tail.strip_prefix(" is intentionally integrated as "))
        else {
            return;
        };
        let Some((inside, outside)) = sentence_end(boundary).split_once(", not as ") else {
            return;
        };
        out.statement(
            Predicate::IntegrationBoundary,
            &[("inside", inside), ("outside", outside)],
        );
        if let Some(requirements) = rest_after(boundary, "Promotion requires ") {
            out.atom(
                Predicate::PromotionPrerequisites,
                Commitment::Requirement,
                false,
                &[("requirements", sentence_end(requirements))],
            );
        }
        let Some(continuation) = rest_after(boundary, ". ") else {
            return;
        };
        if let Some((artifact, trainer)) =
            continuation.split_once(" now supplies the model contract; ")
            && let Some((trainer, capability)) = trainer.split_once(" now proves ")
            && !artifact.contains(". ")
            && (trainer.starts_with("the isolated ") || trainer.starts_with("the standalone "))
        {
            out.statement(
                Predicate::ModelContract,
                &[("artifact", artifact), ("supplies", "model contract")],
            );
            out.statement(
                Predicate::IsolatedTrainer,
                &[
                    ("trainer", trainer),
                    ("capability", sentence_end(capability)),
                ],
            );
        }
        for sentence in continuation.split(". ") {
            if let Some((candidate, remainder)) =
                sentence.split_once(" remains a credible candidate for ")
                && let Some((scope, basis)) = remainder.split_once(" because ")
            {
                out.statement(
                    Predicate::FutureCandidate,
                    &[
                        ("candidate", candidate),
                        ("scope", scope),
                        ("basis", basis.trim_end_matches('.')),
                    ],
                );
            }
        }
    }

    fn construction(&mut self, text: &str, out: &mut Emit<'_>) {
        if !self.subject_heading {
            return;
        }
        if text
            .split(". ")
            .any(|part| part.trim_end_matches('.') == "This is a proposed build assignment")
        {
            out.atom(
                Predicate::ProposedBuild,
                Commitment::Proposed,
                false,
                &[("subject", self.subject)],
            );
        }
        if let Some(condition) = rest_after(text, "target schedule**, conditional on ")
            && let Some(visibility) = rest_after(condition, ". All ")
            && let Some(blind) =
                rest_after(visibility, ". A future blind confirmation population has ")
        {
            self.proposed_schedule = true;
            out.atom(
                Predicate::ConstructionTarget,
                Commitment::Proposed,
                false,
                &[
                    ("condition", sentence_end(condition)),
                    ("visibility", sentence_end(visibility)),
                    ("future_blind_population", sentence_end(blind)),
                ],
            );
        }
        if let Some(disposition) = text
            .strip_prefix("**Disposition: ")
            .and_then(|tail| tail.split_once(".**").map(|(state, _)| state))
            && let Some((status, target)) = disposition.split_once(" (Full ")
            && let Some(target) = target.strip_suffix(" Target Attained)")
            && status.eq_ignore_ascii_case("qualified construction curriculum")
            && target.ends_with("-Family")
        {
            self.construction_report = true;
            out.statement(
                Predicate::ConstructionDisposition,
                &[
                    ("status", "qualified construction curriculum"),
                    ("attained_target", target),
                ],
            );
        }
        if let Some(qualification) = rest_after(
            text,
            "These are construction quotas and proposal defaults, not ",
        ) {
            out.atom(
                Predicate::SupportQuota,
                Commitment::Requirement,
                true,
                &[
                    ("count_type", "construction quotas and proposal defaults"),
                    ("excluded", sentence_end(qualification)),
                ],
            );
        }
        if !self.construction_report {
            return;
        }
        if let Some((authorship, scope)) = text
            .strip_prefix("**Boundaries:** ")
            .and_then(|tail| tail.split_once(". All "))
        {
            if let Some((shared, audit)) =
                authorship.split_once(" were authored by the same builder agent ")
                && let Some(independence) = rest_after(audit, "independent audit was performed by ")
            {
                out.statement(
                    Predicate::VerificationAttribution,
                    &[
                        ("implementations", shared),
                        ("audit", independence),
                        ("shared_builder", "true"),
                    ],
                );
            }
            if let Some((visible, rest)) =
                scope.split_once("; zero learned models were trained or evaluated, and ")
            {
                out.statement(
                    Predicate::ConstructionVisibility,
                    &[
                        ("visibility", visible),
                        ("learned_results", "none"),
                        ("transfer_scope", sentence_end(rest)),
                    ],
                );
            }
        }
        if let Some(semantic) = rest_after(text, "**\x60semantic_key\x60:** ")
            && let Some((semantic, mechanisms)) = semantic.split_once("**\x60mechanism_key\x60:** ")
            && let Some((mechanisms, compact)) =
                mechanisms.split_once("**\x60cost_stripped_templates\x60:** ")
            && let Some(families) = rest_after(semantic, " (**")
            && let Some(coarse_keys) = rest_after(mechanisms, " (**")
            && compact.contains("compact cost-stripped structural template pools")
        {
            out.statement(
                Predicate::StructuralCensus,
                &[
                    (
                        "semantic_keys",
                        families.split("**").next().unwrap_or(families),
                    ),
                    (
                        "mechanism_keys",
                        coarse_keys.split("**").next().unwrap_or(coarse_keys),
                    ),
                    ("qualification", compact),
                ],
            );
        }
        if let Some((_, cells)) = text.split_once(" family minimum.** - **")
            && let Some((below, details)) = cells.split_once(" cells below ")
        {
            out.statement(
                Predicate::CountedCapacity,
                &[("below_minimum_cells", below), ("detail", details)],
            );
        }
        if let Some((first, transferred)) =
            rest_after(text, "for both offered and justified optimal; in ")
                .and_then(|tail| tail.split_once(" meet "))
            && let Some((regimes, counts)) = first.split_once(", **")
            && let Some(earlier) = rest_after(text, "and \x60IID_AUDIT\x60, **")
        {
            out.statement(
                Predicate::ActionSupport,
                &[
                    (
                        "development_count",
                        earlier.split("**").next().unwrap_or(earlier),
                    ),
                    ("transfer_regimes", regimes),
                    ("transfer_count", counts.trim_end_matches('*')),
                    ("support_floor", sentence_end(transferred)),
                ],
            );
        }
    }
}
