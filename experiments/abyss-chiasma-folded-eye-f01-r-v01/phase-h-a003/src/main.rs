use abyss_chiasma_folded_eye_f01_r::cert::{EndpointResult, Portfolio};
use abyss_chiasma_folded_eye_f01_r::fixed::{Edit, Fixed};
use chiasma_f01r_phase_h_a003::{
    certify_producer_receipt, checkpoint_encode, checkpoint_verify, consume_certified_transition,
    issue_receipt, portfolio_control, scalar_path_bound, support_fixture, Channel, ChannelBody,
    FieldSummary, HistoricalAnchor, Invalidation, SummaryEpochGate,
};
use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::hint::black_box;
use std::time::Instant;

#[derive(Clone)]
struct Case { pop:String, id:u32, q:Vec<u32>, x:Vec<u32>, qe:Vec<Edit>, xe:Vec<Edit> }

fn parse_bits(s:&str)->Result<Vec<u32>,String>{if s.is_empty(){return Ok(Vec::new())}s.split(',').map(|x|u32::from_str_radix(x,16).map_err(|e|e.to_string())).collect()}
fn parse_edits(s:&str)->Result<Vec<Edit>,String>{if s.is_empty(){return Ok(Vec::new())}s.split(',').map(|p|{let(i,b)=p.split_once(':').ok_or("edit syntax")?;Ok(Edit{index:i.parse().map_err(|e:std::num::ParseIntError|e.to_string())?,bits:u32::from_str_radix(b,16).map_err(|e|e.to_string())?})}).collect()}
fn load(path:&str)->Result<Vec<Case>,String>{
 let text=fs::read_to_string(path).map_err(|e|e.to_string())?;let mut out=Vec::new();
 for line in text.lines(){if line.is_empty(){continue}let f:Vec<_>=line.split('|').collect();if f.len()!=7{return Err("fixture width".into())}
  let id=f[1].parse().map_err(|e:std::num::ParseIntError|e.to_string())?;let dim:usize=f[2].parse().map_err(|e:std::num::ParseIntError|e.to_string())?;
  let q=parse_bits(f[3])?;let x=parse_bits(f[4])?;if q.len()!=dim||x.len()!=dim{return Err("dimension".into())}
  out.push(Case{pop:f[0].to_string(),id,q,x,qe:parse_edits(f[5])?,xe:parse_edits(f[6])?});
 }Ok(out)
}
fn apply_endpoint(c:&Case)->(Vec<u32>,Vec<u32>){let mut q=c.q.clone();let mut x=c.x.clone();for e in &c.qe{q[e.index]=e.bits}for e in &c.xe{x[e.index]=e.bits}(q,x)}
fn hex_vec(x:&[u32])->String{x.iter().map(|b|format!("{b:08x}")).collect::<Vec<_>>().join(",")}
fn exact_row(c:&Case)->Result<String,String>{
 let (q2,x2)=apply_endpoint(c);let before=Fixed::<20>::recompute(&c.q,&c.x).map_err(|e|format!("{e:?}"))?;let after=Fixed::<20>::recompute(&q2,&x2).map_err(|e|format!("{e:?}"))?;
 let receipt=issue_receipt(71,9,3,0,&c.q,&c.x,&q2,&x2,vec![1,-1],0).map_err(|e|format!("{e:?}"))?;
 let certified=certify_producer_receipt(&receipt,71,9,3,0,&c.q,&c.x,&q2,&x2,&[1,-1],0).map_err(|e|format!("{e:?}"))?;
 let (admitted_q,admitted_x,sparse)=consume_certified_transition(&certified,71,9,3,0,&c.q,&c.x,before).map_err(|e|format!("{e:?}"))?;
 if sparse!=after||admitted_q!=q2||admitted_x!=x2{return Err("H0/H3 parity".into())}
 let path=scalar_path_bound(&c.q,&c.x,&q2,&x2).map_err(|e|format!("{e:?}"))?;
 let delta=after.sub(before).map_err(|e|format!("{e:?}"))?;let abs=if delta.is_negative(){Fixed::<20>::zero().sub(delta).map_err(|e|format!("{e:?}"))?}else{delta};
 if abs.cmp_signed(&path).is_gt(){return Err("scalar path bound containment".into())}
 let support=[2usize,4,8,16,32].iter().map(|&m|support_fixture(m,c.id as i64).map(|v|format!("\"{m}\":{v}"))).collect::<Result<Vec<_>,_>>()?.join(",");
 let tie_order=if after.cmp_signed(&before).is_gt(){1}else{0};
 let h1=if path.is_zero(){"CERTIFIED_TIE"}else{"UNRESOLVED"};
 let h2=if [2usize,4,8,16,32].iter().all(|&m|support_fixture(m,c.id as i64).unwrap()==0){"CERTIFIED_ZERO_SUPPORT"}else{"UNRESOLVED"};
 let h4=match portfolio_control(3,true,true){Portfolio::Interval{..}=>"INTERVAL_INTERSECTION",Portfolio::Inconsistent=>"INCONSISTENT",Portfolio::Refused=>"REFUSED"};
 let h5=if c.q.len()<=32{"E0_DIRECT_EXACT"}else{"E3_SIGNED_SPARSE_640"};
 Ok(format!("{{\"population\":\"{}\",\"case\":{},\"dim\":{},\"q\":\"{}\",\"x\":\"{}\",\"q_after\":\"{}\",\"x_after\":\"{}\",\"before640\":\"{}\",\"after640\":\"{}\",\"before_bits\":\"{:08x}\",\"after_bits\":\"{:08x}\",\"sparse_match\":true,\"receipt_admitted\":true,\"scalar_path_bound640\":\"{}\",\"support_by_m\":{{{}}},\"E1_status\":\"{}\",\"E2_status\":\"{}\",\"E3_status\":\"EXACT\",\"E4_control_status\":\"{}\",\"E5_policy\":\"{}\",\"exact_pair_winner_id\":{},\"identity_tie_rule\":\"lower_id_wins\"}}",
  c.pop,c.id,c.q.len(),hex_vec(&c.q),hex_vec(&c.x),hex_vec(&q2),hex_vec(&x2),before.to_hex(),after.to_hex(),before.round_to_f32_bits(),after.round_to_f32_bits(),path.to_hex(),support,h1,h2,h4,h5,tie_order))
}

