#[path = "../dgp.rs"]
#[allow(dead_code)]
mod dgp;
#[path = "../math.rs"]
#[allow(dead_code)]
mod math;

use dgp::{balanced_cell_counts, fixture_seed, Distribution, H2Spec, Pairing, SplitMix64};
use math::{FixedArm, H2Curve, Pair, ETA};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::PathBuf;

const TOTALS: [usize; 5] = [120, 300, 600, 900, 1200];
const PAIRINGS: [Pairing; 3] = [Pairing::Positive, Pairing::Independent, Pairing::Negative];
const REPS: usize = 2_000;

#[derive(Clone, Copy, Default)]
struct Count { yes: u64, n: u64 }

impl Count {
    fn push(&mut self, value: bool) { self.yes += u64::from(value); self.n += 1; }
    fn rate(self) -> f64 { self.yes as f64 / self.n as f64 }
    fn wilson(self) -> (f64, f64) {
        let n=self.n as f64; let p=self.rate(); let z=1.959_963_984_540_054; let z2=z*z;
        let den=1.0+z2/n; let center=(p+z2/(2.0*n))/den;
        let half=z*((p*(1.0-p)/n+z2/(4.0*n*n)).sqrt())/den;
        ((center-half).max(0.0),(center+half).min(1.0))
    }
}

fn main() -> std::io::Result<()> {
    let out=std::env::args().nth(1).map(PathBuf::from)
        .unwrap_or_else(||PathBuf::from("results/equivalence-boundary"));
    fs::create_dir_all(&out)?;
    let mut csv=BufWriter::new(File::create(out.join("equivalence_boundary.csv"))?);
    let mut json=BufWriter::new(File::create(out.join("equivalence_boundary.json"))?);
    writeln!(csv,"family,delta,pairing,worlds,repetitions,equiv05_n,equiv05_rate,equiv05_wilson_low,equiv05_wilson_high,equiv025_n,equiv025_rate,equiv025_wilson_low,equiv025_wilson_high,coverage95_n,coverage95_rate,coverage95_wilson_low,coverage95_wilson_high,mean_95ci_width")?;
    write!(json,"{{\"schema\":\"gen04_h2_equivalence_boundary_supplement/v1\",\"repetitions_per_fixture\":{REPS},\"rows\":[")?;
    let smooth=Distribution::new(&[(0.20,0.70,1.0)]);
    let near=Distribution::new(&[(0.20,0.22,0.20),(0.64,0.66,0.80)]);
    let unequal=Distribution::new(&[(0.20,0.22,0.20),(0.48,0.88,0.80)]);
    let bases=[("smooth_uniform",smooth),("near_atom_two_band",near),("unequal_upper_variance",unequal)];
    let mut first=true;
    for (family_ix,(family,base)) in bases.iter().enumerate() {
        for delta in [-0.015,0.015] {
            let spec=H2Spec{family, p:base.clone(),g:base.shifted(delta),delta_label:delta,offset_cells:true};
            for (n_ix,&worlds) in TOTALS.iter().enumerate() {
                let ns=balanced_cell_counts(worlds);
                for (pair_ix,&pairing) in PAIRINGS.iter().enumerate() {
                    let mut eq05=Count::default(); let mut eq025=Count::default();
                    let mut cover=Count::default(); let mut width=0.0;
                    let mut rows:Vec<Pair>=Vec::with_capacity(worlds);
                    for rep in 0..REPS {
                        let mut rng=SplitMix64::new(fixture_seed(22,family_ix as u64,delta.to_bits(),pair_ix as u64,n_ix as u64,rep as u64));
                        spec.generate(ns,pairing,&mut rng,&mut rows);
                        let forward=H2Curve::new(&rows,ns,ETA,FixedArm::G);
                        let reverse=H2Curve::new(&rows,ns,ETA,FixedArm::P);
                        let l95=forward.lower_bound(0.025); let u95=-reverse.lower_bound(0.025);
                        let l90=forward.lower_bound(0.05); let u90=-reverse.lower_bound(0.05);
                        let (lo,hi)=(l95.max(-1.0),u95.min(1.0));
                        cover.push(lo<=delta && delta<=hi); width+=hi-lo;
                        eq05.push(l90>-0.015 && u90<0.015);
                        eq025.push(lo>-0.015 && hi<0.015);
                    }
                    let (a,b)=eq05.wilson();let(c,d)=eq025.wilson();let(e,f)=cover.wilson();
                    writeln!(csv,"{family},{delta:.9},{},{worlds},{REPS},{},{:.6},{:.6},{:.6},{},{:.6},{:.6},{:.6},{},{:.6},{:.6},{:.6},{:.9}",
                        pairing.name(),eq05.yes,eq05.rate(),a,b,eq025.yes,eq025.rate(),c,d,cover.yes,cover.rate(),e,f,width/REPS as f64)?;
                    if !first {write!(json,",")?;} first=false;
                    write!(json,"{{\"family\":\"{family}\",\"delta\":{delta:.9},\"pairing\":\"{}\",\"worlds\":{worlds},\"repetitions\":{REPS},\"equiv05\":{},\"equiv025\":{},\"coverage95\":{},\"mean_95ci_width\":{:.9}}}",
                        pairing.name(),count_json(eq05),count_json(eq025),count_json(cover),width/REPS as f64)?;
                }
            }
        }
    }
    write!(json,"]}}")?; csv.flush()?;json.flush()?;Ok(())
}

fn count_json(c:Count)->String {let(a,b)=c.wilson();format!("{{\"successes\":{},\"n\":{},\"rate\":{:.9},\"wilson95\":[{:.9},{:.9}]}}",c.yes,c.n,c.rate(),a,b)}
