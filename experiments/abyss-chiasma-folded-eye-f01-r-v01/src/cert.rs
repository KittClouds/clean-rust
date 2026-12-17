
#[derive(Clone,Debug,PartialEq,Eq)]
pub enum CertError { ShapeMismatch, ArithmeticOverflow }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EndpointResult {
    RefusedAnchorUnavailable,
    Interval { lo: i128, hi: i128 },
}

/// Enclose the bilinear score change using the exact endpoint identity
/// (a_t-a_a) M b_a + a_t M (b_t-b_a). The historical latent anchor b_a must
/// be admitted explicitly; a score anchor alone cannot substitute for it.
pub fn endpoint_factorized_interval(
    a_now: i128, a_anchor: i128, b_anchor: Option<i128>,
    delta_b: (i128, i128), m: i128,
) -> Result<EndpointResult, CertError> {
    let Some(b_anchor) = b_anchor else { return Ok(EndpointResult::RefusedAnchorUnavailable); };
    if delta_b.0 > delta_b.1 { return Err(CertError::ShapeMismatch); }
    let da = a_now.checked_sub(a_anchor).ok_or(CertError::ArithmeticOverflow)?;
    let correction = da.checked_mul(m).and_then(|x| x.checked_mul(b_anchor)).ok_or(CertError::ArithmeticOverflow)?;
    let live_sensitivity = a_now.checked_mul(m).ok_or(CertError::ArithmeticOverflow)?;
    let d0 = live_sensitivity.checked_mul(delta_b.0).ok_or(CertError::ArithmeticOverflow)?;
    let d1 = live_sensitivity.checked_mul(delta_b.1).ok_or(CertError::ArithmeticOverflow)?;
    let lo = correction.checked_add(d0.min(d1)).ok_or(CertError::ArithmeticOverflow)?;
    let hi = correction.checked_add(d0.max(d1)).ok_or(CertError::ArithmeticOverflow)?;
    Ok(EndpointResult::Interval { lo, hi })
}

#[derive(Clone,Debug)]
pub struct Observation<'a> { pub anchor:usize, pub coefficient:i64, pub sensitivity:&'a [i64] }

