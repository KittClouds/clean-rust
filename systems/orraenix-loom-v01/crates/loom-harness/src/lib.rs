pub mod parity;

#[cfg(test)]
mod tests {
    use super::parity::*;

    #[test]
    fn six_corruption_seeds_all_fail_parity() {
        let clean = TaskAnswerKey {
            task_id: "sample".into(),
            generation_pin: "gen-1".into(),
            symbols: vec![
                RankedSymbol {
                    repository: "repo-a".into(),
                    symbol: "Alpha::one".into(),
                    revision_id: "rev-1".into(),
                    generation_id: "gen-1".into(),
                    score: 0.95,
                },
                RankedSymbol {
                    repository: "repo-a".into(),
                    symbol: "Beta::tie_a".into(),
                    revision_id: "rev-1".into(),
                    generation_id: "gen-1".into(),
                    score: 0.85,
                },
                RankedSymbol {
                    repository: "repo-a".into(),
                    symbol: "Beta::tie_b".into(),
                    revision_id: "rev-1".into(),
                    generation_id: "gen-1".into(),
                    score: 0.85,
                },
            ],
            slices: vec![SliceDigest {
                id: "doc-1".into(),
                revision_id: "rev-1".into(),
                bytes: 12,
                sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa".into(),
            }],
            edges: vec![EdgeRecord {
                from: "Alpha::one".into(),
                kind: "calls".into(),
                to: "Beta::tie_a".into(),
            }],
            denied_refs: vec![],
            generation_skew_detected: false,
            synthetic_disposable_during_soak: true,
        };
        assert!(check_parity(&clean, &clean).is_ok());
        let failures = verify_six_corruption_seeds(&clean);
        assert_eq!(failures.len(), 6);
        for (name, errs) in failures {
            assert!(!errs.is_empty(), "seed {name} should fail");
        }
    }
}
