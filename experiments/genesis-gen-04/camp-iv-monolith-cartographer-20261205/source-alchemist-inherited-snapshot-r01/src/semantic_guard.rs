/// Exact GEN-04 non-agentive-`by` candidate detector, kept separate from retrieval.
///
/// This is a guard/annotation rule, not a semantic parser and not a ranking feature.
pub fn is_non_agentive_by_candidate(text: &str, pair_sub_type: Option<&str>) -> bool {
    if matches!(
        pair_sub_type,
        Some("cleanroom_passive_voice") | Some("passive_voice_active_query")
    ) {
        return false;
    }
    text.split(|ch: char| !ch.is_alphanumeric() && ch != '_')
        .any(|token| token.eq_ignore_ascii_case("by"))
}

#[cfg(test)]
mod tests {
    use super::is_non_agentive_by_candidate as detects;

    #[test]
    fn exercises_temporal_locative_and_agentive_boundaries() {
        assert!(detects("the checkpoint was reached by noon", None));
        assert!(detects("the archive sits by the index", None));
        assert!(!detects(
            "the packet was routed by the gateway",
            Some("cleanroom_passive_voice")
        ));
        assert!(!detects("a nearby packet was routed", None));
        assert!(!detects("byzantine metadata remains", None));
        assert!(!detects("ordinary query with no such preposition", None));
    }
}
