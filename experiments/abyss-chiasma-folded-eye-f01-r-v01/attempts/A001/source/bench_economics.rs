use abyss_chiasma_folded_eye_f01_r::fixed::{apply_sparse,Edit,Fixed};
use std::env;
use std::fs::File;
use std::hint::black_box;
use std::io::{BufRead,BufReader};
use std::time::Instant;

struct Case { name:String, dim:usize, q:Vec<u32>, x:Vec<u32>, qe:Vec<Edit>, xe:Vec<Edit>, q2:Vec<u32>, x2:Vec<u32>, base:Fixed<18>, touched:usize }
fn bits(s:&str)->Vec<u32>{if s.is_empty(){return Vec::new()}s.split(',').map(|x|u32::from_str_radix(x,16).unwrap()).collect()}
fn edits(s:&str)->Vec<Edit>{if s.is_empty(){return Vec::new()}s.split(',').map(|p|{let(i,b)=p.split_once(':').unwrap();Edit{index:i.parse().unwrap(),bits:u32::from_str_radix(b,16).unwrap()}}).collect()}
fn load(path:&str)->Vec<Case>{
 let f=File::open(path).unwrap();let mut rows=Vec::new();
 for line in BufReader::new(f).lines(){let l=line.unwrap();let p:Vec<_>=l.split('|').collect();assert_eq!(p.len(),7);
 let q=bits(p[3]);let x=bits(p[4]);let qe=edits(p[5]);let xe=edits(p[6]);let base=Fixed::<18>::recompute(&q,&x).unwrap();
 let mut q2=q.clone();let mut x2=x.clone();let mut probe=base;let touched=apply_sparse(&mut q2,&mut x2,&qe,&xe,&mut probe).unwrap();
 rows.push(Case{name:p[0].to_string(),dim:p[2].parse().unwrap(),q,x,qe,xe,q2,x2,base,touched});
 }
 rows
}
fn percentile(v:&[u128],p:usize)->u128{let mut x=v.to_vec();x.sort_unstable();x[((x.len()-1)*p+99)/100]}
fn main(){
 let path=env::args().nth(1).expect("fixture path");let cases=load(&path);let rounds=24;
 let mut direct=Vec::with_capacity(rounds*cases.len());let mut incremental=Vec::with_capacity(rounds*cases.len());
 let mut construction=Vec::with_capacity(rounds*cases.len());
 for r in 0..rounds{
  for step in 0..cases.len(){
   let i=if r%2==0{step}else{cases.len()-1-step};let c=&cases[i];
   if r%2==0{
    let t=Instant::now();let score=Fixed::<18>::recompute(black_box(&c.q2),black_box(&c.x2)).unwrap();black_box(score);direct.push(t.elapsed().as_nanos());
    let mut q=c.q.clone();let mut x=c.x.clone();let mut acc=c.base;let t=Instant::now();let n=apply_sparse(&mut q,&mut x,&c.qe,&c.xe,&mut acc).unwrap();black_box((acc,n));incremental.push(t.elapsed().as_nanos());
   }else{
    let mut q=c.q.clone();let mut x=c.x.clone();let mut acc=c.base;let t=Instant::now();let n=apply_sparse(&mut q,&mut x,&c.qe,&c.xe,&mut acc).unwrap();black_box((acc,n));incremental.push(t.elapsed().as_nanos());
    let t=Instant::now();let score=Fixed::<18>::recompute(black_box(&c.q2),black_box(&c.x2)).unwrap();black_box(score);direct.push(t.elapsed().as_nanos());
   }
   let t=Instant::now();black_box(Fixed::<18>::recompute(black_box(&c.q),black_box(&c.x)).unwrap());construction.push(t.elapsed().as_nanos());
  }
 }
 let direct_med=percentile(&direct,50);let inc_med=percentile(&incremental,50);
 let rows=cases.len();let savings=direct_med.saturating_sub(inc_med);
 println!("{{\"schema\":\"CHIASMA-F01R-WARM-RESIDENT-ECONOMICS-V01\",\"population\":\"{}\",\"rows\":{},\"rounds\":{},\"observations_per_arm\":{},\"direct_update_ns_p50\":{},\"direct_update_ns_p95\":{},\"incremental_update_ns_p50\":{},\"incremental_update_ns_p95\":{},\"initial_exact_acquisition_ns_p50\":{},\"construction_charged_per_generation\":true,\"direct_products_per_update_mean\":{},\"incremental_products_per_update_mean\":{},\"cached_accumulator_bytes\":72,\"retained_source_bytes_per_row_mean\":{},\"timing_scope\":\"warm resident Rust kernel only; parsing, producer admission, checker, storage, cold reads, authentication and end-to-end delivery excluded\",\"order\":\"counterbalanced traversal order over frozen rows; direct and incremental arm order alternates by round\",\"rounds_paired\":true}}",
 cases[0].name,rows,rounds,direct.len(),direct_med,percentile(&direct,95),inc_med,percentile(&incremental,95),percentile(&construction,50),
 cases.iter().map(|c|c.dim as u128).sum::<u128>()/rows as u128,
 cases.iter().map(|c|2*c.touched as u128).sum::<u128>()/rows as u128,
 cases.iter().map(|c|8*c.dim as u128).sum::<u128>()/rows as u128);
}
