use crate::pack_eval::{AtlasQuery, PrimaryStatus};

pub(crate) fn classify_status(
    query: &AtlasQuery,
    admitted: bool,
    corpus_witness: bool,
    pool_complete: bool,
    menu_complete: bool,
    feasible: bool,
    delivered: bool,
) -> String {
    use PrimaryStatus::*;
    let status = if !admitted {
        A1QueryAdmissionRejected
    } else if query.incomplete_gold || query.witness_alternatives.is_empty() {
        A3IncompleteGoldTruth
    } else if !corpus_witness {
        A2CorpusAbsentInsufficient
    } else if !feasible {
        A4EvidenceBudgetInfeasible
    } else if !pool_complete {
        P3AcquisitionOrCandidateRecallFailure
    } else if !menu_complete {
        P4RankingFailure
    } else if !delivered {
        P5PackingFailure
    } else {
        Complete
    };
    format!("{status:?}")
}