pub fn exact_rectangular_support(obs:&[Observation<'_>], events:&[Vec<u64>])->Result<u128,CertError>{
    let dim=events.first().map_or(0,Vec::len);
    if obs.iter().any(|o|o.sensitivity.len()!=dim)||events.iter().any(|e|e.len()!=dim){return Err(CertError::ShapeMismatch)}
    let mut total=0u128;
    for (ei,d) in events.iter().enumerate(){
        let event=ei+1;
        for (k,&radius) in d.iter().enumerate(){
            let mut v=0i128;
            for o in obs { if o.anchor<event {
                let term=(o.coefficient as i128).checked_mul(o.sensitivity[k] as i128).ok_or(CertError::ArithmeticOverflow)?;
                v=v.checked_add(term).ok_or(CertError::ArithmeticOverflow)?;
            }}
            let mag=v.checked_abs().ok_or(CertError::ArithmeticOverflow)? as u128;
            total=total.checked_add(mag.checked_mul(radius as u128).ok_or(CertError::ArithmeticOverflow)?).ok_or(CertError::ArithmeticOverflow)?;
        }
    }
    Ok(total)
}

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub struct ContractKey{pub task:u32,pub branch:u32,pub arithmetic:u32,pub generation:u64,pub scope:u32,pub population:u64}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub struct CertifiedInterval{pub lo:i128,pub hi:i128,pub key:ContractKey,pub permitted:bool,pub current:bool}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub enum Portfolio{Refused,Inconsistent,Interval{lo:i128,hi:i128,count:usize}}

pub fn intersect_portfolio(items:&[CertifiedInterval])->Portfolio{
    let Some(first)=items.first() else{return Portfolio::Refused};
    if items.iter().any(|x|!x.permitted||!x.current||x.lo>x.hi||x.key!=first.key){return Portfolio::Refused}
    let mut lo=first.lo; let mut hi=first.hi;
    for x in &items[1..]{lo=lo.max(x.lo);hi=hi.min(x.hi)}
    if lo>hi{Portfolio::Inconsistent}else{Portfolio::Interval{lo,hi,count:items.len()}}
}

pub fn dropped_channel_radius(weights:&[i64],amplitude:u64)->Result<u128,CertError>{
    let mut total=0u128;
    for &w in weights{
        let mag=(w as i128).checked_abs().ok_or(CertError::ArithmeticOverflow)? as u128;
        total=total.checked_add(mag.checked_mul(amplitude as u128).ok_or(CertError::ArithmeticOverflow)?).ok_or(CertError::ArithmeticOverflow)?;
    }
    Ok(total)
}

#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub struct Ranked{pub score:i64,pub id:u32}
fn preferred(a:Ranked,b:Ranked)->bool{a.score>b.score||(a.score==b.score&&a.id<b.id)}
pub fn is_weakest_winner(winners:&[Ranked],pivot_id:u32)->bool{
    let Some(pivot)=winners.iter().find(|x|x.id==pivot_id).copied() else{return false};
    winners.iter().all(|&w|w.id==pivot.id||!preferred(pivot,w))
}
pub fn challenger_loses_to_pivot(challenger:Ranked,pivot:Ranked)->bool{!preferred(challenger,pivot)}
pub fn strict_topk_pivot_certificate(winners:&[Ranked],pivot_id:u32,challenger:Ranked)->bool{
    if !is_weakest_winner(winners,pivot_id){return false}
    let Some(pivot)=winners.iter().find(|x|x.id==pivot_id).copied() else{return false};
    challenger_loses_to_pivot(challenger,pivot)
}

#[cfg(test)]
mod tests{
 use super::*;
 #[test]fn endpoint_factorization_requires_latent_anchor_and_ignores_cancelled_path(){
  assert_eq!(endpoint_factorized_interval(0,0,None,(-1,1),1),Ok(EndpointResult::RefusedAnchorUnavailable));
  // Known b-anchor = 0 and live a_t = 0: the final bilinear uncertainty is 0,
  // even though the path 0 -> 1 -> 0 has naive accumulated allowance 2.
  assert_eq!(endpoint_factorized_interval(0,0,Some(0),(-1,1),1),Ok(EndpointResult::Interval{lo:0,hi:0}));
 }
 #[test]fn endpoint_interval_contains_direct_bilinear_differences(){
  for a_now in -3i128..=3 {
   for a_anchor in -3i128..=3 {
    for b_anchor in -3i128..=3 {
     for m in -2i128..=2 {
      for lo in -2i128..=1 {
       for hi in lo..=2 {
        let EndpointResult::Interval{lo:got_lo,hi:got_hi}=endpoint_factorized_interval(a_now,a_anchor,Some(b_anchor),(lo,hi),m).unwrap() else {panic!("admitted anchor refused")};
        for delta in lo..=hi {
         let direct=a_now*m*(b_anchor+delta)-a_anchor*m*b_anchor;
         assert!(got_lo<=direct&&direct<=got_hi,"{a_now} {a_anchor} {b_anchor} {m} {delta}: [{got_lo},{got_hi}] vs {direct}");
        }
       }
      }
     }
    }
   }
  }
 }
 #[test]fn support_exact_active_segments(){
  let a=[3,-2];let b=[-1,4];
  let obs=[Observation{anchor:0,coefficient:1,sensitivity:&a},Observation{anchor:1,coefficient:-2,sensitivity:&b}];
  let events=vec![vec![2,1],vec![3,4],vec![1,2]];
  assert_eq!(exact_rectangular_support(&obs,&events),Ok(88));
 }
 #[test]fn portfolios_intersect_and_fail_closed(){
  let k=ContractKey{task:1,branch:2,arithmetic:3,generation:4,scope:5,population:6};
  let a=CertifiedInterval{lo:0,hi:4,key:k,permitted:true,current:true};
  let b=CertifiedInterval{lo:3,hi:9,key:k,permitted:true,current:true};
  assert_eq!(intersect_portfolio(&[a,b]),Portfolio::Interval{lo:3,hi:4,count:2});
  let c=CertifiedInterval{lo:5,hi:8,key:k,permitted:true,current:true};
  assert_eq!(intersect_portfolio(&[a,c]),Portfolio::Inconsistent);
  assert_eq!(intersect_portfolio(&[CertifiedInterval{permitted:false,..a}]),Portfolio::Refused);
 }
 #[test]fn dropped_channels_are_charged(){assert_eq!(dropped_channel_radius(&[1,-2,3],4),Ok(24));}
 #[test]fn pivot_requires_weakest_winner(){
  let winners=[Ranked{score:100,id:1},Ranked{score:99,id:2}];
  let x=Ranked{score:995,id:3};
  assert!(!strict_topk_pivot_certificate(&winners,1,x));
  assert!(!strict_topk_pivot_certificate(&winners,2,x)); let below=Ranked{score:98,id:4}; assert!(strict_topk_pivot_certificate(&winners,2,below));
 }
}