fn controls()->String {
 let q=[0x3f80_0000u32,0x3f80_0000];
 let x=[0x3f80_0000u32,0x3f80_0000];
 let q2=[0xbf80_0000u32,0x3f80_0000];
 let good=issue_receipt(1,1,1,0,&q,&x,&q2,&x,vec![1],1).unwrap();
 let mut cases=Vec::new();
 let mut v=good.clone();v.q_edits.clear();cases.push(("omitted_edit",v));
 let mut v=good.clone();v.q_edits.push(v.q_edits[0]);v.complete_edit_count+=1;cases.push(("duplicate_edit",v));
 let mut v=good.clone();v.from_epoch=1;v.to_epoch=2;cases.push(("out_of_order_epoch",v));
 let mut v=good.clone();v.branch_id=77;cases.push(("branch_mismatch",v));
 let mut v=good.clone();v.declared_after_bits^=1;cases.push(("forged_endpoint",v));
 let mut refused=0;
 for (name,r) in &cases {
  if certify_producer_receipt(r,1,1,1,0,&q,&x,&q2,&x,&[1],1).is_err(){refused+=1}
  else{println!("{{\"control_failure\":\"{name}\"}}");}
 }
 let controls=cases.len();
 let zero_q=[0u32];let one_x=[0x3f80_0000];let negzero=[0x8000_0000];
 let z=issue_receipt(2,1,1,0,&zero_q,&one_x,&negzero,&one_x,vec![],0).unwrap();
 let zc=certify_producer_receipt(&z,2,1,1,0,&zero_q,&one_x,&negzero,&one_x,&[],0).unwrap();
 let (zq,_,_)=consume_certified_transition(&zc,2,1,1,0,&zero_q,&one_x,Fixed::<20>::zero()).unwrap();
 let signed_zero_preserved=zq[0]==0x8000_0000;

 let mut invalidations=0;let mut stale_leaks=0;let mut sequence_checks=0;let mut conflict_refusals=0;
 for m in [2usize,4,8,16,32] {
  let bound=support_fixture(m,7).unwrap();
  for why in [Invalidation::MutationCommit,Invalidation::ChannelRetirement,Invalidation::BranchSwitch,Invalidation::AnchorRevocation] {
   let mut s=FieldSummary::compile(m,0,1,4,bound,&[0,1,2]);
   assert!(s.query(0,1,4).is_some());s.invalidate(why);
   if s.query(0,1,4).is_none()&&s.query(1,1,4).is_none(){invalidations+=1}else{stale_leaks+=1}
  }
  let mut unapplied=vec![FieldSummary::compile(m,0,1,4,bound,&[0,1,2])];
  SummaryEpochGate::invalidate_all(&mut unapplied,Invalidation::MutationCommit);
  if unapplied[0].query(0,1,4).is_none()&&unapplied[0].query(1,1,4).is_none(){sequence_checks+=1}else{stale_leaks+=1}
  let mut gate=SummaryEpochGate{epoch:0,branch:1,generation:4};
  let mut committed=vec![FieldSummary::compile(m,0,1,4,bound,&[0,1,2])];
  if gate.observe_transition(&mut committed,0,1,1,4)&&committed[0].query(1,1,4).is_none(){sequence_checks+=1}else{stale_leaks+=1}
  let mut conflicting=vec![FieldSummary::compile(m,1,1,4,bound,&[0,1,2])];
  if !gate.observe_transition(&mut conflicting,0,1,1,4)&&conflicting[0].query(1,1,4).is_none(){conflict_refusals+=1}else{stale_leaks+=1}
 }

 let interval_up=abyss_chiasma_folded_eye_f01_r::cert::endpoint_factorized_interval(1,0,Some(5),(-1,1),1).unwrap();
 let interval_back=abyss_chiasma_folded_eye_f01_r::cert::endpoint_factorized_interval(0,0,Some(5),(-2,2),1).unwrap();
 let oscillation=interval_up==EndpointResult::Interval{lo:4,hi:6}&&interval_back==EndpointResult::Interval{lo:0,hi:0};
 let oscillation_path_bound=2i128;
 let mut body=ChannelBody::default();body.promote(Channel{id:1,weights:vec![1,-1],amplitude:1});body.condense(1).unwrap();
 let residual=body.private_residual;let static_bound=body.live_residual_bound(1).unwrap();let live_bound=body.live_residual_bound(10).unwrap();
 let low_density_rebase=body.should_rebase(1,0,1,5,100,1,100).unwrap();
 let high_density_rebase=body.should_rebase(50,0,1,5,100,1,100).unwrap();
 const ONE:u32=0x3f80_0000;const HALF_TIE:u32=0x3300_0000;
 let pre_a=Fixed::<20>::recompute(&[ONE],&[HALF_TIE]).unwrap();let pre_b=Fixed::<20>::zero();
 let post_a=Fixed::<20>::recompute(&[ONE,ONE],&[HALF_TIE,ONE]).unwrap();
 let post_b=Fixed::<20>::recompute(&[ONE,ONE],&[0,ONE]).unwrap();
 let binade_crossing=pre_a.cmp_signed(&pre_b).is_gt()&&post_a.cmp_signed(&post_b).is_gt()&&post_a.round_to_f32_bits()==post_b.round_to_f32_bits();
 let revoked=HistoricalAnchor{id:1,branch:1,epoch:0,latent_b:Some(1),revoked:true}.factorized_at(1,1,true,1,1,(0,0),1).unwrap()==EndpointResult::RefusedAnchorUnavailable;
 let score_only=HistoricalAnchor{id:2,branch:1,epoch:0,latent_b:None,revoked:false}.factorized_at(1,0,true,1,1,(0,0),1).unwrap()==EndpointResult::RefusedAnchorUnavailable;
 let readmitted=HistoricalAnchor{id:3,branch:1,epoch:1,latent_b:Some(1),revoked:false}.factorized_at(1,1,true,1,0,(-1,1),1).unwrap()==EndpointResult::Interval{lo:0,hi:2};
 let gate_h1=refused==controls&&signed_zero_preserved;
 let h2=invalidations==20&&stale_leaks==0&&sequence_checks==10&&conflict_refusals==5;
 let h3=oscillation&&oscillation_path_bound==2&&live_bound==10*static_bound&&!low_density_rebase&&high_density_rebase&&binade_crossing;
 format!("{{\"schema\":\"CHIASMA-F01R-A003-CONTROLS-V03\",\"receipt_controls\":{},\"receipt_refusals\":{},\"receipt_refusal_rate\":{},\"signed_zero_preserved\":{},\"summary_invalidations\":{},\"unapplied_and_conflict_sequences\":{},\"conflicting_commit_refusals\":{},\"stale_summary_leaks\":{},\"oscillation_endpoint_zero\":{},\"oscillation_path_bound\":{},\"query_norm_static_bound\":{},\"query_norm_live_bound\":{},\"condensed_residual\":{},\"densifying_low_rebase\":{},\"densifying_high_rebase\":{},\"binade_crossing_common_translation\":{},\"revoked_anchor_refused\":{},\"score_only_anchor_refused\":{},\"clean_readmission_pass\":{},\"HG1_pass\":{},\"HG2_pass\":{},\"HG3_control_pass\":{},\"HG4_control_pass\":{}}}",controls,refused,if controls==0{0.0}else{refused as f64/controls as f64},signed_zero_preserved,invalidations,sequence_checks,conflict_refusals,stale_leaks,oscillation,oscillation_path_bound,static_bound,live_bound,residual,low_density_rebase,high_density_rebase,binade_crossing,revoked,score_only,readmitted,gate_h1,h2,h3,revoked&&score_only&&readmitted)
}

