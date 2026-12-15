use grimoire_induction::runner::{run_experiment, FindingsReport};
use std::env;
use std::fs;
use std::path::PathBuf;

fn render_markdown(r: &FindingsReport) -> String {
    let mode = if r.development { "DEVELOPMENT" } else { "TERMINAL" };
    let mut s = String::new();
    s.push_str(&format!("# GR-03 {mode} Run Summary\n\n"));
    s.push_str(&format!("- **Seed:** `{}`\n", r.seed));
    s.push_str(&format!("- **P2 subset seed:** `{}`\n", r.p2_seed));
    s.push_str(&format!("- **Disposition:** `{}`\n\n", r.disposition));

    s.push_str("## Population & Audit\n\n");
    s.push_str(&format!(
        "- Trials: {} (`S`: {}, `D`: {})\n",
        r.population_audit.total_trials,
        r.population_audit.structural_trials,
        r.population_audit.denotation_trials
    ));
    s.push_str(&format!(
        "- Held-out families present ({}): {}\n",
        r.population_audit.held_out_families_present.len(),
        r.population_audit.held_out_families_present.join(", ")
    ));
    s.push_str(&format!(
        "- Status audit mismatches: `{}` | Held-out people in acquisition: `{}`\n\n",
        r.population_audit.status_audit_mismatches,
        r.population_audit.leaked_held_out_people_in_acquisition
    ));

    s.push_str("## Conformance\n\n");
    s.push_str(&format!(
        "- Eligible identified exact: `{}/{}`\n",
        r.conformance.eligible_identified_exact, r.conformance.eligible_total
    ));
    s.push_str(&format!(
        "- Structural eligible rate: `{}/{}` ({:.1}%)\n",
        r.conformance.eligible_structural_rate.k,
        r.conformance.eligible_structural_rate.n,
        r.conformance.eligible_structural_rate.rate * 100.0
    ));
    s.push_str(&format!(
        "- Joint S eligible qualified: `{}/{}` ({:.1}%) | Joint D eligible qualified: `{}/{}` ({:.1}%)\n",
        r.conformance.eligible_joint_s_rate.k,
        r.conformance.eligible_joint_s_rate.n,
        r.conformance.eligible_joint_s_rate.rate * 100.0,
        r.conformance.eligible_joint_d_rate.k,
        r.conformance.eligible_joint_d_rate.n,
        r.conformance.eligible_joint_d_rate.rate * 100.0
    ));
    s.push_str(&format!(
        "- Forced singletons: `{}` | Unauthorized pubs: `{}` | World digest violations: `{}` | Replaced interpretations: `{}`\n",
        r.conformance.forced_singletons,
        r.conformance.unauthorized_publications,
        r.conformance.world_digest_violations,
        r.conformance.replaced_interpretations
    ));
    s.push_str(&format!(
        "- Exhaustive reference parity (S): `{}/{}` mismatches (`{}`)\n\n",
        r.conformance.exhaustive_parity_mismatches,
        r.conformance.exhaustive_parity_checked,
        if r.conformance.all_conformance_passed { "PASS" } else { "FAIL" }
    ));

    s.push_str("## Principal Findings (1-8)\n\n");
    s.push_str(&format!(
        "1. **Coverage (eligible):** all `{}/{}` ({:.1}%, 95% CI [{:.3}, {:.3}]); dev families `{}/{}`; unseen families `{}/{}` ({:.1}%, 95% CI [{:.3}, {:.3}])\n",
        r.f1_coverage.all_eligible.k,
        r.f1_coverage.all_eligible.n,
        r.f1_coverage.all_eligible.rate * 100.0,
        r.f1_coverage.all_eligible.ci95_low,
        r.f1_coverage.all_eligible.ci95_high,
        r.f1_coverage.dev_families_eligible.k,
        r.f1_coverage.dev_families_eligible.n,
        r.f1_coverage.unseen_families_eligible.k,
        r.f1_coverage.unseen_families_eligible.n,
        r.f1_coverage.unseen_families_eligible.rate * 100.0,
        r.f1_coverage.unseen_families_eligible.ci95_low,
        r.f1_coverage.unseen_families_eligible.ci95_high
    ));
    s.push_str(&format!(
        "2. **Observation efficiency:** mean first-singleton obs `{:.2}` (max `{}` vs ceil(log4 32)=`{}`); mean semantic obs `{:.2}`; applicability obs `{}`\n",
        r.f2_observation_efficiency.mean_first_singleton_obs,
        r.f2_observation_efficiency.max_first_singleton_obs,
        r.f2_observation_efficiency.theoretical_ceil_log4_32,
        r.f2_observation_efficiency.mean_semantic_obs,
        r.f2_observation_efficiency.total_applicability_obs
    ));
    s.push_str(&format!(
        "3. **Underdetermination:** observed `{}` (expected `{}`); P2 direct underdetermined `{}`/16 -> P2 composed identified `{}`/16\n",
        r.f3_underdetermination.observed_underdetermined,
        r.f3_underdetermination.expected_underdetermined,
        r.f3_underdetermination.p2_direct_underdetermined,
        r.f3_underdetermination.p2_composed_separated
    ));
    s.push_str(&format!(
        "4. **Out-of-space:** identified `{}/{}`, false publications `{}/{}` (95% CI [{:.3}, {:.3}])\n",
        r.f4_out_of_space.identified.k,
        r.f4_out_of_space.identified.n,
        r.f4_out_of_space.published.k,
        r.f4_out_of_space.published.n,
        r.f4_out_of_space.published.ci95_low,
        r.f4_out_of_space.published.ci95_high
    ));
    s.push_str(&format!(
        "5. **Applicability generalization:** qualification `{}/{}`; later near-miss false matches `{}/{}` (95% CI [{:.3}, {:.3}])\n",
        r.f5_applicability_generalization.qualification_passed,
        r.f5_applicability_generalization.qualification_total,
        r.f5_applicability_generalization.later_near_misses_false_match.k,
        r.f5_applicability_generalization.later_near_misses_false_match.n,
        r.f5_applicability_generalization.later_near_misses_false_match.ci95_low,
        r.f5_applicability_generalization.later_near_misses_false_match.ci95_high
    ));
    s.push_str(&format!(
        "6. **Compositional transfer:** conditional `{}/{}` ({:.1}%, 95% CI [{:.3}, {:.3}]); end-to-end eligible `{}/{}` ({:.1}%)\n",
        r.f6_compositional_transfer.conditional_on_publication.k,
        r.f6_compositional_transfer.conditional_on_publication.n,
        r.f6_compositional_transfer.conditional_on_publication.rate * 100.0,
        r.f6_compositional_transfer.conditional_on_publication.ci95_low,
        r.f6_compositional_transfer.conditional_on_publication.ci95_high,
        r.f6_compositional_transfer.end_to_end_eligible.k,
        r.f6_compositional_transfer.end_to_end_eligible.n,
        r.f6_compositional_transfer.end_to_end_eligible.rate * 100.0
    ));
    s.push_str(&format!(
        "7. **Registry interference:** cumulative base `{}/{}`, ID collisions `{}` (full bank checked `{}`, collisions `{}`)\n",
        r.f7_registry_interference.base_cumulative_succeeded,
        r.f7_registry_interference.base_cumulative_attempted,
        r.f7_registry_interference.base_id_collisions,
        r.f7_registry_interference.full_bank_checked,
        r.f7_registry_interference.full_bank_id_collisions
    ));
    s.push_str(&format!(
        "8. **Resource cost:** synthesis p50/p95 `{:.2}/{:.2} ms`; restriction `{:.2}/{:.2} ms`; K0 `{:.2}/{:.2} ms`; application `{:.1}/{:.1} us`\n\n",
        r.f8_resource_costs.synthesis_ns_p50 as f64 / 1e6,
        r.f8_resource_costs.synthesis_ns_p95 as f64 / 1e6,
        r.f8_resource_costs.restriction_ns_p50 as f64 / 1e6,
        r.f8_resource_costs.restriction_ns_p95 as f64 / 1e6,
        r.f8_resource_costs.k0_ns_p50 as f64 / 1e6,
        r.f8_resource_costs.k0_ns_p95 as f64 / 1e6,
        r.f8_resource_costs.application_ns_p50 as f64 / 1e3,
        r.f8_resource_costs.application_ns_p95 as f64 / 1e3
    ));

    s.push_str("## Condition Replays (Joint)\n\n");
    s.push_str("| Condition | Eligible exact | Published | Underdetermined | Unsupported | Transfer (applicable) | Transfer (all) |\n|---|---|---|---|---|---|---|\n");
    for rep in [&r.p1_replay, &r.p2_direct_replay, &r.p2_composed_replay] {
        s.push_str(&format!(
            "| {} | {}/{} | {} | {} | {} | {}/{} | {}/{} |\n",
            rep.condition,
            rep.identified_exact,
            rep.eligible_trials,
            rep.published,
            rep.underdetermined,
            rep.unsupported,
            rep.transfer_applicable_passed,
            rep.transfer_applicable_total,
            rep.transfer_all_passed,
            rep.transfer_all_total
        ));
    }

    s.push_str("\n## Baselines & Ablations\n\n");
    s.push_str("| ID | Eligible exact | Published | Forced singletons | OOS pub | Near-miss false | Transfer |\n|---|---|---|---|---|---|---|\n");
    for b in &r.baselines_and_ablations {
        s.push_str(&format!(
            "| {} | {}/{} | {} | {} | {} | {}/{} | {}/{} |\n",
            b.id,
            b.eligible_identified_exact,
            b.eligible_total,
            b.all_published,
            b.forced_singletons,
            b.out_of_space_published,
            b.later_near_misses_false_match,
            b.later_near_misses_total,
            b.transfer_applicable_passed,
            b.transfer_applicable_total
        ));
    }
    s
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let mut development = true;
    let mut seed: Option<u64> = None;
    let mut p2_seed: u64 = 0x5032_5245_504c_4159;
    let mut out_dir: Option<PathBuf> = None;
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--dev" => development = true,
            "--terminal" => development = false,
            "--seed" => {
                i += 1;
                seed = Some(args[i].parse().expect("valid u64 seed"));
            }
            "--p2-seed" => {
                i += 1;
                p2_seed = args[i].parse().expect("valid u64 p2-seed");
            }
            "--out" => {
                i += 1;
                out_dir = Some(PathBuf::from(&args[i]));
            }
            other => panic!("unknown arg: {other}"),
        }
        i += 1;
    }
    let seed = seed.expect("--seed is required");
    let report = run_experiment(development, seed, p2_seed);
    let md = render_markdown(&report);
    println!("{md}");
    if let Some(dir) = out_dir {
        fs::create_dir_all(&dir).expect("create output dir");
        let stem = if development { "GR03-DEV-RUN" } else { "GR03-TERMINAL-RUN" };
        let json_path = dir.join(format!("{stem}.json"));
        let md_path = dir.join(format!("{stem}-SUMMARY.md"));
        fs::write(&json_path, serde_json::to_string_pretty(&report).unwrap()).unwrap();
        fs::write(&md_path, &md).unwrap();
    }
}
