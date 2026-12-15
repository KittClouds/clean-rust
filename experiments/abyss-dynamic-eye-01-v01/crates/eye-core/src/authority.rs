use hashbrown::HashMap;

#[derive(Clone, Debug)]
pub struct TranscriptRow {
    pub permitted_view: Vec<i64>,
    pub operation_id: String,
    pub public_outcome: i64,
    pub stop_or_refusal: String,
}

pub fn probe_is_view_constant(permitted_views: &[Vec<i64>], outcomes: &[i64]) -> bool {
    if permitted_views.len() != outcomes.len() {
        return false;
    }
    let mut seen = HashMap::<&[i64], i64>::new();
    for (view, &outcome) in permitted_views.iter().zip(outcomes) {
        if let Some(prior) = seen.insert(view, outcome) {
            if prior != outcome {
                return false;
            }
        }
    }
    true
}

pub fn transcript_noninterfering(rows: &[TranscriptRow]) -> bool {
    let mut seen = HashMap::<&[i64], (&str, i64, &str)>::new();
    for row in rows {
        let transcript = (
            row.operation_id.as_str(),
            row.public_outcome,
            row.stop_or_refusal.as_str(),
        );
        if let Some(prior) = seen.insert(&row.permitted_view, transcript) {
            if prior != transcript {
                return false;
            }
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn action_identity_is_part_of_transcript() {
        let rows = vec![
            TranscriptRow {
                permitted_view: vec![0],
                operation_id: "secret-op-a".into(),
                public_outcome: 0,
                stop_or_refusal: "continue".into(),
            },
            TranscriptRow {
                permitted_view: vec![0],
                operation_id: "secret-op-b".into(),
                public_outcome: 0,
                stop_or_refusal: "continue".into(),
            },
        ];
        assert!(!transcript_noninterfering(&rows));
    }
}