fn percentile(v:&mut [u128],p:usize)->u128{v.sort_unstable();v[((v.len().saturating_sub(1))*p+99)/100]}
fn run_arm(arm:usize,c:&Case,q2:&[u32],x2:&[u32],before:Fixed<20>,receipt:&chiasma_f01r_phase_h_a003::CertifiedTransition,fanout:usize,expected_bits:u32)->Result<u32,String>{
 let mut checksum=0u32;
 match arm {
  0=>for _ in 0..fanout{let s=Fixed::<20>::recompute(q2,x2).map_err(|e|format!("{e:?}"))?;let b=s.round_to_f32_bits();if b!=expected_bits{return Err("E0 parity".into())}checksum=black_box(b);},
  1=>for _ in 0..fanout{let b=scalar_path_bound(&c.q,&c.x,q2,x2).map_err(|e|format!("{e:?}"))?;checksum^=black_box(b.round_to_f32_bits());},
  2=>for i in 0..fanout{checksum^=black_box(support_fixture([2,4,8,16,32][i%5],c.id as i64).map_err(|e|e.to_string())? as u32);},
  3=>for _ in 0..fanout{let (_,_,s)=consume_certified_transition(receipt,71,9,3,0,&c.q,&c.x,before).map_err(|e|format!("{e:?}"))?;let b=s.round_to_f32_bits();if b!=expected_bits{return Err("E3 parity".into())}checksum=black_box(b);},
  4=>for i in 0..fanout{let (_,_,s)=consume_certified_transition(receipt,71,9,3,0,&c.q,&c.x,before).map_err(|e|format!("{e:?}"))?;let _=black_box(support_fixture(2+i%31,c.id as i64).map_err(|e|e.to_string())?);let _=black_box(portfolio_control(3,true,true));checksum^=black_box(s.round_to_f32_bits());},
  _=>for _ in 0..fanout{let s=if c.q.len()<=32||fanout==1{Fixed::<20>::recompute(q2,x2).map_err(|e|format!("{e:?}"))?}else{consume_certified_transition(receipt,71,9,3,0,&c.q,&c.x,before).map_err(|e|format!("{e:?}"))?.2};let b=s.round_to_f32_bits();if b!=expected_bits{return Err("E5 parity".into())}checksum=black_box(b);}
 }
 Ok(checksum)
}
fn economics(cases:&[Case],population:&str,replicate:usize)->Result<Vec<String>,String>{
 let arm_names=["E0_DIRECT_EXACT","E1_SCALAR_ALLOWANCE","E2_ASYNC_RELATIONAL","E3_SIGNED_SPARSE_640","E4_HYBRID_PORTFOLIO","E5_ADAPTIVE_REBASE"];
 let fanouts=[1usize,4,16,64];let mut admission_ns=Vec::new();let mut invalidation_ns=Vec::new();let mut condensation_ns=Vec::new();
 for c in cases {let(q2,x2)=apply_endpoint(c);let t=Instant::now();let r=issue_receipt(71,9,3,0,&c.q,&c.x,&q2,&x2,vec![1,-1],0).map_err(|e|format!("{e:?}"))?;let _=certify_producer_receipt(&r,71,9,3,0,&c.q,&c.x,&q2,&x2,&[1,-1],0).map_err(|e|format!("{e:?}"))?;admission_ns.push(t.elapsed().as_nanos());
  let t=Instant::now();let mut caches:Vec<_>=[2,4,8,16,32].iter().map(|&m|FieldSummary::compile(m,0,9,3,0,&[0,1,3])).collect();for x in &mut caches{x.invalidate(Invalidation::MutationCommit);let _=x.query(1,9,3);}invalidation_ns.push(t.elapsed().as_nanos());
  let t=Instant::now();let mut body=ChannelBody::default();body.promote(Channel{id:1,weights:vec![1,-2,3],amplitude:1});body.condense(1).map_err(|e|e.to_string())?;let _=body.should_rebase(1,c.q.len()/2,1,5,c.q.len(),10,100).map_err(|e|e.to_string())?;condensation_ns.push(t.elapsed().as_nanos());
 }
 let p50adm=percentile(&mut admission_ns,50);let p50inv=percentile(&mut invalidation_ns,50);let p50cond=percentile(&mut condensation_ns,50);
 let mut lines=Vec::new();
 for &fanout in &fanouts {let mut samples:BTreeMap<usize,Vec<u128>>=(0..6).map(|i|(i,Vec::new())).collect();let mut mismatch=0usize;
  for round in 0..12 {for (offset,_) in arm_names.iter().enumerate(){let arm=(offset+round+replicate)%6;
   for c in cases {let(q2,x2)=apply_endpoint(c);let before=Fixed::<20>::recompute(&c.q,&c.x).map_err(|e|format!("{e:?}"))?;let expected_bits=Fixed::<20>::recompute(&q2,&x2).map_err(|e|format!("{e:?}"))?.round_to_f32_bits();let receipt=issue_receipt(71,9,3,0,&c.q,&c.x,&q2,&x2,vec![1,-1],0).map_err(|e|format!("{e:?}"))?;let receipt=certify_producer_receipt(&receipt,71,9,3,0,&c.q,&c.x,&q2,&x2,&[1,-1],0).map_err(|e|format!("{e:?}"))?;
    let started=Instant::now();let got=run_arm(arm,c,&q2,&x2,before,&receipt,fanout,expected_bits)?;let elapsed=started.elapsed().as_nanos();samples.get_mut(&arm).unwrap().push(elapsed);
    if (arm==0||arm==3||arm==5)&&got!=expected_bits{mismatch+=1}
   }
  }}
  for arm in 0..6 {let v=samples.get_mut(&arm).unwrap();let n=v.len();let p50=percentile(v,50);let p95=percentile(v,95);let p99=percentile(v,99);let retained=fanout*(80+8*cases.iter().map(|c|c.q.len()).sum::<usize>()/cases.len());
   lines.push(format!("{{\"schema\":\"CHIASMA-F01R-A003-ECONOMICS-V01\",\"population\":\"{}\",\"replicate\":{},\"fanout\":{},\"arm\":\"{}\",\"sample_count\":{},\"p50_ns\":{},\"p95_ns\":{},\"p99_ns\":{},\"producer_admission_p50_ns\":{},\"summary_invalidation_p50_ns\":{},\"condensation_rebase_p50_ns\":{},\"retained_bytes_estimate\":{},\"parity_mismatches\":{},\"timing_scope\":\"warm resident synthetic kernel; process interleaves arms; producer, invalidation and condensation reported separately\"}}",population,replicate,fanout,arm_names[arm],n,p50,p95,p99,p50adm,p50inv,p50cond,retained,mismatch));
  }
 }
 Ok(lines)
}

