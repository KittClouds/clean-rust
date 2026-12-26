package main

import c "../src"

// These checks distinguish the Owner's sparse gate from the earlier Pass II variant.
controls :: proc(){
 points:[32]c.Point
 old:=c.Graph{a={0,0,0,-9,0,0},mode=1}
 patch:=old
 patch.a={1,0,1,2,5,0}
 for &p in points {p.x=0}
 for i in 0..<2 {points[i*2+1]={1,0,0,5}}
 two,_:=c.holdout_repair_certified_v2(old,patch,points[:])
 assert(!two)
 points[5]={1,0,0,5}
 points[7]={1,0,0,0}
 three,_:=c.holdout_repair_certified_v2(old,patch,points[:])
 assert(three)
 points[9]={1,0,0,0}
 damage,_:=c.holdout_repair_certified_v2(old,patch,points[:])
 assert(!damage)
 assert(c.eval_law({2,1,3,1,2,1},{0,4,1,0})==9)
 assert(c.eval_law({2,1,3,1,2,1},{0,4,3,0})==0)
 assert(c.eval_bnd({0,1,1,3},{0,2,0,0})==0)
 assert(c.eval_bnd({0,1,1,3},{0,3,0,0})<0)
 for mode in 2..=3 {
  g:=base
  g.mode=mode
  p:=c.Point{1,0,0,0}
  assert(c.eval_graph(g,p)==(-23 if mode==2 else -11))
 }

 // Two additive keys in series have identical interventions.
 a,b:[32]int
 for &v,i in a {v=i;b[i]=i+17}
 pair:=[2]c.Rev_Stage{{1,0,0,0},{1,0,0,0}}
 original:=pair
 tied:=c.strict_reversible_target_prop(pair[:],a[:],b[:])
 assert(tied.belnap_u8==3&&tied.aux_u64==3&&pair==original)
 invalid:=[1]c.Rev_Stage{{2,4,1,0}}
 assert(c.strict_reversible_target_prop(invalid[:],a[:],b[:]).fault_code_u8==6)

 // A mode can win a majority and still lack fourfold separation.
 keys:[16]int
 for i in 0..<5 {keys[i]=1}
 ok,_,_,_:=c.histogram_mode_vote(keys[:])
 assert(!ok)
 keys[4]=0
 keys[3]=0
 accepted,k,votes,second:=c.histogram_mode_vote(keys[:])
 assert(accepted&&k==0&&votes==13&&second==3)
 for s in clean {
  for i in 0..<256 {
   good,z:=c.rev_stage_inv(s,c.rev_stage_fwd(s,i))
   assert(good&&z==i)
  }
 }
 // Seven valid points cannot certify the upstream branch, eight can.
 clamp:=[1]c.Rev_Stage{{4,24,0,0}}
 for v,i in a {b[i]=max(0,v-24)}
 blocked:=c.selective_target_prop_localize_and_repair(clamp[:],a[:],b[:])
 assert(blocked.fault_code_u8==8&&blocked.aux_u64==7)
 a[0],b[0]=32,8
 healthy:=c.selective_target_prop_localize_and_repair(clamp[:],a[:],b[:])
 assert(healthy.belnap_u8==1&&healthy.aux_u64==8)
}
