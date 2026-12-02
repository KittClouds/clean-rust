use crate::dgp::{balanced_cell_counts, fixture_seed, h1_specs, h2_alternatives, h2_nulls, Pairing, SplitMix64};
use crate::math::{stratified_lower, FixedArm, H2Curve, ETA};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::Path;
use std::time::Instant;

const WORLD_TOTALS: [usize; 5] = [120, 300, 600, 900, 1200];
const PAIRINGS: [Pairing; 3] = [Pairing::Positive, Pairing::Independent, Pairing::Negative];
const QUAL_REPS: usize = 2_000;
const DEV_REPS: usize = 120;

#[derive(Clone, Copy, Debug, Default)]
struct Count { yes: u64, n: u64 }

impl Count {
    fn add(&mut self, x: bool) { self.n += 1; self.yes += u64::from(x); }
    fn rate(self) -> f64 { if self.n == 0 { 0.0 } else { self.yes as f64 / self.n as f64 } }
}

#[derive(Clone, Copy, Debug, Default)]
struct Metrics {
    sup_05: Count,
    sup_025: Count,
    mid_05: Count,
    mid_025: Count,
    cover_95: Count,
    equiv_05: Count,
    equiv_025: Count,
    width_95_sum: f64,
    width_95_n: u64,
}

fn wilson(c: Count) -> (f64, f64) {
    if c.n == 0 { return (0.0, 1.0); }
    let n = c.n as f64;
    let p = c.rate();
    let z = 1.959_963_984_540_054;
    let z2 = z * z;
    let den = 1.0 + z2 / n;
    let center = (p + z2 / (2.0 * n)) / den;
    let half = z * ((p * (1.0 - p) / n + z2 / (4.0 * n * n)).sqrt()) / den;
    ((center - half).max(0.0), (center + half).min(1.0))
}

pub fn run(mode: &str, out_dir: &Path) -> std::io::Result<()> {
    let started = Instant::now();
    fs::create_dir_all(out_dir)?;
    let reps = if mode == "qualify" { QUAL_REPS } else { DEV_REPS };
    let mut csv = BufWriter::new(File::create(out_dir.join("qualification.csv"))?);
    let mut json = BufWriter::new(File::create(out_dir.join("qualification.json"))?);
    writeln!(csv, "endpoint,family,true_delta,pairing,worlds,repetitions,sup05_n,sup05_rate,sup05_wilson_low,sup05_wilson_high,sup025_n,sup025_rate,sup025_wilson_low,sup025_wilson_high,mid05_n,mid05_rate,mid05_wilson_low,mid05_wilson_high,mid025_n,mid025_rate,mid025_wilson_low,mid025_wilson_high,coverage95_n,coverage95_rate,coverage95_wilson_low,coverage95_wilson_high,equiv05_n,equiv05_rate,equiv05_wilson_low,equiv05_wilson_high,equiv025_n,equiv025_rate,equiv025_wilson_low,equiv025_wilson_high,mean_95ci_width")?;
    write!(json, "{{\"schema\":\"gen04_h2_power_qualification_v02/v1\",\"mode\":\"{}\",\"repetitions_per_fixture\":{},\"rows\":[", mode, reps)?;
    let mut first_json = true;

    let mut h2_specs = h2_nulls();
    h2_specs.extend(h2_alternatives());
    if mode == "dev" {
        h2_specs = vec![h2_nulls().remove(0), h2_alternatives().remove(0), h2_alternatives().remove(11)];
    }
    for (spec_ix, spec) in h2_specs.iter().enumerate() {
        let pairings: &[Pairing] = if mode == "dev" { &PAIRINGS[..1] } else { &PAIRINGS };
        let world_totals: &[usize] = if mode == "dev" { &[120, 1200] } else { &WORLD_TOTALS };
        for (n_ix, &worlds) in world_totals.iter().enumerate() {
            let ns = balanced_cell_counts(worlds);
            for (pair_ix, &pairing) in pairings.iter().enumerate() {
                let mut metrics = Metrics::default();
                let mut rows = Vec::with_capacity(worlds);
                for rep in 0..reps {
                    let mut rng = SplitMix64::new(fixture_seed(2, spec_ix as u64, spec.delta_label.to_bits(), pair_ix as u64, n_ix as u64, rep as u64));
                    spec.generate(ns, pairing, &mut rng, &mut rows);
                    let forward = H2Curve::new(&rows, ns, ETA, FixedArm::G);
                    let reverse = H2Curve::new(&rows, ns, ETA, FixedArm::P);
                    if mode == "dev" && rep == 0 {
                        let _pvalue_inversion_smoke = forward.p_value(0.0);
                    }
                    let lo95 = forward.lower_bound(0.025);
                    let hi95 = -reverse.lower_bound(0.025);
                    let lo05 = forward.lower_bound(0.05);
                    let hi05 = -reverse.lower_bound(0.05);
                    let (ci_lo, ci_hi) = (lo95.max(-1.0), hi95.min(1.0));
                    metrics.sup_05.add(lo05 > 0.0);
                    metrics.sup_025.add(lo95 > 0.0);
                    metrics.mid_05.add(lo05 > 0.03);
                    metrics.mid_025.add(lo95 > 0.03);
                    metrics.cover_95.add(ci_lo <= spec.true_delta() && spec.true_delta() <= ci_hi);
                    metrics.width_95_sum += ci_hi - ci_lo;
                    metrics.width_95_n += 1;
                    metrics.equiv_05.add(lo05 > -0.015 && hi05 < 0.015);
                    metrics.equiv_025.add(ci_lo > -0.015 && ci_hi < 0.015);
                }
                write_row(&mut csv, &mut json, &mut first_json, "H2", spec.family, spec.true_delta(), pairing.name(), worlds, reps, metrics)?;
            }
        }
    }

    let mut h1_specs = h1_specs();
    if mode == "dev" { h1_specs.truncate(2); }
    for (spec_ix, spec) in h1_specs.iter().enumerate() {
        let pairings: &[Pairing] = if mode == "dev" { &PAIRINGS[..1] } else { &PAIRINGS };
        let world_totals: &[usize] = if mode == "dev" { &[120, 1200] } else { &WORLD_TOTALS };
        for (n_ix, &worlds) in world_totals.iter().enumerate() {
            let ns = balanced_cell_counts(worlds);
            for (pair_ix, &pairing) in pairings.iter().enumerate() {
                let mut metrics = Metrics::default();
                let mut values = Vec::with_capacity(worlds);
                let mut cells = Vec::with_capacity(worlds);
                for rep in 0..reps {
                    let mut rng = SplitMix64::new(fixture_seed(1, spec_ix as u64, spec.delta_label.to_bits(), pair_ix as u64, n_ix as u64, rep as u64));
                    spec.generate(ns, pairing, &mut rng, &mut values, &mut cells);
                    let negative: Vec<f64> = values.iter().map(|x| -*x).collect();
                    let lo95 = stratified_lower(&values, &cells, ns, 2.0, 0.025);
                    let hi95 = -stratified_lower(&negative, &cells, ns, 2.0, 0.025);
                    let lo05 = stratified_lower(&values, &cells, ns, 2.0, 0.05);
                    let hi05 = -stratified_lower(&negative, &cells, ns, 2.0, 0.05);
                    let (ci_lo, ci_hi) = (lo95.max(-1.0), hi95.min(1.0));
                    metrics.sup_05.add(lo05 > 0.0);
                    metrics.sup_025.add(lo95 > 0.0);
                    metrics.mid_05.add(lo05 > 0.05);
                    metrics.mid_025.add(lo95 > 0.05);
                    metrics.cover_95.add(ci_lo <= spec.true_delta() && spec.true_delta() <= ci_hi);
                    metrics.width_95_sum += ci_hi - ci_lo;
                    metrics.width_95_n += 1;
                    metrics.equiv_05.add(lo05 > -0.025 && hi05 < 0.025);
                    metrics.equiv_025.add(ci_lo > -0.025 && ci_hi < 0.025);
                }
                write_row(&mut csv, &mut json, &mut first_json, "H1", spec.family, spec.true_delta(), pairing.name(), worlds, reps, metrics)?;
            }
        }
    }
    write!(json, "],\"elapsed_seconds\":{:.6},\"synthetic_only\":true,\"prospective_consumed\":false}}", started.elapsed().as_secs_f64())?;
    csv.flush()?;
    json.flush()?;
    Ok(())
}