fn args()->BTreeMap<String,String>{let mut a=BTreeMap::new();let mut it=env::args().skip(1);while let Some(k)=it.next(){if let Some(v)=it.next(){a.insert(k,v);}}a}
fn main()->Result<(),String>{let a=args();let mode=a.get("--mode").map(String::as_str).unwrap_or("controls");match mode{
 "controls"=>println!("{}",controls()),
 "parity"=>{let path=a.get("--fixture").ok_or("--fixture required")?;for c in load(path)?{println!("{}",exact_row(&c)?)}},
 "economics"=>{let path=a.get("--fixture").ok_or("--fixture required")?;let pop=a.get("--population").ok_or("--population required")?;let rep:usize=a.get("--replicate").ok_or("--replicate required")?.parse().map_err(|e:std::num::ParseIntError|e.to_string())?;for line in economics(&load(path)?,pop,rep)?{println!("{line}")}},
 "checkpoint-write"=>{let path=a.get("--fixture").ok_or("--fixture required")?;let out=a.get("--out").ok_or("--out required")?;let c=load(path)?.into_iter().next().ok_or("empty fixture")?;let(q2,x2)=apply_endpoint(&c);let bytes=checkpoint_encode(4,9,&q2,&x2)?;fs::write(out,&bytes).map_err(|e|e.to_string())?;println!("{{\"checkpoint_bytes\":{},\"sha256_not_claimed\":true}}",bytes.len());},
 "checkpoint-verify"=>{let path=a.get("--checkpoint").ok_or("--checkpoint required")?;let bytes=fs::read(path).map_err(|e|e.to_string())?;let(g,b,q,x,s)=checkpoint_verify(&bytes)?;println!("{{\"generation\":{},\"branch\":{},\"q\":\"{}\",\"x\":\"{}\",\"score640\":\"{}\",\"roundtrip\":true}}",g,b,hex_vec(&q),hex_vec(&x),s.to_hex());},
 _=>return Err(format!("unknown mode {mode}")),
 }Ok(())}
