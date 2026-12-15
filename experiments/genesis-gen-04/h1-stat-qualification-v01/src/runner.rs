use crate::dgp::{balanced_cell_counts, generate, seed, Family, Pairing, SplitMix64};
use crate::inference::{sebb_interval, welch_interval, wilson, Interval};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::Path;
use std::time::Instant;

const QUAL_REPS: usize = 2_000;
const TOTALS: [usize; 4] = [120, 300, 600, 1_200];
const DELTAS: [f64; 10] = [-0.10, -0.04, -0.025, 0.0, 0.025, 0.04, 0.05, 0.06, 0.10, 0.1765];

#[derive(Clone, Copy, Debug, Default)]
struct Count { yes: u64, n: u64 }
impl Count { fn add(&mut self, b: bool) { self.n+=1; self.yes+=u64::from(b); } fn rate(self)->f64 { self.yes as f64/self.n.max(1) as f64 } }

#[derive(Clone, Copy, Debug, Default)]
struct Metrics {
    sup05: Count, sup025: Count, mid05: Count, mid025: Count,
    coverage95: Count, equiv05: Count, equiv025: Count,
    width95: f64, mean_estimate: f64, mean_df: f64, mean_se: f64, degenerate: u64,
}

pub fn run(mode: &str, out_dir: &Path) -> std::io::Result<()> {
    let started=Instant::now(); fs::create_dir_all(out_dir)?;
    let smoke=mode=="smoke";
    let reps=if smoke { 100 } else { QUAL_REPS };
    let families: &[Family]=if smoke { &Family::ALL[..2] } else { &Family::ALL };
    let deltas: &[f64]=if smoke { &[0.0,0.10] } else { &DELTAS };
    let totals: &[usize]=if smoke { &[120] } else { &TOTALS };
    let pairings: &[Pairing]=if smoke { &Pairing::ALL[..2] } else { &Pairing::ALL };
    let mut csv=BufWriter::new(File::create(out_dir.join("results.csv"))?);
    let mut json=BufWriter::new(File::create(out_dir.join("results.json"))?);
    writeln!(csv,"method,family,power_gate_included,pairing,true_delta,worlds,repetitions,sup05_count,sup05_rate,sup05_wilson_low,sup05_wilson_high,sup025_count,sup025_rate,sup025_wilson_low,sup025_wilson_high,mid05_count,mid05_rate,mid05_wilson_low,mid05_wilson_high,mid025_count,mid025_rate,mid025_wilson_low,mid025_wilson_high,coverage95_count,coverage95_rate,coverage95_wilson_low,coverage95_wilson_high,equiv05_count,equiv05_rate,equiv05_wilson_low,equiv05_wilson_high,equiv025_count,equiv025_rate,equiv025_wilson_low,equiv025_wilson_high,mean_95ci_width,mean_estimate,mean_df,mean_se,degenerate_count")?;
    write!(json,"{{\"schema\":\"gen04_h1_stat_qualification_v01/v1\",\"mode\":\"{}\",\"repetitions_per_fixture\":{},\"synthetic_only\":true,\"prospective_consumed\":false,\"rows\":[",mode,reps)?;
    let mut first=true;
    for &family in families { for &delta in deltas { for &pairing in pairings { for &worlds in totals {
        let ns=balanced_cell_counts(worlds); let mut m_w=Metrics::default(); let mut m_s=Metrics::default();
        let mut diffs=Vec::with_capacity(worlds); let mut cells=Vec::with_capacity(worlds);
        for rep in 0..reps {
            let mut rng=SplitMix64::new(seed(family,delta,pairing,worlds,rep));
            generate(family,delta,pairing,ns,&mut rng,&mut diffs,&mut cells);
            let w05=welch_interval(&diffs,&cells,ns,0.05); let w025=welch_interval(&diffs,&cells,ns,0.025);
            let s05=sebb_interval(&diffs,&cells,ns,0.05); let s025=sebb_interval(&diffs,&cells,ns,0.025);
            update(&mut m_w,w05,w025,delta); update(&mut m_s,s05,s025,delta);
        }
        write_row(&mut csv,&mut json,&mut first,"stratified_welch_satterthwaite",family,pairing,delta,worlds,reps,m_w)?;
        write_row(&mut csv,&mut json,&mut first,"sebb_reference",family,pairing,delta,worlds,reps,m_s)?;
    }}}}
    write!(json,"],\"elapsed_seconds\":{:.6}}}",started.elapsed().as_secs_f64())?;
    csv.flush()?; json.flush()?; Ok(())
}