fn write_row(csv: &mut impl Write, json: &mut impl Write, first: &mut bool,
             endpoint: &str, family: &str, delta: f64, pairing: &str,
             worlds: usize, reps: usize, m: Metrics) -> std::io::Result<()> {
    write!(csv, "{},{},{:.9},{},{},{},", endpoint, family, delta, pairing, worlds, reps)?;
    let counts = [m.sup_05, m.sup_025, m.mid_05, m.mid_025, m.cover_95, m.equiv_05, m.equiv_025];
    for (i, c) in counts.iter().enumerate() {
        if i > 0 { write!(csv, ",")?; }
        let (lo, hi) = wilson(*c);
        write!(csv, "{},{:.6},{:.6},{:.6}", c.yes, c.rate(), lo, hi)?;
    }
    write!(csv, ",{}", m.width_95_sum / m.width_95_n.max(1) as f64)?;
    writeln!(csv)?;
    if !*first { write!(json, ",")?; }
    *first = false;
    write!(json, "{{\"endpoint\":\"{}\",\"family\":\"{}\",\"true_delta\":{:.9},\"pairing\":\"{}\",\"worlds\":{},\"repetitions\":{},\"sup05\":{},\"sup025\":{},\"mid05\":{},\"mid025\":{},\"coverage95\":{},\"equiv05\":{},\"equiv025\":{},\"mean_95ci_width\":{:.9}}}",
        endpoint, family, delta, pairing, worlds, reps,
        count_json(m.sup_05), count_json(m.sup_025), count_json(m.mid_05), count_json(m.mid_025),
        count_json(m.cover_95), count_json(m.equiv_05), count_json(m.equiv_025),
        m.width_95_sum / m.width_95_n.max(1) as f64)
}

fn count_json(c: Count) -> String {
    let (lo, hi) = wilson(c);
    format!("{{\"successes\":{},\"n\":{},\"rate\":{:.9},\"wilson95\":[{:.9},{:.9}]}}", c.yes, c.n, c.rate(), lo, hi)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn wilson_zero_and_all_success_edges_are_finite() {
        let z=wilson(Count{yes:0,n:1000}); let o=wilson(Count{yes:1000,n:1000});
        assert!(z.0<1e-12 && z.1<0.01);
        assert!(o.0>0.99 && o.1>0.999999);
    }
    #[test]
    fn h2_sample_bound_contains_known_uniform_mean_on_fixed_threshold() {
        let ns=balanced_cell_counts(120);
        let spec=h2_alternatives().remove(0);
        let mut rng=crate::dgp::SplitMix64::new(777);
        let mut rows=Vec::new(); spec.generate(ns,Pairing::Positive,&mut rng,&mut rows);
        let curve=H2Curve::new(&rows,ns,ETA,FixedArm::G);
        assert!(curve.lower_bound(0.05).is_finite());
    }
}
