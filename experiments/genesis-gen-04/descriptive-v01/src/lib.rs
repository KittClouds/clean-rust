//! Versioned descriptive GEN-04 estimands.
//!
//! This crate deliberately contains no inference routines, prospective loader,
//! or execution entrypoint. It operates on already-produced family summaries.

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub const ALPHA: f64 = 0.20;
pub const CELL_MASS: f64 = 1.0 / 18.0;
pub const GROUPS: [&str; 6] = ["G1", "G2", "G3", "G4", "G5", "G6"];
pub const NOVELTIES: [&str; 3] = ["N1", "N2", "N3"];
pub const ARM_IDS: [&str; 6] = [
    "OPT-DEV-ORD",
    "OPT-DEV-POOLED",
    "OPT-GEN",
    "OPT-DEV-ORD+META",
    "OPT-DEV-POOLED+META",
    "OPT-GEN+META",
];

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct ArmValues {
    pub ord: f64,
    pub pooled: f64,
    pub gen: f64,
    pub ord_meta: f64,
    pub pooled_meta: f64,
    pub gen_meta: f64,
}

impl ArmValues {
    fn values(&self) -> [f64; 6] {
        [
            self.ord,
            self.pooled,
            self.gen,
            self.ord_meta,
            self.pooled_meta,
            self.gen_meta,
        ]
    }
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct FamilyOutcome {
    pub family_id: String,
    pub n_queries: usize,
    /// Fraction of this family's queries with complete acceptable delivery.
    pub completeness: ArmValues,
    /// Existing frozen `family_active_utility` output, retained without refitting.
    pub active_utility: ArmValues,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct WorldOutcome {
    pub world_id: String,
    pub generator_template_id: String,
    pub group_axis: String,
    pub novelty_stratum: String,
    pub families: Vec<FamilyOutcome>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct OutcomeDataset {
    pub schema: String,
    pub independent_of_gen00_to_gen03: bool,
    pub no_passive_enrichment_applied: bool,
    pub worlds: Vec<WorldOutcome>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Contrast {
    pub legacy_family_uniform: f64,
    pub target_cell_weighted: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct CellSummary {
    pub group_axis: String,
    pub novelty_stratum: String,
    pub world_count: usize,
    pub family_count: usize,
    pub query_count: usize,
    pub h1_pooled_minus_ord: f64,
    pub h1_pooled_meta_minus_ord_meta: f64,
    pub h2_gen_minus_pooled: f64,
    pub h2_gen_meta_minus_pooled_meta: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct WorldSummary {
    pub world_id: String,
    pub group_axis: String,
    pub novelty_stratum: String,
    pub family_count: usize,
    pub query_count: usize,
    pub h1_pooled_minus_ord: f64,
    pub h1_pooled_meta_minus_ord_meta: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct FamilySummary {
    pub world_id: String,
    pub family_id: String,
    pub target_weight: f64,
    pub h1_pooled_minus_ord: f64,
    pub h1_pooled_meta_minus_ord_meta: f64,
    pub h2_gen_minus_pooled: f64,
    pub h2_gen_meta_minus_pooled_meta: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct DescriptiveReport {
    pub schema: String,
    pub disposition: String,
    pub target_population: String,
    pub legacy_unweighted: bool,
    pub h1_pooled_minus_ord: Contrast,
    pub h1_pooled_meta_minus_ord_meta: Contrast,
    pub h2_gen_minus_pooled: Contrast,
    pub h2_gen_meta_minus_pooled_meta: Contrast,
    pub reference_margins_only: ReferenceMargins,
    pub per_cell: Vec<CellSummary>,
    pub per_world: Vec<WorldSummary>,
    pub per_family: Vec<FamilySummary>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ReferenceMargins {
    pub h1_mid: f64,
    pub h1_equivalence_margin: f64,
    pub h2_mid: f64,
    pub h2_equivalence_margin: f64,
    pub interpretation: String,
}

#[derive(Clone, Copy)]
struct WeightedValue {
    value: f64,
    weight: f64,
}

/// Validates the frozen Track-I layout without touching source or prospective inputs.
pub fn validate_dataset(data: &OutcomeDataset) -> Result<(), String> {
    if data.schema != "genesis_gen.gen04_descriptive_outcomes/v1" {
        return Err("OUTCOME_SCHEMA_MISMATCH".into());
    }
    if !data.independent_of_gen00_to_gen03 || !data.no_passive_enrichment_applied {
        return Err("INDEPENDENCE_OR_NO_ENRICHMENT_ASSERTION_FAILED".into());
    }
    if data.worlds.len() != 120 {
        return Err(format!(
            "TRACK_I_WORLD_COUNT_MUST_EQUAL_120:{}",
            data.worlds.len()
        ));
    }

    let mut world_ids = BTreeSet::new();
    let mut templates = BTreeSet::new();
    let mut group_counts = BTreeMap::<&str, usize>::new();
    let mut novelty_counts = BTreeMap::<&str, usize>::new();
    let mut cell_counts = BTreeMap::<(&str, &str), usize>::new();
    for world in &data.worlds {
        if world.world_id.trim().is_empty() || !world_ids.insert(world.world_id.as_str()) {
            return Err(format!("EMPTY_OR_DUPLICATE_WORLD_ID:{}", world.world_id));
        }
        if world.generator_template_id.trim().is_empty()
            || !templates.insert(world.generator_template_id.as_str())
        {
            return Err(format!(
                "EMPTY_OR_REUSED_GENERATOR_TEMPLATE:{}",
                world.generator_template_id
            ));
        }
        if !GROUPS.contains(&world.group_axis.as_str())
            || !NOVELTIES.contains(&world.novelty_stratum.as_str())
        {
            return Err(format!(
                "UNKNOWN_TARGET_CELL:{}:{}",
                world.group_axis, world.novelty_stratum
            ));
        }
        *group_counts.entry(world.group_axis.as_str()).or_default() += 1;
        *novelty_counts
            .entry(world.novelty_stratum.as_str())
            .or_default() += 1;
        *cell_counts
            .entry((&world.group_axis, &world.novelty_stratum))
            .or_default() += 1;
        if world.families.is_empty() {
            return Err(format!("WORLD_WITHOUT_FAMILIES:{}", world.world_id));
        }
        let mut family_ids = BTreeSet::new();
        for family in &world.families {
            if family.family_id.trim().is_empty() || !family_ids.insert(family.family_id.as_str()) {
                return Err(format!(
                    "EMPTY_OR_DUPLICATE_FAMILY_ID:{}:{}",
                    world.world_id, family.family_id
                ));
            }
            if family.n_queries == 0 {
                return Err(format!(
                    "EMPTY_FAMILY_QUERY_SET:{}:{}",
                    world.world_id, family.family_id
                ));
            }
            for value in family
                .completeness
                .values()
                .into_iter()
                .chain(family.active_utility.values())
            {
                if !value.is_finite() || !(0.0..=1.0).contains(&value) {
                    return Err(format!(
                        "INVALID_ENDPOINT:{}:{}",
                        world.world_id, family.family_id
                    ));
                }
            }
        }
    }
    for group in GROUPS {
        if group_counts.get(group).copied().unwrap_or(0) != 20 {
            return Err(format!("GROUP_COUNT_NOT_20:{group}"));
        }
    }
    for novelty in NOVELTIES {
        if novelty_counts.get(novelty).copied().unwrap_or(0) != 40 {
            return Err(format!("NOVELTY_COUNT_NOT_40:{novelty}"));
        }
    }
    if cell_counts.len() != 18 {
        return Err("CROSSED_CELL_COVERAGE_NOT_18".into());
    }
    let lo = cell_counts.values().copied().min().unwrap_or(0);
    let hi = cell_counts.values().copied().max().unwrap_or(0);
    if hi - lo > 1 {
        return Err(format!("CROSSED_CELL_IMBALANCE_EXCEEDS_ONE:{lo}:{hi}"));
    }
    Ok(())
}

/// Produces point-estimate summaries only. No inferential or decision classification is computed.
pub fn analyze(data: &OutcomeDataset) -> Result<DescriptiveReport, String> {
    validate_dataset(data)?;
    let mut worlds_per_cell = BTreeMap::<(&str, &str), usize>::new();
    for world in &data.worlds {
        *worlds_per_cell
            .entry((&world.group_axis, &world.novelty_stratum))
            .or_default() += 1;
    }

    let total_families: usize = data.worlds.iter().map(|world| world.families.len()).sum();
    let legacy_weight = 1.0 / total_families as f64;
    let mut legacy_h1 = [0.0; 2];
    let mut legacy_h2_values = [
        Vec::with_capacity(total_families),
        Vec::with_capacity(total_families),
    ];
    let mut target_h1 = [0.0; 2];
    let mut target_h2_values = [
        Vec::with_capacity(total_families),
        Vec::with_capacity(total_families),
    ];
    let mut per_family = Vec::with_capacity(total_families);
    let mut per_world = Vec::with_capacity(data.worlds.len());

    for world in &data.worlds {
        let key = (world.group_axis.as_str(), world.novelty_stratum.as_str());
        let world_count = worlds_per_cell[&key];
        let family_weight = CELL_MASS / world_count as f64 / world.families.len() as f64;
        let mut w_h1 = [0.0; 2];
        let mut query_count = 0usize;
        for family in &world.families {
            query_count += family.n_queries;
            let d1 = family.completeness.pooled - family.completeness.ord;
            let d1m = family.completeness.pooled_meta - family.completeness.ord_meta;
            legacy_h1[0] += legacy_weight * d1;
            legacy_h1[1] += legacy_weight * d1m;
            target_h1[0] += family_weight * d1;
            target_h1[1] += family_weight * d1m;
            legacy_h2_values[0].push(WeightedValue {
                value: family.active_utility.gen,
                weight: legacy_weight,
            });
            legacy_h2_values[1].push(WeightedValue {
                value: family.active_utility.gen_meta,
                weight: legacy_weight,
            });
            target_h2_values[0].push(WeightedValue {
                value: family.active_utility.gen,
                weight: family_weight,
            });
            target_h2_values[1].push(WeightedValue {
                value: family.active_utility.gen_meta,
                weight: family_weight,
            });
            per_family.push(FamilySummary {
                world_id: world.world_id.clone(),
                family_id: family.family_id.clone(),
                target_weight: family_weight,
                h1_pooled_minus_ord: d1,
                h1_pooled_meta_minus_ord_meta: d1m,
                h2_gen_minus_pooled: family.active_utility.gen - family.active_utility.pooled,
                h2_gen_meta_minus_pooled_meta: family.active_utility.gen_meta
                    - family.active_utility.pooled_meta,
            });
            w_h1[0] += d1 / world.families.len() as f64;
            w_h1[1] += d1m / world.families.len() as f64;
        }
        per_world.push(WorldSummary {
            world_id: world.world_id.clone(),
            group_axis: world.group_axis.clone(),
            novelty_stratum: world.novelty_stratum.clone(),
            family_count: world.families.len(),
            query_count,
            h1_pooled_minus_ord: w_h1[0],
            h1_pooled_meta_minus_ord_meta: w_h1[1],
        });
    }

    let mut cells = BTreeMap::<(&str, &str), Vec<&WorldOutcome>>::new();
    for world in &data.worlds {
        cells
            .entry((&world.group_axis, &world.novelty_stratum))
            .or_default()
            .push(world);
    }
    let mut per_cell = Vec::with_capacity(18);
    for ((group, novelty), worlds) in cells {
        let (mut h1, mut h1m, mut nq, mut nf) = (0.0, 0.0, 0usize, 0usize);
        let mut h2_gen = Vec::new();
        let mut h2_pool = Vec::new();
        let mut h2_gen_meta = Vec::new();
        let mut h2_pool_meta = Vec::new();
        for world in &worlds {
            let fw = 1.0 / worlds.len() as f64 / world.families.len() as f64;
            for family in &world.families {
                nq += family.n_queries;
                nf += 1;
                h1 += fw * (family.completeness.pooled - family.completeness.ord);
                h1m += fw * (family.completeness.pooled_meta - family.completeness.ord_meta);
                h2_gen.push(WeightedValue {
                    value: family.active_utility.gen,
                    weight: fw,
                });
                h2_pool.push(WeightedValue {
                    value: family.active_utility.pooled,
                    weight: fw,
                });
                h2_gen_meta.push(WeightedValue {
                    value: family.active_utility.gen_meta,
                    weight: fw,
                });
                h2_pool_meta.push(WeightedValue {
                    value: family.active_utility.pooled_meta,
                    weight: fw,
                });
            }
        }
        per_cell.push(CellSummary {
            group_axis: group.to_string(),
            novelty_stratum: novelty.to_string(),
            world_count: worlds.len(),
            family_count: nf,
            query_count: nq,
            h1_pooled_minus_ord: h1,
            h1_pooled_meta_minus_ord_meta: h1m,
            h2_gen_minus_pooled: weighted_cvar(&h2_gen, ALPHA)? - weighted_cvar(&h2_pool, ALPHA)?,
            h2_gen_meta_minus_pooled_meta: weighted_cvar(&h2_gen_meta, ALPHA)?
                - weighted_cvar(&h2_pool_meta, ALPHA)?,
        });
    }

    let legacy_h2 = [
        weighted_cvar(&legacy_h2_values[0], ALPHA)?
            - unweighted_cvar_over_arms(data, false, false)?,
        weighted_cvar(&legacy_h2_values[1], ALPHA)? - unweighted_cvar_over_arms(data, true, false)?,
    ];
    let target_h2 = [
        weighted_cvar(&target_h2_values[0], ALPHA)? - weighted_cvar_for_arm(data, true, false)?,
        weighted_cvar(&target_h2_values[1], ALPHA)? - weighted_cvar_for_arm(data, true, true)?,
    ];

    Ok(DescriptiveReport {
        schema: "genesis_gen.gen04_descriptive_report/v1".into(),
        disposition: "DESCRIPTIVE_ONLY_NO_CONFIRMATORY_CLASSIFICATIONS".into(),
        target_population: "Equal G1-G6 and N1-N3 weights; each crossed cell mass 1/18; worlds equal within cell; families equal within world".into(),
        legacy_unweighted: true,
        h1_pooled_minus_ord: Contrast { legacy_family_uniform: legacy_h1[0], target_cell_weighted: target_h1[0] },
        h1_pooled_meta_minus_ord_meta: Contrast { legacy_family_uniform: legacy_h1[1], target_cell_weighted: target_h1[1] },
        h2_gen_minus_pooled: Contrast { legacy_family_uniform: legacy_h2[0], target_cell_weighted: target_h2[0] },
        h2_gen_meta_minus_pooled_meta: Contrast { legacy_family_uniform: legacy_h2[1], target_cell_weighted: target_h2[1] },
        reference_margins_only: ReferenceMargins {
            h1_mid: 0.05,
            h1_equivalence_margin: 0.025,
            h2_mid: 0.03,
            h2_equivalence_margin: 0.015,
            interpretation: "Descriptive reference points only; no classifications are computed".into(),
        },
        per_cell,
        per_world,
        per_family,
    })
}

/// Continuous lower-tail CVaR with arbitrary nonnegative probability masses.
/// The boundary observation contributes only the fraction of mass needed to reach alpha.
fn weighted_cvar(values: &[WeightedValue], alpha: f64) -> Result<f64, String> {
    if values.is_empty() || !(0.0 < alpha && alpha <= 1.0) {
        return Err("INVALID_WEIGHTED_CVAR_INPUT".into());
    }
    if values
        .iter()
        .any(|v| !v.value.is_finite() || !v.weight.is_finite() || v.weight < 0.0)
    {
        return Err("NONFINITE_OR_NEGATIVE_WEIGHTED_CVAR_VALUE".into());
    }
    let mass: f64 = values.iter().map(|v| v.weight).sum();
    if (mass - 1.0).abs() > 1e-9 {
        return Err(format!("WEIGHTED_CVAR_MASS_NOT_ONE:{mass}"));
    }
    let mut sorted = values.to_vec();
    sorted.sort_by(|a, b| a.value.total_cmp(&b.value));
    let mut remaining = alpha;
    let mut area = 0.0;
    for entry in sorted {
        if remaining <= 1e-15 {
            break;
        }
        let take = entry.weight.min(remaining);
        area += take * entry.value;
        remaining -= take;
    }
    if remaining > 1e-9 {
        return Err("WEIGHTED_CVAR_TAIL_MASS_UNAVAILABLE".into());
    }
    Ok(area / alpha)
}

fn unweighted_cvar_over_arms(
    data: &OutcomeDataset,
    meta: bool,
    pooled: bool,
) -> Result<f64, String> {
    let mut vals = Vec::new();
    for world in &data.worlds {
        for family in &world.families {
            let v = match (meta, pooled) {
                (false, false) => family.active_utility.pooled,
                (true, false) => family.active_utility.pooled_meta,
                _ => unreachable!("only POOLED endpoint requested"),
            };
            vals.push(WeightedValue {
                value: v,
                weight: 1.0 / total_families(data) as f64,
            });
        }
    }
    weighted_cvar(&vals, ALPHA)
}

fn weighted_cvar_for_arm(data: &OutcomeDataset, target: bool, meta: bool) -> Result<f64, String> {
    let mut cell_worlds = BTreeMap::<(&str, &str), usize>::new();
    for world in &data.worlds {
        *cell_worlds
            .entry((&world.group_axis, &world.novelty_stratum))
            .or_default() += 1;
    }
    let mut vals = Vec::with_capacity(total_families(data));
    for world in &data.worlds {
        let weight = if target {
            CELL_MASS
                / cell_worlds[&(world.group_axis.as_str(), world.novelty_stratum.as_str())] as f64
                / world.families.len() as f64
        } else {
            1.0 / total_families(data) as f64
        };
        for family in &world.families {
            let value = if meta {
                family.active_utility.pooled_meta
            } else {
                family.active_utility.pooled
            };
            vals.push(WeightedValue { value, weight });
        }
    }
    weighted_cvar(&vals, ALPHA)
}

fn total_families(data: &OutcomeDataset) -> usize {
    data.worlds.iter().map(|world| world.families.len()).sum()
}

/// Stable synthetic fixture for reporting-path verification, never a qualification cohort.
pub fn synthetic_fixture() -> OutcomeDataset {
    let mut worlds = Vec::with_capacity(120);
    for (gi, group) in GROUPS.iter().enumerate() {
        for wi in 0..20usize {
            let novelty = NOVELTIES[(wi + gi) % 3];
            let n_families = if novelty == "N1" { 1 } else { 4 };
            let comp = if novelty == "N1" { 0.8 } else { 0.2 };
            let util = if novelty == "N1" { 0.7 } else { 0.3 };
            let families = (0..n_families)
                .map(|fi| FamilyOutcome {
                    family_id: format!("fam-{fi}"),
                    n_queries: 2,
                    completeness: ArmValues {
                        ord: 0.1,
                        pooled: comp,
                        gen: comp,
                        ord_meta: 0.15,
                        pooled_meta: comp,
                        gen_meta: comp,
                    },
                    active_utility: ArmValues {
                        ord: 0.2,
                        pooled: util,
                        gen: util + 0.1,
                        ord_meta: 0.25,
                        pooled_meta: util,
                        gen_meta: util + 0.1,
                    },
                })
                .collect();
            worlds.push(WorldOutcome {
                world_id: format!("{group}-w{wi:02}"),
                generator_template_id: format!("tpl-{group}-{wi:02}"),
                group_axis: (*group).into(),
                novelty_stratum: novelty.into(),
                families,
            });
        }
    }
    OutcomeDataset {
        schema: "genesis_gen.gen04_descriptive_outcomes/v1".into(),
        independent_of_gen00_to_gen03: true,
        no_passive_enrichment_applied: true,
        worlds,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn synthetic_dataset() -> OutcomeDataset {
        let mut worlds = Vec::with_capacity(120);
        for (gi, group) in GROUPS.iter().enumerate() {
            for wi in 0..20usize {
                let novelty = NOVELTIES[(wi + gi) % 3];
                let n_families = if novelty == "N1" { 1 } else { 4 };
                let mut families = Vec::with_capacity(n_families);
                for fi in 0..n_families {
                    let comp = if novelty == "N1" { 0.8 } else { 0.2 };
                    let util = if novelty == "N1" { 0.7 } else { 0.3 };
                    families.push(FamilyOutcome {
                        family_id: format!("fam-{fi}"),
                        n_queries: 2,
                        completeness: ArmValues {
                            ord: 0.1,
                            pooled: comp,
                            gen: comp,
                            ord_meta: 0.15,
                            pooled_meta: comp,
                            gen_meta: comp,
                        },
                        active_utility: ArmValues {
                            ord: 0.2,
                            pooled: util,
                            gen: util + 0.1,
                            ord_meta: 0.25,
                            pooled_meta: util,
                            gen_meta: util + 0.1,
                        },
                    });
                }
                worlds.push(WorldOutcome {
                    world_id: format!("{group}-w{wi:02}"),
                    generator_template_id: format!("tpl-{group}-{wi:02}"),
                    group_axis: (*group).into(),
                    novelty_stratum: novelty.into(),
                    families,
                });
            }
        }
        OutcomeDataset {
            schema: "genesis_gen.gen04_descriptive_outcomes/v1".into(),
            independent_of_gen00_to_gen03: true,
            no_passive_enrichment_applied: true,
            worlds,
        }
    }

    #[test]
    fn target_cells_and_historical_unweighted_are_both_reported() {
        let data = synthetic_dataset();
        let report = analyze(&data).unwrap();
        assert_eq!(report.per_cell.len(), 18);
        assert_eq!(report.per_world.len(), 120);
        assert!(
            report.h1_pooled_minus_ord.target_cell_weighted
                > report.h1_pooled_minus_ord.legacy_family_uniform + 0.1
        );
        assert!(report.h2_gen_minus_pooled.target_cell_weighted > 0.0);
        assert!(
            (report
                .per_family
                .iter()
                .map(|f| f.target_weight)
                .sum::<f64>()
                - 1.0)
                .abs()
                < 1e-9
        );
    }

    #[test]
    fn fractional_boundary_mass_is_integrated_exactly() {
        let values = [
            WeightedValue {
                value: 0.0,
                weight: 0.10,
            },
            WeightedValue {
                value: 0.10,
                weight: 0.30,
            },
            WeightedValue {
                value: 0.40,
                weight: 0.30,
            },
            WeightedValue {
                value: 0.80,
                weight: 0.30,
            },
        ];
        assert!((weighted_cvar(&values, 0.20).unwrap() - 0.05).abs() < 1e-12);
    }

    #[test]
    fn output_schema_contains_no_inferential_classification_fields() {
        fn inspect_keys(value: &serde_json::Value) {
            match value {
                serde_json::Value::Object(fields) => {
                    for key in fields.keys() {
                        let key = key.to_lowercase();
                        for forbidden in [
                            "p_value",
                            "pvalue",
                            "significance",
                            "superiority",
                            "equivalence_class",
                            "classification",
                        ] {
                            assert!(
                                !key.contains(forbidden),
                                "unexpected inferential field: {key}"
                            );
                        }
                    }
                    for value in fields.values() {
                        inspect_keys(value);
                    }
                }
                serde_json::Value::Array(items) => items.iter().for_each(inspect_keys),
                _ => {}
            }
        }
        let json = serde_json::to_value(analyze(&synthetic_dataset()).unwrap()).unwrap();
        inspect_keys(&json);
        assert!(json.get("reference_margins_only").is_some());
    }

    #[test]
    fn rejects_duplicate_generator_templates() {
        let mut data = synthetic_dataset();
        data.worlds[0].generator_template_id = data.worlds[1].generator_template_id.clone();
        assert!(validate_dataset(&data)
            .unwrap_err()
            .contains("REUSED_GENERATOR_TEMPLATE"));
    }

    #[test]
    fn requires_exact_novelty_marginals_and_all_six_arms() {
        assert_eq!(ARM_IDS.len(), 6);
        let mut data = synthetic_dataset();
        data.worlds[0].novelty_stratum = "N2".into();
        assert!(validate_dataset(&data)
            .unwrap_err()
            .contains("NOVELTY_COUNT_NOT_40"));
    }
}
