use core::cmp::Ordering;

#[derive(Clone,Debug,PartialEq,Eq)]
pub enum CertError { ShapeMismatch, ArithmeticOverflow }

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
  assert!(strict_topk_pivot_certificate(&winners,2,x));
 }
}