fn update(m:&mut Metrics, ci05:Interval, ci025:Interval, truth:f64) {
    m.sup05.add(ci05.low>0.0); m.sup025.add(ci025.low>0.0);
    m.mid05.add(ci05.low>0.05); m.mid025.add(ci025.low>0.05);
    m.coverage95.add(ci025.low<=truth && truth<=ci025.high);
    m.equiv05.add(ci05.low> -0.025 && ci05.high<0.025);
    m.equiv025.add(ci025.low> -0.025 && ci025.high<0.025);
    m.width95+=ci025.high-ci025.low;
    m.mean_estimate+=ci025.mean;
    if ci025.df.is_finite() { m.mean_df+=ci025.df; }
    if ci025.se.is_finite() { m.mean_se+=ci025.se; }
    m.degenerate+=u64::from(ci025.degenerate);
}

fn write_row(csv:&mut impl Write,json:&mut impl Write,first:&mut bool,method:&str,family:Family,pairing:Pairing,
             delta:f64,worlds:usize,reps:usize,m:Metrics)->std::io::Result<()> {
    write!(csv,"{},{},{},{},{:.4},{},{},",method,family.name(),family.power_eligible(),pairing.name(),delta,worlds,reps)?;
    let counts=[m.sup05,m.sup025,m.mid05,m.mid025,m.coverage95,m.equiv05,m.equiv025];
    for (i,c) in counts.iter().enumerate() { if i>0 {write!(csv,",")?;} let (lo,hi)=wilson(c.yes,c.n); write!(csv,"{},{:.6},{:.6},{:.6}",c.yes,c.rate(),lo,hi)?; }
    writeln!(csv,",{:.9},{:.9},{:.9},{:.9},{}",m.width95/reps as f64,m.mean_estimate/reps as f64,m.mean_df/reps as f64,m.mean_se/reps as f64,m.degenerate)?;
    if !*first {write!(json,",")?;} *first=false;
    write!(json,"{{\"method\":\"{}\",\"family\":\"{}\",\"power_gate_included\":{},\"pairing\":\"{}\",\"true_delta\":{:.4},\"worlds\":{},\"repetitions\":{},\"sup05\":{},\"sup025\":{},\"mid05\":{},\"mid025\":{},\"coverage95\":{},\"equiv05\":{},\"equiv025\":{},\"mean_95ci_width\":{:.9},\"mean_estimate\":{:.9},\"mean_df\":{:.9},\"mean_se\":{:.9},\"degenerate_count\":{}}}",
        method,family.name(),family.power_eligible(),pairing.name(),delta,worlds,reps,json_count(m.sup05),json_count(m.sup025),json_count(m.mid05),json_count(m.mid025),json_count(m.coverage95),json_count(m.equiv05),json_count(m.equiv025),m.width95/reps as f64,m.mean_estimate/reps as f64,m.mean_df/reps as f64,m.mean_se/reps as f64,m.degenerate)
}

fn json_count(c:Count)->String { let (lo,hi)=wilson(c.yes,c.n); format!("{{\"successes\":{},\"n\":{},\"rate\":{:.9},\"wilson95\":[{:.9},{:.9}]}}",c.yes,c.n,c.rate(),lo,hi) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn primary_design_is_120_and_diagnostic_sizes_are_frozen() { assert_eq!(TOTALS,[120,300,600,1200]); assert_eq!(QUAL_REPS,2000); }
    #[test]
    fn metric_conventions_separate_superiority_mid_and_equivalence() {
        let mut m=Metrics::default();
        update(&mut m,Interval{mean:0.12,low:0.08,high:0.16,..Interval::default()},Interval{mean:0.12,low:0.07,high:0.17,..Interval::default()},0.12);
        assert_eq!(m.sup05.yes,1); assert_eq!(m.mid05.yes,1); assert_eq!(m.coverage95.yes,1); assert_eq!(m.equiv05.yes,0);
    }
}
